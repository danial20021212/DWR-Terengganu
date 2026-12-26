import 'package:flutter/material.dart';

import '../data/reference_data.dart';
import '../services/activity_api.dart';
import '../utils/format.dart';

/// "Today", "Yesterday" or e.g. "Mon, 21 Dec 2026".
class DayHeader extends StatelessWidget {
  const DayHeader(this.date, {super.key});
  final DateTime date;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = malaysiaToday();
    final label = date == today
        ? 'Today'
        : date == DateTime(today.year, today.month, today.day - 1)
            ? 'Yesterday'
            : '${_weekdays[date.weekday - 1]}, ${formatDay(date)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(
        label.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

/// A report in a list from the server: its main details and status.
class ReportCard extends StatelessWidget {
  const ReportCard({
    super.key,
    required this.report,
    required this.mine,
    required this.onOpen,
  });

  final ReportSummary report;

  /// Submitted by the signed-in user.
  final bool mine;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = report;
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${r.rmuName} · ${r.crewName}',
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (mine) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'You',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                r.activities.isEmpty ? 'No activities' : r.activities.join(', '),
                style: theme.textTheme.bodyMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _ApprovalDots(done: r.approvalsDone),
                  const SizedBox(width: 8),
                  Text(
                    r.returned ? '${r.statusLabel} · Rejected' : r.statusLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: r.isCompleted
                          ? Colors.green.shade800
                          : r.returned
                              ? theme.colorScheme.error
                              : null,
                    ),
                  ),
                  const Spacer(),
                  Text('SN ${r.id}', style: theme.textTheme.labelMedium),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        if (r.submittedByName.isNotEmpty)
                          'by ${r.submittedByName}',
                        if (r.submittedAt != null)
                          formatShortTime(r.submittedAt!),
                      ].join(' · '),
                      style: muted,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _Count(Icons.photo_camera_outlined, r.photoCount,
                      'photos', muted),
                  const SizedBox(width: 12),
                  _Count(Icons.engineering_outlined, r.labourCount,
                      'labour rows', muted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One dot per approval step: filled once that step has approved.
class _ApprovalDots extends StatelessWidget {
  const _ApprovalDots({required this.done});
  final int done;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return Semantics(
      label: '$done of ${approvalLine.length} approvals',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < approvalLine.length; i++)
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(right: 3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < done ? Colors.green : null,
                border: Border.all(
                  color: i < done ? Colors.green : outline,
                  width: 1.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.icon, this.count, this.what, this.style);
  final IconData icon;
  final int count;
  final String what;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$count $what',
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: style?.color),
            const SizedBox(width: 3),
            Text('$count', style: style),
          ],
        ),
      );
}
