import 'package:flutter/material.dart';

import '../models/activity.dart';
import '../models/app_user.dart';
import '../services/activity_store.dart';
import '../utils/format.dart';
import 'activity_details_page.dart';
import 'activity_page.dart';

/// The signed-in user's activities: drafts to continue, and submitted ones.
class ActivitiesPage extends StatefulWidget {
  const ActivitiesPage({
    super.key,
    required this.user,
    required this.store,
    required this.onLogout,
  });

  final AppUser user;
  final ActivityStore store;
  final VoidCallback onLogout;

  @override
  State<ActivitiesPage> createState() => _ActivitiesPageState();
}

class _ActivitiesPageState extends State<ActivitiesPage> {
  List<Activity> _all = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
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

  Future<void> _open(Activity activity) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ActivityPage(
          user: widget.user,
          store: widget.store,
          activity: activity,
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
          '${activity.activityLabel}, ${formatDay(activity.date)}.\n\n'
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
              onPressed: widget.onLogout,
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
                    Text(a.activityLabel,
                        style: theme.textTheme.bodyMedium,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final section in ActivitySection.fillable)
                          _SectionChip(
                            label: section.shortLabel,
                            filled: a.isFilled(section),
                          ),
                      ],
                    ),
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

/// A small marker showing whether a section has been filled in.
class _SectionChip extends StatelessWidget {
  const _SectionChip({required this.label, required this.filled});
  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = filled ? Colors.green.shade700 : colors.outline;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: filled ? Colors.green.shade50 : null,
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(filled ? Icons.check : Icons.circle_outlined,
              size: 14, color: color),
          const SizedBox(width: 4),
          Text(label,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: color)),
        ],
      ),
    );
  }
}
