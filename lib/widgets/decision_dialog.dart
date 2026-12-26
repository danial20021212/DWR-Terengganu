import 'package:flutter/material.dart';

import '../data/reference_data.dart';

/// Asks to confirm approving or rejecting a report at [step], with a
/// comment: optional to approve, required to reject. Returns the comment,
/// or null when cancelled.
Future<String?> showDecisionDialog(
  BuildContext context, {
  required bool approve,
  required ApprovalStep step,
  required String submittedBy,
}) =>
    showDialog<String>(
      context: context,
      // A typed comment is not lost by a tap next to the dialog.
      barrierDismissible: false,
      builder: (_) => _DecisionDialog(
          approve: approve, step: step, submittedBy: submittedBy),
    );

class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({
    required this.approve,
    required this.step,
    required this.submittedBy,
  });

  final bool approve;
  final ApprovalStep step;
  final String submittedBy;

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  /// As the server allows (MAX_COMMENT_LENGTH in the backend's
  /// routes/dailyWorkReports.js).
  static const maxLength = 1000;

  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final approve = widget.approve;
    final by =
        widget.submittedBy.isEmpty ? 'the worker' : widget.submittedBy;
    final ready = approve || _comment.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(approve ? 'Approve this report?' : 'Reject this report?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(approve
                ? 'This is the ${widget.step.party} approval, '
                    '${widget.step.slot} of ${approvalLine.length}.'
                : 'It goes back to $by to correct, and then waits for the '
                    '${widget.step.party} approval again.'),
            const SizedBox(height: 16),
            TextField(
              controller: _comment,
              autofocus: !approve,
              minLines: 2,
              maxLines: 6,
              maxLength: maxLength,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText:
                    approve ? 'Comment (optional)' : 'What to correct *',
                alignLabelWithHint: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: approve
              ? null
              : FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
          onPressed: ready
              ? () => Navigator.pop(context, _comment.text.trim())
              : null,
          child: Text(approve ? 'Approve' : 'Reject'),
        ),
      ],
    );
  }
}
