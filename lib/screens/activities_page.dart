import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/activity.dart';
import '../models/app_user.dart';
import '../services/activity_store.dart';
import '../services/location_service.dart';
import '../services/photo_store.dart';
import '../utils/format.dart';
import 'activity_details_page.dart';
import 'activity_page.dart';

/// The signed-in user's activities: drafts to continue, and submitted ones.
class ActivitiesPage extends StatefulWidget {
  const ActivitiesPage({
    super.key,
    required this.user,
    required this.store,
    required this.photos,
    required this.locationService,
    required this.onLogout,
  });

  final AppUser user;
  final ActivityStore store;
  final PhotoStore photos;
  final LocationService locationService;
  /// Signs out, after the worker confirmed.
  final Future<void> Function() onLogout;

  @override
  State<ActivitiesPage> createState() => _ActivitiesPageState();
}

class _ActivitiesPageState extends State<ActivitiesPage> {
  List<Activity> _all = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    await _reload();
    await _recoverPhoto();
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
        _all.where((a) => a.id == pending.activityId && a.isDraft).firstOrNull;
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
          activity: activity,
          locateNow: locateNow,
        ),
      ),
    );
    // Show what was changed there.
    await _reload();
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'Your drafts stay on this phone and come back when you sign in '
          'again. Signing in needs an internet connection.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok == true) await widget.onLogout();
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
    final submitted = _all.where((a) => a.isSubmitted).toList();
    return DefaultTabController(
      length: 2,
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
          actions: [
            TextButton.icon(
              onPressed: _logout,
              icon: const Icon(Icons.logout),
              label: const Text('Logout'),
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(text: 'Drafts (${drafts.length})'),
              Tab(text: 'Submitted (${submitted.length})'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _create,
          icon: const Icon(Icons.add),
          label: const Text('New activity'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _list(
                    drafts,
                    empty: 'No drafts.',
                    hint: 'Tap New activity to start one. You can leave it '
                        'at any time and continue here later.',
                  ),
                  _list(
                    submitted,
                    empty: 'Nothing submitted yet.',
                    hint: 'Finished activities show here after you submit '
                        'them from the Approval tab.',
                  ),
                ],
              ),
      ),
    );
  }

  Widget _list(List<Activity> items,
      {required String empty, required String hint}) {
    if (items.isEmpty) {
      final theme = Theme.of(context);
      return Center(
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
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        itemCount: items.length,
        itemBuilder: (context, i) => _ActivityCard(
          activity: items[i],
          onOpen: () => _open(items[i]),
          onDelete: items[i].isDraft ? () => _delete(items[i]) : null,
        ),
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
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        activityStatusChip(a),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            a.isSubmitted && a.submittedAt != null
                                ? 'Submitted ${formatDateTime(a.submittedAt!)}'
                                : 'Last edited ${formatDateTime(a.updatedAt)}',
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
