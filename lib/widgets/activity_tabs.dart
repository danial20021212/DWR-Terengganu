import 'dart:async';

import 'package:flutter/material.dart';

import '../data/reference_data.dart';
import '../models/activity.dart';
import '../utils/format.dart';

/// The scrolling body of one tab, under the activity page's header.
/// Works with the page's NestedScrollView, so the pinned tab bar never
/// covers the top of the list.
class TabScroll extends StatelessWidget {
  const TabScroll({super.key, required this.name, required this.slivers});

  /// Keeps each tab's scroll position when switching tabs.
  final String name;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      bottom: false,
      child: Builder(
        builder: (context) => CustomScrollView(
          key: PageStorageKey<String>(name),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverOverlapInjector(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            ),
            SliverPadding(
              // Room at the bottom for the Add button.
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              sliver: SliverMainAxisGroup(slivers: slivers),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.message, {this.hint, this.icon});
  final String message;
  final String? hint;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
        child: Column(
          children: [
            if (icon != null)
              Icon(icon, size: 48, color: theme.colorScheme.outline),
            if (icon != null) const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium),
            if (hint != null) ...[
              const SizedBox(height: 8),
              Text(hint!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ],
        ),
      ),
    );
  }
}

/// A card that can be tapped to edit and swiped away to delete.
class _RowCard extends StatelessWidget {
  const _RowCard({
    required this.id,
    required this.readOnly,
    required this.onTap,
    required this.onDelete,
    required this.child,
  });

  final String id;
  final bool readOnly;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final card = Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: readOnly ? null : onTap, child: child),
    );
    if (readOnly) return card;
    final error = Theme.of(context).colorScheme.error;
    return Dismissible(
      key: ValueKey(id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: error,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => onDelete(),
      child: card,
    );
  }
}

// ===================== Approval log =====================

class ApprovalLogTab extends StatelessWidget {
  const ApprovalLogTab({super.key, required this.activity});
  final Activity activity;

  @override
  Widget build(BuildContext context) {
    final log = activity.approvalLog;
    return TabScroll(
      name: 'approvalLog',
      slivers: [
        if (log.isEmpty)
          _Empty(
            'No approval log is found!',
            hint: activity.isDraft
                ? 'Approvers\' decisions show here after the report is '
                    'submitted.'
                : 'Approvers\' decisions show here once they sign.',
          )
        else
          SliverList.builder(
            itemCount: log.length,
            itemBuilder: (context, i) {
              final entry = log[i];
              final colors = Theme.of(context).colorScheme;
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(child: Text('${i + 1}')),
                  title: Text(entry.name),
                  subtitle: Text([
                    entry.designation,
                    formatDateTime(entry.at),
                    if (entry.remarks.isNotEmpty) entry.remarks,
                  ].join('\n')),
                  isThreeLine: true,
                  trailing: Icon(
                    entry.approved ? Icons.check_circle : Icons.cancel,
                    color: entry.approved ? Colors.green : colors.error,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

// ===================== Accomplishment =====================

class AccomplishmentTab extends StatelessWidget {
  const AccomplishmentTab({
    super.key,
    required this.rows,
    required this.readOnly,
    required this.onEdit,
    required this.onDelete,
  });

  final List<AccomplishmentRow> rows;
  final bool readOnly;
  final ValueChanged<AccomplishmentRow> onEdit;
  final ValueChanged<AccomplishmentRow> onDelete;

  @override
  Widget build(BuildContext context) {
    return TabScroll(
      name: 'accomplishment',
      slivers: [
        if (rows.isEmpty)
          _Empty(
            'No accomplishment yet.',
            hint: readOnly ? null : 'Tap Add accomplishment to add the work '
                'done: route, chainage and quantity.',
            icon: Icons.checklist,
          )
        else
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              return _RowCard(
                id: row.id,
                readOnly: readOnly,
                onTap: () => onEdit(row),
                onDelete: () => onDelete(row),
                child: _AccomplishmentDetails(row),
              );
            },
          ),
      ],
    );
  }
}

class _AccomplishmentDetails extends StatelessWidget {
  const _AccomplishmentDetails(this.row);
  final AccomplishmentRow row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = [
      if (row.length != null) 'L ${formatNumber(row.length)}',
      if (row.width != null) 'W ${formatNumber(row.width)}',
      if (row.depth != null) 'D ${formatNumber(row.depth)}',
    ];
    final when = [
      if (row.arrive.isNotEmpty) row.arrive,
      if (row.depart.isNotEmpty) row.depart,
    ].join(' - ');
    final lines = [
      if (row.chainage.isNotEmpty) 'Chainage ${row.chainage}',
      [
        if (row.siteRef.isNotEmpty) 'Site ref ${row.siteRef}',
        if (when.isNotEmpty) when,
      ].join(' · '),
      if (size.isNotEmpty) '${size.join(' × ')} m',
      if (row.remarks.isNotEmpty) row.remarks,
    ].where((line) => line.isNotEmpty);

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Route ${row.routeNo}', style: theme.textTheme.titleMedium),
                for (final line in lines)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(line, style: theme.textTheme.bodyMedium),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatNumber(row.quantity),
                  style: theme.textTheme.titleLarge),
              Text(row.unit, style: theme.textTheme.bodySmall),
            ],
          ),
        ],
      ),
    );
  }
}

// ===================== Labour, equipment, material =====================

class ResourceTab extends StatelessWidget {
  const ResourceTab({
    super.key,
    required this.kind,
    required this.rows,
    required this.readOnly,
    required this.onEdit,
    required this.onDelete,
  });

  final ResourceKind kind;
  final List<ResourceRow> rows;
  final bool readOnly;
  final ValueChanged<ResourceRow> onEdit;
  final ValueChanged<ResourceRow> onDelete;

  @override
  Widget build(BuildContext context) {
    final name = kind.label.toLowerCase();
    return TabScroll(
      name: kind.name,
      slivers: [
        if (rows.isEmpty)
          _Empty(
            'No $name yet.',
            hint: readOnly ? null : 'Tap Add $name to add one.',
            icon: switch (kind) {
              ResourceKind.labour => Icons.groups,
              ResourceKind.equipment => Icons.local_shipping,
              ResourceKind.material => Icons.inventory_2,
            },
          )
        else
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              final theme = Theme.of(context);
              return _RowCard(
                id: row.id,
                readOnly: readOnly,
                onTap: () => onEdit(row),
                onDelete: () => onDelete(row),
                child: ListTile(
                  title: Text(row.description),
                  subtitle: Text([
                    if (row.code.isNotEmpty) row.code,
                    if (row.remarks.isNotEmpty) row.remarks,
                  ].join(' · ')),
                  trailing: Text(
                    '${formatNumber(row.quantity)} ${row.unit}'.trim(),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

// ===================== General remarks =====================

/// Saves while typing: shortly after the worker stops, when they leave the
/// tab, and when the app goes to the background.
class RemarksTab extends StatefulWidget {
  const RemarksTab({
    super.key,
    required this.text,
    required this.readOnly,
    required this.onSave,
  });

  final String text;
  final bool readOnly;

  /// Called with the latest text. Can be called while the tab is closing,
  /// so it must not rebuild the page.
  final ValueChanged<String> onSave;

  @override
  State<RemarksTab> createState() => _RemarksTabState();
}

class _RemarksTabState extends State<RemarksTab> {
  static const maxLength = 2000;

  late final _controller = TextEditingController(text: widget.text);
  late final _lifecycle = AppLifecycleListener(onInactive: _flush);
  Timer? _timer;
  bool _unsaved = false;

  @override
  void initState() {
    super.initState();
    _lifecycle; // Start listening.
  }

  @override
  void dispose() {
    _flush();
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String _) {
    _unsaved = true;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 600), _flush);
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    if (!_unsaved) return;
    _unsaved = false;
    widget.onSave(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return TabScroll(
      name: 'remarks',
      slivers: [
        SliverToBoxAdapter(
          child: TextField(
            controller: _controller,
            readOnly: widget.readOnly,
            onChanged: _changed,
            minLines: 6,
            maxLines: 14,
            maxLength: maxLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'General remarks',
              hintText: 'e.g. 1. PREMIX = 9000 KG',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
              helperText: 'Saved as you type.',
            ),
          ),
        ),
      ],
    );
  }
}

// ===================== Images =====================

class ImagesTab extends StatelessWidget {
  const ImagesTab({super.key});

  @override
  Widget build(BuildContext context) {
    return const TabScroll(
      name: 'images',
      slivers: [
        _Empty(
          'Photos come here soon.',
          hint: 'Before and after photos, with the GPS location, will be '
              'taken in this tab. For now, use Site report at the bottom of '
              'the home page.',
          icon: Icons.photo_camera_outlined,
        ),
      ],
    );
  }
}

// ===================== Approval =====================

class ApprovalTab extends StatelessWidget {
  const ApprovalTab({super.key, required this.activity, required this.onSubmit});

  final Activity activity;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = activity.missingForSubmit;
    final ready = missing.isEmpty;

    Widget check(bool ok, String text, {bool optional = false}) => ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            ok
                ? Icons.check_circle
                : optional
                    ? Icons.radio_button_unchecked
                    : Icons.error_outline,
            color: ok
                ? Colors.green
                : optional
                    ? theme.colorScheme.outline
                    : theme.colorScheme.error,
          ),
          title: Text(text),
        );

    String count(int n, String one, String many) =>
        n == 0 ? 'No $many' : '$n ${n == 1 ? one : many}';

    return TabScroll(
      name: 'approval',
      slivers: [
        SliverToBoxAdapter(
          child: activity.isSubmitted
              ? Card(
                  color: theme.colorScheme.secondaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.hourglass_top),
                    title: const Text('Submitted, waiting for approval'),
                    subtitle: Text(
                      '${activity.submittedAt == null ? '' : 'Submitted ${formatDateTime(activity.submittedAt!)}. '}'
                      'It can no longer be edited. Sending it to the server '
                      'comes in a later update.',
                    ),
                  ),
                )
              : Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Before you submit',
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 4),
                        for (final item in missing) check(false, item),
                        check(activity.accomplishments.isNotEmpty,
                            count(activity.accomplishments.length,
                                'accomplishment', 'accomplishments')),
                        check(activity.labour.isNotEmpty,
                            count(activity.labour.length, 'labour row',
                                'labour rows')),
                        check(activity.equipment.isNotEmpty,
                            count(activity.equipment.length, 'equipment row',
                                'equipment rows'),
                            optional: true),
                        check(activity.material.isNotEmpty,
                            count(activity.material.length, 'material row',
                                'material rows'),
                            optional: true),
                        check(activity.generalRemarks.trim().isNotEmpty,
                            activity.generalRemarks.trim().isEmpty
                                ? 'No general remarks'
                                : 'General remarks written',
                            optional: true),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: ready ? onSubmit : null,
                          icon: const Icon(Icons.send),
                          label: const Text('Submit for approval'),
                        ),
                        if (!ready)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'Fix the items marked in red first. The '
                              'others are optional.',
                              style: theme.textTheme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Text('Approval line', style: theme.textTheme.titleMedium),
          ),
        ),
        SliverList.builder(
          itemCount: approvalLine.length,
          itemBuilder: (context, i) {
            final step = approvalLine[i];
            final signed = i < activity.approvalLog.length;
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: CircleAvatar(
                backgroundColor: signed ? Colors.green : null,
                foregroundColor: signed ? Colors.white : null,
                child: Text('${step.slot}'),
              ),
              title: Text('${step.action} · ${step.designation}'),
              subtitle: Text(step.party),
              trailing: Text(
                signed
                    ? 'Signed'
                    : activity.isSubmitted
                        ? 'Waiting'
                        : '-',
                style: theme.textTheme.labelLarge,
              ),
            );
          },
        ),
      ],
    );
  }
}
