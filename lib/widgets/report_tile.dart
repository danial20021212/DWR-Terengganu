import 'package:flutter/material.dart';

import '../models/report.dart';
import '../utils/format.dart';

/// One saved report in the list at the bottom of the page.
class ReportTile extends StatelessWidget {
  const ReportTile({
    super.key,
    required this.report,
    required this.selected,
    required this.onTap,
  });

  final Report report;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final missingLocation = report.isDraft && report.location == null;
    final photoCount = report.photos.length;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: selected ? colors.secondaryContainer : null,
      child: ListTile(
        onTap: onTap,
        title: Text(
          report.title.isEmpty ? 'Untitled report' : report.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${formatDateTime(report.updatedAt)} · '
              '$photoCount photo${photoCount == 1 ? '' : 's'}',
            ),
            if (missingLocation)
              Text('Location missing', style: TextStyle(color: colors.error)),
          ],
        ),
        trailing: _StatusLabel(isDraft: report.isDraft),
      ),
    );
  }
}

class _StatusLabel extends StatelessWidget {
  const _StatusLabel({required this.isDraft});
  final bool isDraft;

  @override
  Widget build(BuildContext context) {
    final color = isDraft ? Colors.orange.shade800 : Colors.green.shade700;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        isDraft ? 'Draft' : 'Submitted',
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
