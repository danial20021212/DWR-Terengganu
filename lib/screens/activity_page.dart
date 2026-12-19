import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../models/activity.dart';
import '../models/app_user.dart';
import '../services/activity_store.dart';
import '../utils/format.dart';
import '../widgets/activity_editors.dart';
import '../widgets/activity_tabs.dart';
import 'activity_details_page.dart';

/// One activity: its main details on top, then a tab per section. Every
/// change is saved on the phone straight away, so the worker can leave at
/// any time and continue later.
class ActivityPage extends StatefulWidget {
  const ActivityPage({
    super.key,
    required this.user,
    required this.store,
    required this.activity,
  });

  final AppUser user;
  final ActivityStore store;
  final Activity activity;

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

  bool get _readOnly => _activity.isSubmitted;
  ActivitySection get _section => ActivitySection.values[_tabs.index];

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_tabChanged);
  }

  @override
  void dispose() {
    _tabs.removeListener(_tabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _tabChanged() {
    if (_tabs.indexIsChanging) return;
    setState(() {}); // The Add button depends on the tab.
    if (_section == _activity.lastSection) return;
    // Remember the tab without counting it as an edit.
    _activity = _activity.copyWith(lastSection: _section);
    widget.store.save(_activity);
  }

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
    final result = await showAccomplishmentEditor(context, row: row);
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Submit for approval?'),
        content: const Text(
          'After submitting, this activity can no longer be edited.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final now = DateTime.now();
    _update((a) => a.copyWith(
          status: ActivityStatus.submitted,
          submittedAt: now,
        ));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Submitted. It is now in the Submitted list.'),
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
          onSave: (text) => _apply(_activity.copyWith(
            generalRemarks: text,
            updatedAt: DateTime.now(),
          )),
        ),
      ActivitySection.images => const ImagesTab(),
      ActivitySection.approval => ApprovalTab(activity: a, onSubmit: _submit),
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
              child: _DetailsCard(
                activity: _activity,
                onEdit: _readOnly ? null : _editDetails,
              ),
            ),
          ),
          SliverOverlapAbsorber(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            sliver: SliverPersistentHeader(
              pinned: true,
              delegate: _TabBarHeader(_buildTabBar(context)),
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

  PreferredSizeWidget _buildTabBar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TabBar(
      controller: _tabs,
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
                if ((_activity.rowCount(section) ?? 0) > 0) ...[
                  const SizedBox(width: 6),
                  Badge(
                    label: Text('${_activity.rowCount(section)}'),
                    backgroundColor: colors.primary,
                  ),
                ] else if (_activity.isFilled(section)) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.check_circle, size: 16, color: Colors.green),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Keeps the tab bar pinned under the app bar while the details card
/// scrolls away.
class _TabBarHeader extends SliverPersistentHeaderDelegate {
  _TabBarHeader(this.tabBar);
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
  bool shouldRebuild(_TabBarHeader oldDelegate) => true;
}

/// The yellow card with the report's main details, as on the web system.
class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.activity, required this.onEdit});

  final Activity activity;
  final VoidCallback? onEdit;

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
            inline('SN', activity.sn?.toString() ?? 'Given after upload'),
            stacked('REFERENCE NUMBER', activity.referenceNumber),
            inline('REPORTED AT', formatDay(activity.date)),
            inline('WEEK NO', '${activity.weekNo}'),
            stacked('ACTIVITY', activity.activityLabel),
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
    final submitted = activity.isSubmitted;
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(submitted ? Icons.send : Icons.edit_note, size: 18),
      label: Text(submitted ? 'Submitted' : 'Draft'),
      backgroundColor:
          submitted ? Colors.green.shade100 : Colors.orange.shade100,
    );
  }
}

/// The status chip, for the activity list.
Widget activityStatusChip(Activity activity) => _StatusChip(activity);
