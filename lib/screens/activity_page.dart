import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../data/reference_data.dart';
import '../models/activity.dart';
import '../models/app_user.dart';
import '../models/site_location.dart';
import '../services/activity_api.dart';
import '../services/activity_store.dart';
import '../services/activity_uploader.dart';
import '../services/location_service.dart';
import '../services/photo_store.dart';
import '../utils/format.dart';
import '../widgets/activity_editors.dart';
import '../widgets/activity_tabs.dart';
import '../widgets/location_map.dart';
import 'activity_details_page.dart';

/// One activity: its main details on top, then a tab per section. Every
/// change is saved on the phone straight away, so the worker can leave at
/// any time and continue later. A returned report is corrected the same way,
/// except its main details, and then sent back.
class ActivityPage extends StatefulWidget {
  const ActivityPage({
    super.key,
    required this.user,
    required this.store,
    required this.photos,
    required this.locationService,
    required this.uploader,
    required this.activity,
    this.locateNow = false,
  });

  final AppUser user;
  final ActivityStore store;
  final PhotoStore photos;
  final LocationService locationService;
  final ActivityUploader uploader;
  final Activity activity;

  /// Start getting the GPS location as soon as the page opens.
  final bool locateNow;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage>
    with SingleTickerProviderStateMixin {
  late Activity _activity = widget.activity;
  late final TabController _tabs = TabController(
    length: ActivitySection.values.length,
    vsync: this,
    initialIndex: widget.activity.lastSection.index,
  );

  // ----- Camera and GPS (Image tab) -----
  final _picker = ImagePicker();
  bool _cameraOpen = false;
  bool _locating = false;
  String? _locationError;
  bool _preciseOff = false;
  int _locationRequest = 0; // Increased to ignore an old, unfinished request.

  /// The corrections are being sent; nothing can be changed meanwhile.
  bool _sendingBack = false;

  bool get _readOnly => !_activity.canEdit || _sendingBack;
  ActivitySection get _section => ActivitySection.values[_tabs.index];
  LocationService get _gps => widget.locationService;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_tabChanged);
    widget.uploader.addListener(_uploaderChanged);
    if (widget.locateNow && _activity.location == null && !_readOnly) {
      _captureLocation(LocationSource.photo);
    }
  }

  @override
  void dispose() {
    _locationRequest++; // A fix arriving later is ignored.
    _tabs.removeListener(_tabChanged);
    _tabs.dispose();
    widget.uploader.removeListener(_uploaderChanged);
    super.dispose();
  }

  void _tabChanged() {
    if (_tabs.indexIsChanging) return;
    setState(() {}); // The Add button depends on the tab.
    if (_section == _activity.lastSection) return;
    // Remember the tab without counting it as an edit. Only the tab is
    // changed, so an upload result saved meanwhile is kept.
    final section = _section;
    _activity = _activity.copyWith(lastSection: section);
    widget.store.update(_activity.id, (a) => a.copyWith(lastSection: section));
  }

  /// The uploader sent this activity, the server sent it back to the
  /// drafts, or its approval status changed: show the saved copy.
  Future<void> _uploaderChanged() async {
    if (!mounted) return;
    setState(() {}); // Uploading or not, shown in the Approval tab.
    if (!_activity.isSubmitted) return;
    final saved = await widget.store.get(_activity.id);
    if (saved == null || !mounted) return;
    if (saved.sn != _activity.sn ||
        saved.status != _activity.status ||
        saved.revision != _activity.revision ||
        saved.approvalStatus != _activity.approvalStatus) {
      setState(() => _activity = saved.copyWith(lastSection: _section));
    }
  }

  void _uploadNow() => widget.uploader.uploadAll(widget.user.id);

  /// Applies a change, saves it, and shows it.
  void _update(Activity Function(Activity a) change) {
    _apply(change(_activity).copyWith(updatedAt: DateTime.now()));
  }

  void _apply(Activity next) {
    _activity = next;
    widget.store.save(next);
    // Called by the remarks tab even while the page is closing; rebuilding
    // then isn't allowed (or needed).
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      setState(() {});
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  // ===================== Rows =====================

  Future<void> _editAccomplishment([AccomplishmentRow? row]) async {
    final earlier = _activity.accomplishments;
    final result = await showAccomplishmentEditor(
      context,
      row: row,
      startActivity: earlier.isEmpty ? null : earlier.last.activityCode,
    );
    if (result == null || !mounted) return;
    final rows = [..._activity.accomplishments];
    final index = rows.indexWhere((r) => r.id == row?.id);
    if (result.deleted) {
      _deleteAccomplishment(row!);
      return;
    }
    if (index == -1) {
      rows.add(result.row!);
    } else {
      rows[index] = result.row!;
    }
    _update((a) => a.copyWith(accomplishments: rows));
  }

  void _deleteAccomplishment(AccomplishmentRow row) {
    final rows = [..._activity.accomplishments];
    final index = rows.indexWhere((r) => r.id == row.id);
    if (index == -1) return;
    rows.removeAt(index);
    _update((a) => a.copyWith(accomplishments: rows));
    _showUndo('Accomplishment deleted.', () {
      final back = [..._activity.accomplishments]
        ..insert(index.clamp(0, _activity.accomplishments.length), row);
      _update((a) => a.copyWith(accomplishments: back));
    });
  }

  Future<void> _editResource(ResourceKind kind, [ResourceRow? row]) async {
    final result = await showResourceEditor(context, kind, row: row);
    if (result == null || !mounted) return;
    if (result.deleted) {
      _deleteResource(kind, row!);
      return;
    }
    final rows = [..._activity.resources(kind)];
    final index = rows.indexWhere((r) => r.id == row?.id);
    if (index == -1) {
      rows.add(result.row!);
    } else {
      rows[index] = result.row!;
    }
    _update((a) => a.withResources(kind, rows));
  }

  void _deleteResource(ResourceKind kind, ResourceRow row) {
    final rows = [..._activity.resources(kind)];
    final index = rows.indexWhere((r) => r.id == row.id);
    if (index == -1) return;
    rows.removeAt(index);
    _update((a) => a.withResources(kind, rows));
    _showUndo('${kind.label} row deleted.', () {
      final now = _activity.resources(kind);
      final back = [...now]..insert(index.clamp(0, now.length), row);
      _update((a) => a.withResources(kind, back));
    });
  }

  void _showUndo(String message, VoidCallback undo) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ));
  }

  void _add() {
    switch (_section) {
      case ActivitySection.accomplishment:
        _editAccomplishment();
      case ActivitySection.labour:
        _editResource(ResourceKind.labour);
      case ActivitySection.equipment:
        _editResource(ResourceKind.equipment);
      case ActivitySection.material:
        _editResource(ResourceKind.material);
      default:
        break;
    }
  }

  // ===================== Photos =====================

  Future<void> _takePhoto(PhotoKind kind) async {
    if (_cameraOpen || _readOnly) return;
    if (_activity.allPhotos.length >= maxPhotosPerActivity) {
      _showMessage(
          'An activity can have at most $maxPhotosPerActivity photos.');
      return;
    }

    // The first photo of an activity without a location also captures the
    // GPS. Permission is asked before the camera opens, so the two do not
    // clash; the GPS then runs while the camera is open.
    final wantsLocation = _activity.location == null && !_locating;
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

    // In case Android closes the app while the camera is open.
    await widget.photos.savePending(PendingShot(
      userId: widget.user.id,
      activityId: _activity.id,
      kind: kind,
    ));
    if (!mounted) return;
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
    await widget.photos.clearPending();
    if (!mounted) return;
    if (problem != null) _showLocationProblem(problem);

    if (shot == null) {
      // No photo taken, so no photo location either.
      if (wantsLocation) {
        _cancelLocationRequest();
        if (_activity.location?.source == LocationSource.photo) {
          _setLocation(null);
        }
        setState(() => _preciseOff = false);
      }
      return;
    }

    final name = await widget.photos.save(shot);
    if (!mounted) return;
    _update((a) => a.withPhotos(kind, [...a.photos(kind), name]));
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

  void _viewPhoto(PhotoKind kind, String name) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InteractiveViewer(
                child: Image.file(
                  widget.photos.file(name),
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(48),
                    child: Icon(Icons.broken_image, size: 48),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(_activity.mainActivityCode.isEmpty
                        ? kind.label
                        : '${kind.label} · Activity Code: '
                            '${_activity.mainActivityCode}'),
                  ),
                  if (!_readOnly)
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _deletePhoto(kind, name);
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete'),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deletePhoto(PhotoKind kind, String name) async {
    final ok = await _confirm(
        'Delete photo?',
        _activity.isReturned
            ? 'The photo will be deleted from this phone, and from the report '
                'when you send it back.'
            : 'The photo will be deleted from this phone.',
        'Delete');
    if (!ok || !mounted) return;
    _update((a) =>
        a.withPhotos(kind, [...a.photos(kind)]..remove(name)));
    await widget.photos.delete([name]);
  }

  // ===================== Location =====================

  void _setLocation(SiteLocation? location) =>
      _update((a) => a.copyWith(location: location));

  void _cancelLocationRequest() {
    _locationRequest++;
    if (mounted) setState(() => _locating = false);
  }

  /// Gets a fresh GPS fix and sets it as the activity's location.
  Future<void> _captureLocation(LocationSource source) async {
    final request = ++_locationRequest;
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final fix = await _gps.getCurrent();
      // Ignore the result if a pin was placed or the page closed meanwhile.
      if (!mounted || request != _locationRequest) return;
      final p = fix.position;
      setState(() {
        _locating = false;
        _preciseOff = fix.preciseOff;
      });
      _setLocation(SiteLocation(
        lat: p.latitude,
        lng: p.longitude,
        accuracy: p.accuracy,
        capturedAt: p.timestamp.toLocal(),
        source: source,
      ));
    } on LocationException catch (e) {
      if (!mounted || request != _locationRequest) return;
      setState(() {
        _locating = false;
        _locationError = e.message;
      });
      _showLocationProblem(e);
    }
  }

  Future<bool> _confirmReplaceLocation() async {
    if (_activity.location == null) return true;
    return _confirm('Replace location?',
        'This activity already has a location. Replace it?', 'Replace');
  }

  Future<void> _onCaptureLocation() async {
    if (!await _confirmReplaceLocation() || !mounted) return;
    _captureLocation(LocationSource.button);
  }

  Future<void> _onPinOnMap() async {
    if (!await _confirmReplaceLocation() || !mounted) return;
    final current = _activity.location;
    final point = await showPinOnMapDialog(
      context,
      start: current == null ? null : LatLng(current.lat, current.lng),
    );
    if (point == null || !mounted) return;
    _cancelLocationRequest();
    setState(() {
      _locationError = null;
      _preciseOff = false;
    });
    _setLocation(SiteLocation(
      lat: point.latitude,
      lng: point.longitude,
      accuracy: null, // Placed by hand.
      capturedAt: DateTime.now(),
      source: LocationSource.pin,
    ));
  }

  void _showLocationProblem(LocationException e) {
    switch (e.problem) {
      case LocationProblem.deniedForever:
        _showSettingsDialog('Location blocked', e.message, _gps.openAppSettings);
      case LocationProblem.serviceOff:
        _showSettingsDialog(
            'Location is off', e.message, _gps.openLocationSettings);
      default:
        _showMessage(e.message);
    }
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

  // ===================== Details and submit =====================

  Future<void> _editDetails() async {
    final changed = await Navigator.push<Activity>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ActivityDetailsPage(user: widget.user, activity: _activity),
      ),
    );
    if (changed == null || !mounted) return;
    // Take only the details: a row or remarks may have been saved meanwhile.
    _update((a) => a.withDetailsOf(changed));
  }

  Future<void> _submit() async {
    final ok = await _confirm('Submit for approval?',
        'After submitting, you can only edit it if an approver rejects it.',
        'Submit');
    if (!ok || !mounted) return;
    _cancelLocationRequest();
    final now = DateTime.now();
    _update((a) => a.copyWith(
          status: ActivityStatus.submitted,
          submittedAt: now,
          uploadError: null,
        ));
    // Saving is queued before this starts, so the uploader sees it.
    _uploadNow();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Submitted. Sending it to the server.'),
      ));
  }

  /// Sends the corrections to a returned report. It needs internet: when it
  /// fails, they stay on the phone to send again.
  Future<void> _sendBack() async {
    final step = _activity.pendingWith;
    if (step == null || _sendingBack) return;
    final ok = await _confirm(
        'Send back for approval?',
        'It goes to ${step.party} again. You can only edit it after that if '
            'an approver rejects it.',
        'Send back');
    if (!ok || !mounted) return;
    _cancelLocationRequest();
    setState(() => _sendingBack = true);
    String message;
    try {
      final sent = await widget.uploader.sendBack(_activity);
      message = sent
          ? 'Sent back. It is waiting for ${step.party}.'
          : 'This report had already changed on the server. This is the '
              'latest version.';
      final saved = await widget.store.get(_activity.id);
      if (!mounted) return;
      if (saved != null) _activity = saved.copyWith(lastSection: _section);
    } on ApiException catch (e) {
      message = 'Not sent. ${e.message} Your corrections are saved on this '
          'phone.';
    } on FormatException catch (e) {
      message = 'Sent, but the reply could not be read. ${e.message}';
    }
    if (!mounted) return;
    setState(() => _sendingBack = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 6),
      ));
  }

  // ===================== UI =====================

  Widget _tabBody(ActivitySection section) {
    final a = _activity;
    return switch (section) {
      ActivitySection.approvalLog => ApprovalLogTab(activity: a),
      ActivitySection.accomplishment => AccomplishmentTab(
          rows: a.accomplishments,
          readOnly: _readOnly,
          onEdit: _editAccomplishment,
          onDelete: _deleteAccomplishment,
        ),
      ActivitySection.labour => _resourceTab(ResourceKind.labour),
      ActivitySection.equipment => _resourceTab(ResourceKind.equipment),
      ActivitySection.material => _resourceTab(ResourceKind.material),
      ActivitySection.remarks => RemarksTab(
          text: a.generalRemarks,
          readOnly: _readOnly,
          onSave: (text) {
            // Typed just before it was sent: too late to change it.
            if (_readOnly) return;
            _apply(_activity.copyWith(
              generalRemarks: text,
              updatedAt: DateTime.now(),
            ));
          },
        ),
      ActivitySection.images => ImagesTab(
          activity: a,
          readOnly: _readOnly,
          photoFile: widget.photos.file,
          cameraOpen: _cameraOpen,
          locating: _locating,
          locationError: _locationError,
          preciseOff: _preciseOff,
          onTakePhoto: _takePhoto,
          onViewPhoto: _viewPhoto,
          onCaptureLocation: _onCaptureLocation,
          onPinOnMap: _onPinOnMap,
          onOpenSettings: _gps.openAppSettings,
        ),
      ActivitySection.approval => ApprovalTab(
          activity: a,
          onSubmit: _submit,
          uploading: widget.uploader.busy,
          uploadProblem: widget.uploader.problem,
          onUploadNow: _uploadNow,
          onSendBack: _sendBack,
          sendingBack: _sendingBack,
        ),
    };
  }

  Widget _resourceTab(ResourceKind kind) => ResourceTab(
        kind: kind,
        rows: _activity.resources(kind),
        readOnly: _readOnly,
        onEdit: (row) => _editResource(kind, row),
        onDelete: (row) => _deleteResource(kind, row),
      );

  Widget? _addButton() {
    if (_readOnly) return null;
    final label = switch (_section) {
      ActivitySection.accomplishment => 'Add accomplishment',
      ActivitySection.labour => 'Add labour',
      ActivitySection.equipment => 'Add equipment',
      ActivitySection.material => 'Add material',
      _ => null,
    };
    if (label == null) return null;
    return FloatingActionButton.extended(
      onPressed: _add,
      icon: const Icon(Icons.add),
      label: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily Work Report'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Tooltip(
              message: 'PDF comes in a later update',
              child: FilledButton(
                onPressed: null,
                child: const Text('PDF'),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: _addButton(),
      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          SliverToBoxAdapter(
            child: SafeArea(
              top: false,
              bottom: false,
              child: Column(
                children: [
                  if (_activity.isReturned)
                    ReturnedNotice(activity: _activity),
                  ActivityDetailsCard(
                    activity: _activity,
                    // Locked once submitted, also while it is returned.
                    onEdit: _activity.isDraft ? _editDetails : null,
                  ),
                ],
              ),
            ),
          ),
          SliverOverlapAbsorber(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            sliver: SliverPersistentHeader(
              pinned: true,
              delegate:
                  PinnedTabBarHeader(sectionTabBar(context, _tabs, _activity)),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabs,
          children: [
            for (final section in ActivitySection.values) _tabBody(section),
          ],
        ),
      ),
    );
  }

}

/// The tab per section, with how many rows each has.
PreferredSizeWidget sectionTabBar(
    BuildContext context, TabController controller, Activity activity) {
  final colors = Theme.of(context).colorScheme;
  return TabBar(
    controller: controller,
    isScrollable: true,
    tabAlignment: TabAlignment.start,
    indicatorColor: Colors.red,
    tabs: [
      for (final section in ActivitySection.values)
        Tab(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(section.label),
              if ((activity.rowCount(section) ?? 0) > 0) ...[
                const SizedBox(width: 6),
                Badge(
                  label: Text('${activity.rowCount(section)}'),
                  backgroundColor: colors.primary,
                ),
              ] else if (activity.isFilled(section)) ...[
                const SizedBox(width: 6),
                const Icon(Icons.check_circle, size: 16, color: Colors.green),
              ],
            ],
          ),
        ),
    ],
  );
}

/// Keeps the tab bar pinned under the app bar while the details card
/// scrolls away.
class PinnedTabBarHeader extends SliverPersistentHeaderDelegate {
  PinnedTabBarHeader(this.tabBar);
  final PreferredSizeWidget tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;
  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: overlaps ? 2 : 0,
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(PinnedTabBarHeader oldDelegate) => true;
}

/// The yellow card with the report's main details, as on the web system.
class ActivityDetailsCard extends StatelessWidget {
  const ActivityDetailsCard({
    super.key,
    required this.activity,
    required this.onEdit,
    this.submittedBy,
  });

  final Activity activity;
  final VoidCallback? onEdit;

  /// Shown for a report from the Package tab, which may be someone else's.
  final String? submittedBy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelLarge
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final valueStyle =
        theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold);

    Widget column(String label, String value, CrossAxisAlignment align) =>
        Expanded(
          child: Column(
            crossAxisAlignment: align,
            children: [
              Text(label, style: labelStyle),
              Text(value.isEmpty ? '-' : value, style: valueStyle),
            ],
          ),
        );

    Widget inline(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$label: ', style: labelStyle),
            TextSpan(text: value.isEmpty ? '-' : value, style: valueStyle),
          ])),
        );

    Widget stacked(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: labelStyle),
              Text(value, style: valueStyle),
            ],
          ),
        );

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      color: const Color(0xFFFFF8E1),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                column('RMU', activity.rmuName, CrossAxisAlignment.start),
                column('CODE', activity.rmuCode, CrossAxisAlignment.center),
                column('DIVISION', activity.division, CrossAxisAlignment.end),
              ],
            ),
            inline('CREW NAME', activity.crewName),
            if (submittedBy != null) inline('SUBMITTED BY', submittedBy!),
            inline('SN', activity.sn?.toString() ?? 'Given after upload'),
            stacked('REFERENCE NUMBER', activity.referenceNumber),
            inline('REPORTED AT', formatDay(activity.date)),
            inline('WEEK NO', '${activity.weekNo}'),
            const SizedBox(height: 12),
            Row(
              children: [
                _StatusChip(activity),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Last edited ${formatDateTime(activity.updatedAt)}',
                    style: theme.textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (onEdit != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit),
                  label: const Text('Edit Details'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.activity);
  final Activity activity;

  @override
  Widget build(BuildContext context) {
    // On the server, the chip shows the approval status, e.g. "1/3 pending".
    final (icon, label, color) = activity.isApprovalCompleted
            ? (Icons.verified, activity.approvalStatusLabel,
                Colors.green.shade100)
            : activity.isReturned
                ? (Icons.assignment_return,
                    // Short: a longer one doesn't fit next to the time.
                    'Rejected · ${activity.approvalsDone}/${approvalLine.length}',
                    Colors.red.shade100)
                : activity.isUploaded
                    ? (Icons.hourglass_top, activity.approvalStatusLabel,
                        Colors.yellow.shade100)
                    : activity.waitingToUpload
                        ? (Icons.cloud_upload, 'Waiting to upload',
                            Colors.blue.shade100)
                        : activity.uploadError != null
                            ? (Icons.error_outline, 'Sent back',
                                Colors.red.shade100)
                            : (Icons.edit_note, 'Draft',
                                Colors.orange.shade100);
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: 18),
      label: Text(label),
      backgroundColor: color,
    );
  }
}

/// The status chip, for the activity list.
Widget activityStatusChip(Activity activity) => _StatusChip(activity);
