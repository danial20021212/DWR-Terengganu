import 'dart:io';

import 'package:flutter/material.dart';

import '../models/activity.dart';
import '../services/activity_api.dart';
import '../services/photo_store.dart';
import '../services/report_photo_cache.dart';
import '../widgets/activity_tabs.dart';
import 'activity_page.dart';

/// Shown when the server refused the token.
const sessionExpiredForReports =
    'Your session has expired. Log out in Profile and sign in again to see '
    'the reports.';

/// A report opened from the Package tab: read from the server and shown
/// read only, like a submitted activity. It may be anyone's in the user's
/// package. The report shows straight away; its photos download after it.
class ReportViewPage extends StatefulWidget {
  const ReportViewPage({
    super.key,
    required this.summary,
    required this.userId,
    required this.api,
    required this.token,
    required this.onUnauthorized,
    required this.photos,
    required this.photoCache,
  });

  final ReportSummary summary;

  /// The signed-in user, to find their own photos on the phone.
  final int userId;
  final ActivityApi api;

  /// The token to read with. Null when the session has expired.
  final String? Function() token;

  /// The server refused the token (401).
  final Future<void> Function(String token) onUnauthorized;
  final PhotoStore photos;
  final ReportPhotoCache photoCache;

  @override
  State<ReportViewPage> createState() => _ReportViewPageState();
}

/// A photo of the report, as the server lists it.
class _ServerPhoto {
  const _ServerPhoto({
    required this.id,
    required this.kind,
    required this.url,
    required this.contentType,
    required this.fileName,
    required this.sizeBytes,
  });

  final int id;
  final PhotoKind kind;
  final String url;
  final String contentType;

  /// The name it had on the phone that took it.
  final String? fileName;
  final int? sizeBytes;

  /// Its name in the activity shown, so the Images tab can find its file.
  String get name => 'server_photo_$id';

  static List<_ServerPhoto> listOf(Map<String, dynamic> report) {
    final list = report['photos'];
    return [
      for (final p in list is List ? list : const [])
        if (p is Map<String, dynamic> && p['id'] is int && p['url'] is String)
          _ServerPhoto(
            id: p['id'] as int,
            kind: p['kind'] == 'after' ? PhotoKind.after : PhotoKind.before,
            url: p['url'] as String,
            contentType: p['contentType'] as String? ?? 'image/jpeg',
            fileName: p['fileName'] as String?,
            sizeBytes: p['sizeBytes'] is int ? p['sizeBytes'] as int : null,
          ),
    ];
  }
}

class _ReportViewPageState extends State<ReportViewPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: ActivitySection.values.length,
    vsync: this,
    initialIndex: ActivitySection.accomplishment.index,
  );

  /// The report, with the photos downloaded so far.
  Activity? _activity;
  bool _loading = true;
  String? _error;

  List<_ServerPhoto> _serverPhotos = const [];
  final _files = <String, File>{};
  bool _downloading = false;
  String? _photoProblem;

  ReportSummary get _summary => widget.summary;
  int get _missingPhotos =>
      _serverPhotos.where((p) => !_files.containsKey(p.name)).length;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final token = widget.token();
    if (token == null) {
      setState(() {
        _loading = false;
        _error = sessionExpiredForReports;
      });
      return;
    }
    try {
      final report = await widget.api.getReport(token, _summary.id);
      final activity = activityFromServer(
        report,
        userId: _summary.submittedById ?? 0,
        beforePhotos: const [],
        afterPhotos: const [],
      );
      if (!mounted) return;
      setState(() {
        _serverPhotos = _ServerPhoto.listOf(report);
        _activity = activity;
        _loading = false;
      });
      _downloadPhotos();
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.unauthorized) await widget.onUnauthorized(token);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.kind == ApiErrorKind.unauthorized
            ? sessionExpiredForReports
            : e.message;
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'This report could not be read. ${e.message}';
      });
    }
  }

  /// Gets the photos not shown yet, one by one, and shows each as it comes.
  Future<void> _downloadPhotos() async {
    if (_downloading || _missingPhotos == 0) return;
    final token = widget.token();
    if (token == null) {
      setState(() => _photoProblem = sessionExpiredForReports);
      return;
    }
    setState(() {
      _downloading = true;
      _photoProblem = null;
    });
    for (final photo in _serverPhotos) {
      if (!mounted) return;
      if (_files.containsKey(photo.name)) continue;
      try {
        final file = await _photoFile(token, photo);
        if (!mounted) return;
        setState(() {
          _files[photo.name] = file;
          _activity = _withShownPhotos(_activity!);
        });
      } on ApiException catch (e) {
        if (e.kind == ApiErrorKind.unauthorized) {
          await widget.onUnauthorized(token);
          _photoProblem = sessionExpiredForReports;
          break;
        }
        _photoProblem = e.message;
        // Without internet the next ones would fail the same way.
        if (e.kind == ApiErrorKind.network) break;
      } on FileSystemException {
        _photoProblem = 'A photo could not be saved on this phone.';
      }
    }
    if (mounted) setState(() => _downloading = false);
  }

  /// The photo's file: still on this phone when it is the user's own
  /// report, kept from an earlier visit, or downloaded now.
  Future<File> _photoFile(String token, _ServerPhoto photo) async {
    final own = photo.fileName;
    if (_summary.submittedById == widget.userId &&
        own != null &&
        PhotoStore.isSafeName(own)) {
      final file = widget.photos.file(own);
      if (file.existsSync() && file.lengthSync() == photo.sizeBytes) {
        return file;
      }
    }
    final cache = widget.photoCache;
    final kept = await cache.find(
        _summary.id, photo.id, photo.contentType, photo.sizeBytes);
    if (kept != null) return kept;
    final bytes = await widget.api.downloadPhoto(token, photo.url);
    return cache.save(_summary.id, photo.id, photo.contentType, bytes);
  }

  Activity _withShownPhotos(Activity activity) {
    List<String> shown(PhotoKind kind) => [
          for (final p in _serverPhotos)
            if (p.kind == kind && _files.containsKey(p.name)) p.name,
        ];
    return activity
        .withPhotos(PhotoKind.before, shown(PhotoKind.before))
        .withPhotos(PhotoKind.after, shown(PhotoKind.after));
  }

  void _viewPhoto(PhotoKind kind, String name) {
    final file = _files[name];
    if (file == null) return;
    final code = _activity?.mainActivityCode ?? '';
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
                  file,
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
                    child: Text(code.isEmpty
                        ? kind.label
                        : '${kind.label} · Activity Code: $code'),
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

  // ===================== UI =====================

  @override
  Widget build(BuildContext context) {
    final activity = _activity;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Daily Work Report'),
            Text(
              'SN ${_summary.id} · View only',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      body: activity == null
          ? _placeholder(theme)
          : NestedScrollView(
              headerSliverBuilder: (context, _) => [
                SliverToBoxAdapter(
                  child: SafeArea(
                    top: false,
                    bottom: false,
                    child: ActivityDetailsCard(
                      activity: activity,
                      onEdit: null,
                      submittedBy: _summary.submittedByName.isEmpty
                          ? null
                          : _summary.submittedById == widget.userId
                              ? '${_summary.submittedByName} (you)'
                              : _summary.submittedByName,
                    ),
                  ),
                ),
                SliverOverlapAbsorber(
                  handle:
                      NestedScrollView.sliverOverlapAbsorberHandleFor(context),
                  sliver: SliverPersistentHeader(
                    pinned: true,
                    delegate: PinnedTabBarHeader(
                        sectionTabBar(context, _tabs, activity)),
                  ),
                ),
              ],
              body: TabBarView(
                controller: _tabs,
                children: [
                  for (final section in ActivitySection.values)
                    _tabBody(section, activity),
                ],
              ),
            ),
    );
  }

  Widget _placeholder(ThemeData theme) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Loading the report…'),
          ],
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Could not open this report',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              _error ?? '',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabBody(ActivitySection section, Activity a) {
    void ignore(Object? _) {}
    Widget resources(ResourceKind kind) => ResourceTab(
          kind: kind,
          rows: a.resources(kind),
          readOnly: true,
          onEdit: ignore,
          onDelete: ignore,
        );
    return switch (section) {
      ActivitySection.approvalLog => ApprovalLogTab(activity: a),
      ActivitySection.accomplishment => AccomplishmentTab(
          rows: a.accomplishments,
          readOnly: true,
          onEdit: ignore,
          onDelete: ignore,
        ),
      ActivitySection.labour => resources(ResourceKind.labour),
      ActivitySection.equipment => resources(ResourceKind.equipment),
      ActivitySection.material => resources(ResourceKind.material),
      ActivitySection.remarks =>
        RemarksTab(text: a.generalRemarks, readOnly: true, onSave: ignore),
      ActivitySection.images => ImagesTab(
          activity: a,
          readOnly: true,
          photoFile: (name) => _files[name] ?? File(''),
          cameraOpen: false,
          locating: false,
          locationError: null,
          preciseOff: false,
          onTakePhoto: ignore,
          onViewPhoto: _viewPhoto,
          onCaptureLocation: () {},
          onPinOnMap: () {},
          onOpenSettings: () {},
          notice: _photoNotice(),
        ),
      ActivitySection.approval => ApprovalTab(activity: a, onSubmit: () {}),
    };
  }

  /// While photos download, or when some could not be.
  Widget? _photoNotice() {
    final total = _serverPhotos.length;
    final missing = _missingPhotos;
    if (total == 0 || missing == 0) return null;
    final theme = Theme.of(context);
    if (_downloading) {
      return Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: ListTile(
          leading: const SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          title: Text('Downloading photos… ${total - missing} of $total'),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      color: theme.colorScheme.errorContainer,
      child: ListTile(
        leading: Icon(Icons.cloud_off, color: theme.colorScheme.onErrorContainer),
        title: Text(missing == 1
            ? '1 photo could not be downloaded'
            : '$missing photos could not be downloaded'),
        subtitle: _photoProblem == null ? null : Text(_photoProblem!),
        trailing: TextButton(
          onPressed: _downloadPhotos,
          child: const Text('Retry'),
        ),
      ),
    );
  }
}
