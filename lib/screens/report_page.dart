import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../models/app_user.dart';
import '../models/report.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/report_store.dart';
import '../services/report_uploader.dart';
import '../widgets/location_box.dart';
import '../widgets/location_map.dart';
import '../widgets/report_tile.dart';
import 'login_page.dart';

/// The main page: the report form on top, the signed-in user's saved reports
/// below.
class ReportPage extends StatefulWidget {
  const ReportPage({
    super.key,
    required this.user,
    required this.auth,
    required this.store,
    required this.uploader,
    required this.locationService,
  });

  final AppUser user;
  final AuthService auth;
  final ReportStore store;
  final ReportUploader uploader;
  final LocationService locationService;

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage>
    with WidgetsBindingObserver {
  final _picker = ImagePicker();
  final _scroll = ScrollController();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  List<Report> _reports = [];
  bool _loading = true;

  // ----- The form -----
  String? _editingId; // null = a new report not saved yet
  bool _readOnly = false; // true when viewing a submitted report
  List<String> _photos = [];
  ReportLocation? _location;
  String _savedSnapshot = ''; // to detect unsaved changes

  // ----- Getting the location -----
  bool _locating = false;
  String? _locationError;
  bool _preciseOff = false;
  int _locationRequest = 0; // increased to ignore an old, unfinished request
  bool _cameraOpen = false;

  // ----- Uploading submitted reports -----
  bool _uploading = false;
  Timer? _retryTimer;

  ReportStore get _store => widget.store;
  LocationService get _gps => widget.locationService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.auth.addListener(_onAuthChanged);
    // Reports waiting to upload are tried again every 2 minutes, so they go
    // up soon after the phone gets a connection.
    _retryTimer = Timer.periodic(
        const Duration(minutes: 2), (_) => _uploadPending());
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.auth.removeListener(_onAuthChanged);
    _retryTimer?.cancel();
    _scroll.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    await _reloadReports();
    if (!mounted) return;
    setState(() {
      _savedSnapshot = _snapshot();
      _loading = false;
    });
    await _recoverAfterCamera();
    _uploadPending();
  }

  /// Reads this user's reports from the device, newest first.
  Future<void> _reloadReports() async {
    final reports = await _store.loadReports(widget.user.id);
    if (!mounted) return;
    setState(() {
      _reports = reports..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _uploadPending();
  }

  /// After signing in again, upload what was waiting.
  void _onAuthChanged() {
    if (!widget.auth.sessionExpired) _uploadPending();
  }

  // ===================== Form helpers =====================

  String _snapshot() => jsonEncode({
        'title': _titleCtrl.text,
        'description': _descCtrl.text,
        'photos': _photos,
        'location': _location?.toJson(),
      });

  bool get _hasUnsavedChanges => !_readOnly && _snapshot() != _savedSnapshot;

  Report _formAsReport(ReportStatus status) {
    final now = DateTime.now();
    return Report(
      id: _editingId ?? now.microsecondsSinceEpoch.toString(),
      title: _titleCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      photos: List.of(_photos),
      location: _location,
      status: status,
      updatedAt: now,
      userId: widget.user.id,
      submittedAt: status == ReportStatus.submitted ? now : null,
    );
  }

  /// Puts [report] into the form, or clears the form when null.
  void _fillForm(Report? report) {
    _cancelLocationRequest();
    _editingId = (report == null || report.id.isEmpty) ? null : report.id;
    _readOnly = report != null && !report.isDraft;
    _titleCtrl.text = report?.title ?? '';
    _descCtrl.text = report?.description ?? '';
    _photos = List.of(report?.photos ?? const <String>[]);
    _location = report?.location;
    _locationError = null;
    _preciseOff = false;
    _savedSnapshot = _snapshot();
  }

  Future<void> _openReport(Report? report) async {
    if (report != null && report.id == _editingId) return;
    if (!await _confirmDiscard()) return;
    setState(() => _fillForm(report));
    if (_scroll.hasClients) {
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  // ===================== Photos =====================

  Future<void> _takePhoto() async {
    if (_cameraOpen) return;
    if (_photos.length >= maxPhotosPerReport) {
      _showMessage('A report can have at most $maxPhotosPerReport photos.');
      return;
    }

    // The first photo of a report without a location also captures the GPS.
    // Permission is asked before the camera opens, so the two do not clash;
    // the GPS then runs while the camera is open.
    final wantsLocation = _location == null && !_locating;
    LocationException? problem;
    if (wantsLocation) {
      try {
        await _gps.ensureReady();
        _captureLocation(LocationSource.photo);
      } on LocationException catch (e) {
        problem = e;
        setState(() => _locationError = e.message);
      }
    }

    // Keep the form in case Android closes the app while the camera is open.
    await _store.savePendingForm(_formAsReport(ReportStatus.draft));
    setState(() => _cameraOpen = true);
    XFile? shot;
    try {
      shot = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
    } on PlatformException catch (e) {
      _showCameraProblem(e);
    } finally {
      if (mounted) setState(() => _cameraOpen = false);
    }
    await _store.clearPendingForm();
    if (!mounted) return;
    if (problem != null) _showLocationProblem(problem);

    if (shot == null) {
      // No photo taken, so no photo location either.
      if (wantsLocation) {
        setState(() {
          _cancelLocationRequest();
          if (_location?.source == LocationSource.photo) {
            _location = null;
            _preciseOff = false;
          }
        });
      }
      return;
    }

    final name = await _store.savePhoto(shot);
    if (!mounted) return;
    setState(() => _photos.add(name));
  }

  /// Android only: if the app was killed while the camera was open, bring back
  /// the form and the photo that was taken.
  Future<void> _recoverAfterCamera() async {
    var pendingForm = await _store.loadPendingForm();
    // A form left open by another account is not shown to this one.
    if (pendingForm?.userId != null && pendingForm!.userId != widget.user.id) {
      pendingForm = null;
    }
    final recovered = <String>[];
    if (Platform.isAndroid) {
      try {
        final lost = await _picker.retrieveLostData();
        final files = lost.files ?? [if (lost.file != null) lost.file!];
        for (final file in files) {
          recovered.add(await _store.savePhoto(file));
        }
      } catch (_) {
        // Nothing to recover.
      }
    }
    if (pendingForm == null && recovered.isEmpty) return;
    await _store.clearPendingForm();
    if (!mounted) return;

    setState(() {
      if (pendingForm != null) _fillForm(pendingForm);
      _photos.addAll(recovered);
      _savedSnapshot = ''; // the restored form is not saved yet
    });
    _showMessage('Your unsaved report was restored.');
    if (recovered.isNotEmpty && _location == null) {
      _captureLocation(LocationSource.photo);
    }
  }

  void _showCameraProblem(PlatformException e) {
    if (e.code == 'camera_access_denied') {
      _showSettingsDialog(
        'Camera blocked',
        'Camera access is turned off for this app. Allow it in Settings to '
            'take photos.',
        _gps.openAppSettings,
      );
    } else {
      _showMessage('Could not open the camera: ${e.message ?? e.code}');
    }
  }

  void _viewPhoto(String name) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: InteractiveViewer(child: Image.file(_store.photoFile(name))),
      ),
    );
  }

  // ===================== Location =====================

  void _cancelLocationRequest() {
    _locationRequest++;
    _locating = false;
  }

  /// Gets a fresh GPS fix and sets it as the report's location.
  Future<void> _captureLocation(LocationSource source) async {
    final request = ++_locationRequest;
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final fix = await _gps.getCurrent();
      // Ignore the result if the form changed or a pin was placed meanwhile.
      if (!mounted || request != _locationRequest) return;
      final p = fix.position;
      setState(() {
        _locating = false;
        _preciseOff = fix.preciseOff;
        _location = ReportLocation(
          lat: p.latitude,
          lng: p.longitude,
          accuracy: p.accuracy,
          capturedAt: p.timestamp.toLocal(),
          source: source,
        );
      });
    } on LocationException catch (e) {
      if (!mounted || request != _locationRequest) return;
      setState(() {
        _locating = false;
        _locationError = e.message;
      });
      _showLocationProblem(e);
    }
  }

  Future<void> _onCaptureLocationPressed() async {
    if (!await _confirmReplaceLocation()) return;
    _captureLocation(LocationSource.button);
  }

  Future<void> _onPinOnMapPressed() async {
    if (!await _confirmReplaceLocation()) return;
    if (!mounted) return;
    final current = _location;
    final point = await showPinOnMapDialog(
      context,
      start: current == null ? null : LatLng(current.lat, current.lng),
    );
    if (point == null || !mounted) return;
    setState(() {
      _cancelLocationRequest();
      _locationError = null;
      _preciseOff = false;
      _location = ReportLocation(
        lat: point.latitude,
        lng: point.longitude,
        accuracy: null, // placed by hand
        capturedAt: DateTime.now(),
        source: LocationSource.pin,
      );
    });
  }

  void _showLocationProblem(LocationException e) {
    switch (e.problem) {
      case LocationProblem.deniedForever:
        _showSettingsDialog(
            'Location blocked', e.message, _gps.openAppSettings);
      case LocationProblem.serviceOff:
        _showSettingsDialog(
            'Location is off', e.message, _gps.openLocationSettings);
      default:
        _showMessage(e.message);
    }
  }

  // ===================== Save / Submit =====================

  Future<void> _saveDraft() async {
    final nothingEntered = _titleCtrl.text.trim().isEmpty &&
        _descCtrl.text.trim().isEmpty &&
        _photos.isEmpty &&
        _location == null;
    if (nothingEntered) {
      _showMessage('Nothing to save yet.');
      return;
    }
    final report = _formAsReport(ReportStatus.draft);
    await _saveReport(report);
    setState(() {
      _editingId = report.id;
      _savedSnapshot = _snapshot();
    });
    _showMessage('Draft saved on this device.');
  }

  Future<void> _submit() async {
    if (_titleCtrl.text.trim().isEmpty) {
      _showMessage('Please enter a title before submitting.');
      return;
    }
    if (_location == null) {
      _showMessage('Add a location before submitting: '
          'use Capture Location or Pin on Map.');
      return;
    }
    final ok = await _confirm(
      'Submit report?',
      'After submitting, the report can no longer be edited.',
      'Submit',
    );
    if (!ok) return;
    await _saveReport(_formAsReport(ReportStatus.submitted));
    setState(() => _fillForm(null));
    _showMessage('Report submitted. Uploading...');
    await _uploadPending(afterSubmit: true);
  }

  Future<void> _saveReport(Report report) async {
    await _store.saveReport(report);
    final list = _reports.where((r) => r.id != report.id).toList()
      ..insert(0, report);
    if (mounted) setState(() => _reports = list);
  }

  // ===================== Upload =====================

  /// Sends submitted reports that are not on the server yet.
  /// [manual]: the user tapped Upload, so reports the server refused before
  /// are tried again and every result is shown.
  /// [afterSubmit]: a report was just submitted.
  Future<void> _uploadPending({
    bool manual = false,
    bool afterSubmit = false,
  }) async {
    final auth = widget.auth;
    final token = auth.token;
    if (_uploading || token == null || auth.user?.id != widget.user.id) return;
    if (auth.sessionExpired) {
      if (manual || afterSubmit) {
        _showMessage('Session expired, sign in again to upload. '
            'Your reports are kept on this phone.');
      }
      return;
    }
    final hasWork = _reports
        .any((r) => r.waitingToUpload && (manual || r.uploadError == null));
    if (!hasWork) return;

    setState(() => _uploading = true);
    final run = await widget.uploader.uploadPending(
      userId: widget.user.id,
      token: token,
      retryRefused: manual,
      onChanged: _reloadReports,
    );
    if (run != null && run.sessionExpired) {
      await auth.markSessionExpired(token);
    }
    if (!mounted) return;
    setState(() => _uploading = false);
    if (run == null) return; // another upload run was already going
    await _reloadReports();

    String count(int n) => n == 1 ? '1 report' : '$n reports';
    final stopped = run.stoppedBecause;
    final parts = [
      if (run.uploaded > 0) '${count(run.uploaded)} uploaded.',
      if (run.refused > 0)
        '${count(run.refused)} refused by the server. Open it to see why.',
      if (run.sessionExpired) 'Session expired, sign in again to upload.',
      if (stopped != null && manual) stopped,
      if (stopped != null && afterSubmit && !manual)
        'Saved on this phone. It will upload when the server can be reached.',
    ];
    if (parts.isNotEmpty) _showMessage(parts.join(' '));
  }

  // ===================== Account =====================

  Future<void> _logout() async {
    final unsaved = _hasUnsavedChanges
        ? 'The current report has unsaved changes. They will be lost.\n\n'
        : '';
    final ok = await _confirm(
      'Log out?',
      '${unsaved}Your saved reports stay on this phone and come back when '
          'you sign in again. Signing in needs an internet connection.',
      'Log out',
    );
    if (!ok) return;
    _cancelLocationRequest();
    await widget.auth.signOut();
  }

  void _signInAgain() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            LoginPage(auth: widget.auth, lockedEmail: widget.user.email),
      ),
    );
  }

  // ===================== Dialogs =====================

  Future<bool> _confirm(String title, String message, String yes) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<bool> _confirmReplaceLocation() async {
    if (_location == null) return true;
    return _confirm(
      'Replace location?',
      'This report already has a location. Replace it?',
      'Replace',
    );
  }

  Future<bool> _confirmDiscard() async {
    if (!_hasUnsavedChanges) return true;
    return _confirm(
      'Discard changes?',
      'The current report has unsaved changes. Discard them?',
      'Discard',
    );
  }

  void _showSettingsDialog(
      String title, String message, Future<bool> Function() openSettings) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              openSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ===================== UI =====================

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Android back button: warn before closing with unsaved changes.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard()) SystemNavigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Site Report'),
              Text(
                widget.user.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: _cameraOpen ? null : _logout,
              icon: const Icon(Icons.logout),
              label: const Text('Logout'),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (widget.auth.sessionExpired)
                    _SessionExpiredBanner(onSignIn: _signInAgain),
                  // AppBar covers the top; SafeArea keeps content clear of
                  // the home indicator and side notches.
                  Expanded(
                    child: SafeArea(
                      top: false,
                      child: CustomScrollView(
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.all(16),
                            sliver: SliverToBoxAdapter(child: _buildForm()),
                          ),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            sliver: _buildReportList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildForm() {
    final location = _location;
    const gap = SizedBox(height: 12);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _readOnly
                    ? 'Submitted report (read-only)'
                    : _editingId == null
                        ? 'New report'
                        : 'Editing draft',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (_editingId != null)
              TextButton.icon(
                onPressed: () => _openReport(null),
                icon: const Icon(Icons.add),
                label: const Text('New Report'),
              ),
          ],
        ),
        gap,
        if (_readOnly) ..._viewedUploadStatus(),
        TextField(
          controller: _titleCtrl,
          readOnly: _readOnly,
          inputFormatters: [
            LengthLimitingTextInputFormatter(maxTitleLength),
          ],
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Title',
            border: OutlineInputBorder(),
          ),
        ),
        gap,
        TextField(
          controller: _descCtrl,
          readOnly: _readOnly,
          inputFormatters: [
            LengthLimitingTextInputFormatter(maxDescriptionLength),
          ],
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Description',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),
        gap,
        if (!_readOnly)
          OutlinedButton.icon(
            onPressed: _cameraOpen ? null : _takePhoto,
            icon: const Icon(Icons.photo_camera),
            label: const Text('Take Photo'),
          ),
        if (_photos.isNotEmpty) ...[
          const SizedBox(height: 8),
          _buildThumbnails(),
        ],
        gap,
        LocationBox(
          location: location,
          locating: _locating,
          error: _locationError,
          preciseOff: _preciseOff,
          onOpenSettings: _gps.openAppSettings,
        ),
        if (location != null) ...[
          const SizedBox(height: 8),
          LocationMap(lat: location.lat, lng: location.lng),
        ],
        if (!_readOnly) ...[
          gap,
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _locating ? null : _onCaptureLocationPressed,
                  icon: const Icon(Icons.my_location),
                  label: const Text('Capture Location'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _onPinOnMapPressed,
                  icon: const Icon(Icons.push_pin),
                  label: const Text('Pin on Map'),
                ),
              ),
            ],
          ),
          gap,
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _saveDraft,
                  child: const Text('Save Draft'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: _submit,
                  child: const Text('Submit'),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        const Divider(),
        _buildListHeader(),
      ],
    );
  }

  /// Upload state of the submitted report being viewed.
  List<Widget> _viewedUploadStatus() {
    final report = _reports.where((r) => r.id == _editingId).firstOrNull;
    if (report == null) return const [];
    return [UploadStatus(report: report), const SizedBox(height: 12)];
  }

  Widget _buildListHeader() {
    final waiting = _reports.where((r) => r.waitingToUpload).length;
    return Row(
      children: [
        Expanded(
          child: Text('Saved reports',
              style: Theme.of(context).textTheme.titleMedium),
        ),
        if (waiting > 0 || _uploading)
          TextButton.icon(
            onPressed: _uploading ? null : () => _uploadPending(manual: true),
            icon: _uploading
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_upload),
            label: Text(_uploading ? 'Uploading...' : 'Upload ($waiting)'),
          ),
      ],
    );
  }

  Widget _buildThumbnails() {
    return SizedBox(
      height: 80,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => _viewPhoto(_photos[i]),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.file(
              _store.photoFile(_photos[i]),
              width: 80,
              height: 80,
              fit: BoxFit.cover,
              cacheWidth: 240, // small decode size keeps memory low
              errorBuilder: (_, _, _) => Container(
                width: 80,
                height: 80,
                color: Colors.black12,
                child: const Icon(Icons.broken_image),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReportList() {
    if (_reports.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('No saved reports yet.'),
        ),
      );
    }
    return SliverList.builder(
      itemCount: _reports.length,
      itemBuilder: (_, i) {
        final report = _reports[i];
        return ReportTile(
          report: report,
          selected: report.id == _editingId,
          onTap: () => _openReport(report),
        );
      },
    );
  }
}

/// Shown when the server rejected the saved token. The user keeps working
/// offline; signing in again is only needed to upload.
class _SessionExpiredBanner extends StatelessWidget {
  const _SessionExpiredBanner({required this.onSignIn});
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.errorContainer,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              Icon(Icons.lock_clock, color: colors.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Session expired, sign in again to upload',
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ),
              TextButton(onPressed: onSignIn, child: const Text('Sign in')),
            ],
          ),
        ),
      ),
    );
  }
}
