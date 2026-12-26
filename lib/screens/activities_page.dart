import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/activity.dart';
import '../models/app_user.dart';
import '../services/activity_store.dart';
import '../services/activity_uploader.dart';
import '../services/location_service.dart';
import '../services/photo_store.dart';
import '../utils/format.dart';
import 'activity_details_page.dart';
import 'activity_page.dart';

/// The signed-in user's activities: drafts to continue, reports an approver
/// returned to correct, and submitted ones.
class ActivitiesPage extends StatefulWidget {
  const ActivitiesPage({
    super.key,
    required this.user,
    required this.store,
    required this.photos,
    required this.locationService,
    required this.uploader,
  });

  final AppUser user;
  final ActivityStore store;
  final PhotoStore photos;
  final LocationService locationService;
  final ActivityUploader uploader;

  @override
  State<ActivitiesPage> createState() => _ActivitiesPageState();
}

class _ActivitiesPageState extends State<ActivitiesPage> {
  List<Activity> _all = [];
  bool _loading = true;

  // Coming back to the app, e.g. after the phone got signal back, is a good
  // time to send what is waiting.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => _upload());
    widget.uploader.addListener(_uploaderChanged);
    _start();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.uploader.removeListener(_uploaderChanged);
    super.dispose();
  }

  Future<void> _start() async {
    await _reload();
    await _recoverPhoto();
    _upload();
  }

  Future<void> _upload() => widget.uploader.uploadAll(widget.user.id);

  void _uploaderChanged() {
    // Show SNs as they come, and what the server sent back.
    _reload();
  }

  /// Android only: if the app was closed while the camera was open, attach
  /// the photo that was taken to its activity and open it.
  Future<void> _recoverPhoto() async {
    final pending = await widget.photos.loadPending();
    if (pending == null) return;
    final names = <String>[];
    if (Platform.isAndroid) {
      try {
        final lost = await ImagePicker().retrieveLostData();
        final files = lost.files ?? [if (lost.file != null) lost.file!];
        for (final file in files) {
          names.add(await widget.photos.save(file));
        }
      } catch (_) {
        // Nothing to recover.
      }
    }
    await widget.photos.clearPending();
    // A photo taken by another account is not given to this one.
    if (names.isEmpty || pending.userId != widget.user.id) return;
    final activity =
        _all.where((a) => a.id == pending.activityId && a.canEdit).firstOrNull;
    if (activity == null) {
      await widget.photos.delete(names);
      return;
    }
    final kind = pending.kind;
    final updated = activity
        .withPhotos(kind, [...activity.photos(kind), ...names])
        .copyWith(
          updatedAt: DateTime.now(),
          lastSection: ActivitySection.images,
        );
    await widget.store.save(updated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('The photo you took was added to its activity.'),
    ));
    await _open(updated, locateNow: updated.location == null);
  }

  Future<void> _reload() async {
    final all = await widget.store.load(widget.user.id);
    if (!mounted) return;
    setState(() {
      _all = all;
      _loading = false;
    });
  }

  Future<void> _create() async {
    final created = await Navigator.push<Activity>(
      context,
      MaterialPageRoute(builder: (_) => ActivityDetailsPage(user: widget.user)),
    );
    if (created == null || !mounted) return;
    await widget.store.save(created);
    if (!mounted) return;
    await _open(created);
  }

  /// [locateNow]: start getting the GPS location as the page opens (after
  /// a photo was recovered, since its location request was lost).
  Future<void> _open(Activity activity, {bool locateNow = false}) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ActivityPage(
          user: widget.user,
          store: widget.store,
          photos: widget.photos,
          locationService: widget.locationService,
          uploader: widget.uploader,
          activity: activity,
          locateNow: locateNow,
        ),
      ),
    );
    // Show what was changed there.
    await _reload();
  }

  Future<void> _delete(Activity activity) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete draft?'),
        content: Text(
          '${activity.rmuName}, ${activity.crewName}, '
          '${formatDay(activity.date)}.\n\n'
          'Everything filled in for it will be deleted from this phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.store.delete(activity.id);
    await widget.photos.delete(activity.allPhotos);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final drafts = _all.where((a) => a.isDraft).toList();
    final returned = _all.where((a) => a.isReturned).toList();
    final submitted =
        _all.where((a) => a.isSubmitted && !a.isReturned).toList();
    final creates = widget.user.createsReports;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Daily Work Report'),
              Text(
                widget.user.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          bottom: TabBar(
            // Three tabs with their counts need the room on a small phone.
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            tabs: [
              Tab(text: 'Drafts (${drafts.length})'),
              Tab(
                child: Text(
                  'Returned (${returned.length})',
                  style: returned.isEmpty
                      ? null
                      : TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontWeight: FontWeight.bold,
                        ),
                ),
              ),
              Tab(text: 'Submitted (${submitted.length})'),
            ],
          ),
        ),
        floatingActionButton: creates
            ? FloatingActionButton.extended(
                onPressed: _create,
                icon: const Icon(Icons.add),
                label: const Text('New activity'),
              )
            : null,
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _list(
                    drafts,
                    empty: 'No drafts.',
                    hint: creates
                        ? 'Tap New activity to start one. You can leave it '
                            'at any time and continue here later.'
                        : 'Site Workers create the reports. The ones waiting '
                            'for you are in Approvals.',
                  ),
                  _list(
                    returned,
                    empty: 'Nothing to correct.',
                    hint: 'Reports an approver rejected show here, with the '
                        'reason. Correct them and send them back.',
                  ),
                  _list(
                    submitted,
                    empty: 'Nothing submitted yet.',
                    hint: 'Finished activities show here after you submit '
                        'them from the Approval tab.',
                    header: _uploadBanner(submitted),
                  ),
                ],
              ),
      ),
    );
  }

  /// How many submitted activities the server doesn't have yet, and why.
  Widget? _uploadBanner(List<Activity> submitted) {
    final waiting = submitted.where((a) => a.waitingToUpload).length;
    if (waiting == 0) return null;
    final uploader = widget.uploader;
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ListTile(
              leading: uploader.busy
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  : const Icon(Icons.cloud_upload),
              title: Text(waiting == 1
                  ? '1 activity waiting to upload'
                  : '$waiting activities waiting to upload'),
              subtitle: Text(uploader.busy
                  ? 'Sending to the server…'
                  : uploader.problem ??
                      'They are sent when the phone has internet.'),
            ),
            FilledButton.tonalIcon(
              onPressed: uploader.busy ? null : _upload,
              icon: const Icon(Icons.sync),
              label: const Text('Upload now'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refresh() async {
    await _upload();
    await _reload();
  }

  Widget _list(List<Activity> items,
      {required String empty, required String hint, Widget? header}) {
    if (items.isEmpty) {
      final theme = Theme.of(context);
      // Scrollable, so pull to refresh works here too.
      return RefreshIndicator(
        onRefresh: _refresh,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.assignment_outlined,
                          size: 48, color: theme.colorScheme.outline),
                      const SizedBox(height: 12),
                      Text(empty, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 8),
                      Text(hint,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final offset = header == null ? 0 : 1;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        itemCount: items.length + offset,
        itemBuilder: (context, i) {
          if (i < offset) return header!;
          final activity = items[i - offset];
          return _ActivityCard(
            activity: activity,
            onOpen: () => _open(activity),
            onDelete: activity.isDraft ? () => _delete(activity) : null,
          );
        },
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.activity,
    required this.onOpen,
    required this.onDelete,
  });

  final Activity activity;
  final VoidCallback onOpen;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = activity;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${formatDay(a.date)} · ${a.rmuName} · ${a.crewName}',
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onDelete != null)
                    PopupMenuButton<void>(
                      tooltip: 'More',
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          onTap: onDelete,
                          child: const ListTile(
                            leading: Icon(Icons.delete_outline),
                            title: Text('Delete draft'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    )
                  else
                    const SizedBox(height: 48),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        a.activitySummary.isEmpty
                            ? 'No accomplishment yet'
                            : a.activitySummary,
                        style: theme.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    if (a.isDraft && a.uploadError != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Sent back by the server: ${a.uploadError}',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (a.isReturned)
                      if (a.lastRejection case final rejection?) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${rejection.name} (${rejection.role}): '
                          '“${rejection.comment}”',
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: theme.colorScheme.error),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        activityStatusChip(a),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            [
                              a.isSubmitted && a.submittedAt != null
                                  ? 'Submitted ${formatDateTime(a.submittedAt!)}'
                                  : 'Last edited ${formatDateTime(a.updatedAt)}',
                              if (a.sn != null) 'SN ${a.sn}',
                            ].join(' · '),
                            style: theme.textTheme.bodySmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
