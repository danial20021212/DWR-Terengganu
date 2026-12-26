import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../data/reference_data.dart';
import '../models/activity.dart';
import '../utils/format.dart';
import 'location_box.dart';
import 'location_map.dart';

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
                ? 'Everything that happens to the report shows here after it '
                    'is submitted.'
                : 'Everything that happens to the report shows here once the '
                    'server has it.',
          )
        else
          SliverList.builder(
            itemCount: log.length,
            itemBuilder: (context, i) => _LogEntryCard(log[i], number: i + 1),
          ),
      ],
    );
  }
}

class _LogEntryCard extends StatelessWidget {
  const _LogEntryCard(this.entry, {required this.number});
  final ApprovalLogEntry entry;
  final int number;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final (icon, color) = switch (entry.action) {
      ApprovalAction.submitted => (Icons.send, theme.colorScheme.primary),
      ApprovalAction.approved => (Icons.check_circle, Colors.green),
      ApprovalAction.rejected => (Icons.cancel, theme.colorScheme.error),
      ApprovalAction.updated => (Icons.edit, theme.colorScheme.primary),
    };
    final changes = entry.changes;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(child: Text('$number')),
        title: Text(entry.action.label),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${entry.name} (${entry.role})'),
            Text(formatDateTime(entry.at), style: muted),
            if (entry.comment.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('“${entry.comment}”',
                    style: theme.textTheme.bodyMedium),
              ),
            if (changes != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(changes.isEmpty
                    ? 'Nothing was changed.'
                    : changes.map((c) => c.text).join('\n')),
              ),
          ],
        ),
        trailing: Icon(icon, color: color),
      ),
    );
  }
}

/// Why the report came back, for the worker who corrects it.
class ReturnedNotice extends StatelessWidget {
  const ReturnedNotice({super.key, required this.activity});
  final Activity activity;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rejection = activity.lastRejection;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: colors.errorContainer,
      child: ListTile(
        leading:
            Icon(Icons.assignment_return, color: colors.onErrorContainer),
        title: Text(rejection == null
            ? 'Rejected'
            : 'Rejected by ${rejection.name} (${rejection.role})'),
        subtitle: Text([
          if (rejection != null) '“${rejection.comment}”',
          'Correct the report, then send it back from the Approval tab. The '
              'date, RMU and crew stay as they are.',
        ].join('\n')),
      ),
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
                'done: activity, route, chainage and production value.',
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
    // Stored in metres; the length is shown in km where the activity
    // measures it in km, as it was typed.
    final inKm = itemByCode(activityCodes, row.activityCode)
            ?.formula
            .lengthInKm ??
        false;
    final size = [
      if (row.length case final length?)
        inKm
            ? 'L ${formatNumber(length / 1000, decimals: 6)} km'
            : 'L ${formatNumber(length)} m',
      if (row.width != null) 'W ${formatNumber(row.width)} m',
      if (row.depth != null) 'D ${formatNumber(row.depth)} m',
    ];
    final when = [
      if (row.arrive.isNotEmpty) row.arrive,
      if (row.depart.isNotEmpty) row.depart,
    ].join(' - ');
    final lines = [
      'Route ${row.routeNo}',
      if (row.chainage.isNotEmpty) 'Chainage ${row.chainage}',
      [
        if (row.siteRef.isNotEmpty) 'Site ref ${row.siteRef}',
        if (when.isNotEmpty) when,
      ].join(' · '),
      if (size.isNotEmpty) size.join(' × '),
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
                Text(
                  row.activityCode.isEmpty
                      ? 'Activity not chosen'
                      : row.activityLabel,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: row.activityCode.isEmpty
                        ? theme.colorScheme.error
                        : null,
                  ),
                ),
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
              Text(formatNumber(row.productionValue),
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

/// Before and after photos, and the activity's location. The page owns the
/// camera and GPS work, so it carries on when the worker switches tabs.
class ImagesTab extends StatelessWidget {
  const ImagesTab({
    super.key,
    required this.activity,
    required this.readOnly,
    required this.photoFile,
    required this.cameraOpen,
    required this.locating,
    required this.locationError,
    required this.preciseOff,
    required this.onTakePhoto,
    required this.onViewPhoto,
    required this.onCaptureLocation,
    required this.onPinOnMap,
    required this.onOpenSettings,
    this.notice,
  });

  final Activity activity;
  final bool readOnly;
  final File Function(String name) photoFile;

  /// Shown above the photos, e.g. while a report's photos download.
  final Widget? notice;
  final bool cameraOpen;
  final bool locating;
  final String? locationError;
  final bool preciseOff;
  final ValueChanged<PhotoKind> onTakePhoto;
  final void Function(PhotoKind kind, String name) onViewPhoto;
  final VoidCallback onCaptureLocation;
  final VoidCallback onPinOnMap;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final location = activity.location;
    final theme = Theme.of(context);
    return TabScroll(
      name: 'images',
      slivers: [
        if (notice != null) SliverToBoxAdapter(child: notice),
        for (final kind in PhotoKind.values)
          SliverToBoxAdapter(child: _photoSection(context, kind)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LocationBox(
                  location: location,
                  locating: locating,
                  error: locationError,
                  preciseOff: preciseOff,
                  onOpenSettings: onOpenSettings,
                ),
                if (location != null) ...[
                  const SizedBox(height: 8),
                  LocationMap(lat: location.lat, lng: location.lng),
                ],
                if (!readOnly) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: locating ? null : onCaptureLocation,
                          icon: const Icon(Icons.my_location),
                          label: const Text('Capture Location'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onPinOnMap,
                          icon: const Icon(Icons.push_pin),
                          label: const Text('Pin on Map'),
                        ),
                      ),
                    ],
                  ),
                  if (location == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'The first photo also records the GPS location.',
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _photoSection(BuildContext context, PhotoKind kind) {
    final names = activity.photos(kind);
    final theme = Theme.of(context);
    final full = activity.allPhotos.length >= maxPhotosPerActivity;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${kind.label} (${names.length})',
                    style: theme.textTheme.titleMedium),
              ),
              if (!readOnly)
                FilledButton.tonalIcon(
                  onPressed: cameraOpen || full ? null : () => onTakePhoto(kind),
                  icon: const Icon(Icons.photo_camera),
                  label: Text('${kind.label} photo'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (names.isEmpty)
            Text(
              readOnly ? 'No photos.' : 'No ${kind.label.toLowerCase()} '
                  'photos yet.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in names)
                  GestureDetector(
                    onTap: () => onViewPhoto(kind, name),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(
                        photoFile(name),
                        width: 96,
                        height: 96,
                        fit: BoxFit.cover,
                        cacheWidth: 288, // A small decode keeps memory low.
                        errorBuilder: (_, _, _) => Container(
                          width: 96,
                          height: 96,
                          color: Colors.black12,
                          child: const Icon(Icons.broken_image),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          if (full && !readOnly)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'An activity can have at most $maxPhotosPerActivity photos.',
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

// ===================== Approval =====================

class ApprovalTab extends StatelessWidget {
  const ApprovalTab({
    super.key,
    required this.activity,
    required this.onSubmit,
    this.uploading = false,
    this.uploadProblem,
    this.onUploadNow,
    this.onSendBack,
    this.sendingBack = false,
  });

  final Activity activity;
  final VoidCallback onSubmit;

  /// Sends a returned report back to the approver. Null where it is only
  /// viewed.
  final VoidCallback? onSendBack;

  /// It is being sent back right now.
  final bool sendingBack;

  /// The uploader is sending right now.
  final bool uploading;

  /// Why the last upload try stopped, e.g. no internet.
  final String? uploadProblem;
  final VoidCallback? onUploadNow;

  /// Where the report is on the approval line, for one on the server.
  Widget _statusCard(ThemeData theme) {
    final completed = activity.isApprovalCompleted;
    final rejection = activity.lastRejection;
    final (color, icon, title) = activity.isReturned
        ? (
            theme.colorScheme.errorContainer,
            const Icon(Icons.assignment_return),
            'Rejected by ${activity.pendingWith!.party}, waiting for '
                'corrections',
          )
        : completed
            ? (
                Colors.green.shade50,
                const Icon(Icons.verified, color: Colors.green),
                'Completed, approved by all',
              )
            : (
                theme.colorScheme.secondaryContainer,
                const Icon(Icons.hourglass_top),
                'Pending approval by ${activity.pendingWith!.party}',
              );
    return Card(
      color: color,
      child: ListTile(
        leading: icon,
        title: Text(title),
        subtitle: Text([
          if (activity.isReturned && rejection != null)
            '${rejection.name}: “${rejection.comment}”\n',
          'Status: ${activity.approvalStatusLabel}.',
          if (activity.submittedAt != null)
            'Submitted ${formatDateTime(activity.submittedAt!)}.',
          if (activity.uploadedAt != null)
            'Received by the server ${formatDateTime(activity.uploadedAt!)}.',
          'SN ${activity.sn}.',
          if (completed)
            'It can no longer be edited.'
          else if (!activity.isReturned)
            'It can only be edited if an approver rejects it.',
        ].join(' ')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TabScroll(
      name: 'approval',
      slivers: [
        if (activity.isDraft && activity.uploadError != null)
          SliverToBoxAdapter(
            child: Card(
              color: theme.colorScheme.errorContainer,
              child: ListTile(
                leading: Icon(Icons.error_outline,
                    color: theme.colorScheme.onErrorContainer),
                title: const Text('The server did not accept this activity'),
                subtitle: Text(
                    '${activity.uploadError}\nFix it and submit again.'),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: activity.isReturned && onSendBack != null
              ? _ReadyCard(
                  activity: activity,
                  title: 'Before you send it back',
                  button: sendingBack ? 'Sending…' : 'Send back for approval',
                  note: 'Needs internet. It goes to '
                      '${activity.pendingWith!.party} again.',
                  onPressed: sendingBack ? null : onSendBack,
                )
              : activity.isUploaded
                  ? _statusCard(theme)
                  : activity.waitingToUpload
                      ? _WaitingToUploadCard(
                          activity: activity,
                          uploading: uploading,
                          problem: uploadProblem,
                          onUploadNow: onUploadNow,
                        )
                      : _ReadyCard(
                          activity: activity,
                          title: 'Before you submit',
                          button: 'Submit for approval',
                          onPressed: onSubmit,
                        ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Approval line', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Each approval moves the status one step, from '
                  '0/${approvalLine.length} pending to '
                  '${approvalLine.length}/${approvalLine.length} completed. '
                  'A rejection keeps it where it is: the report is '
                  'corrected and goes to the same approver again.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        SliverList.builder(
          itemCount: approvalLine.length,
          itemBuilder: (context, i) {
            final step = approvalLine[i];
            final approved = activity.isUploaded && i < activity.approvalsDone;
            final pending = activity.pendingWith == step;
            final rejected = pending && activity.isReturned;
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: CircleAvatar(
                backgroundColor: approved
                    ? Colors.green
                    : rejected
                        ? theme.colorScheme.error
                        : pending
                            ? theme.colorScheme.primary
                            : null,
                foregroundColor: approved
                    ? Colors.white
                    : pending
                        ? theme.colorScheme.onPrimary
                        : null,
                child: Text('${step.slot}'),
              ),
              title: Text(step.party),
              trailing: Text(
                approved
                    ? 'Approved'
                    : rejected
                        ? 'Rejected'
                        : pending
                            ? 'Pending'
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

/// What the report has and still needs, with the button to submit it or send
/// it back.
class _ReadyCard extends StatelessWidget {
  const _ReadyCard({
    required this.activity,
    required this.title,
    required this.button,
    required this.onPressed,
    this.note,
  });

  final Activity activity;
  final String title;
  final String button;
  final String? note;

  /// Null while it can't be pressed. It is off as well while something the
  /// report needs is missing.
  final VoidCallback? onPressed;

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

    final below = ready
        ? note
        : 'Fix the items marked in red first. The others are optional.';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            // The "Add ..." items have their own lines below.
            for (final item in missing)
              if (!item.startsWith('Add ')) check(false, item),
            check(
                activity.accomplishments.isNotEmpty,
                count(activity.accomplishments.length, 'accomplishment',
                    'accomplishments')),
            check(activity.labour.isNotEmpty,
                count(activity.labour.length, 'labour row', 'labour rows')),
            check(
                activity.equipment.isNotEmpty,
                count(activity.equipment.length, 'equipment row',
                    'equipment rows'),
                optional: true),
            check(
                activity.material.isNotEmpty,
                count(activity.material.length, 'material row',
                    'material rows'),
                optional: true),
            check(activity.location != null,
                activity.location == null ? 'No location' : 'Location added'),
            check(activity.allPhotos.isNotEmpty,
                count(activity.allPhotos.length, 'photo', 'photos'),
                optional: true),
            check(
                activity.generalRemarks.trim().isNotEmpty,
                activity.generalRemarks.trim().isEmpty
                    ? 'No general remarks'
                    : 'General remarks written',
                optional: true),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: ready ? onPressed : null,
              icon: const Icon(Icons.send),
              label: Text(button),
            ),
            if (below != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  below,
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A submitted activity the server doesn't have yet.
class _WaitingToUploadCard extends StatelessWidget {
  const _WaitingToUploadCard({
    required this.activity,
    required this.uploading,
    required this.problem,
    required this.onUploadNow,
  });

  final Activity activity;
  final bool uploading;
  final String? problem;
  final VoidCallback? onUploadNow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ListTile(
              leading: uploading
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  : const Icon(Icons.cloud_upload),
              title: const Text('Submitted, waiting to upload'),
              subtitle: Text(
                '${activity.submittedAt == null ? '' : 'Submitted ${formatDateTime(activity.submittedAt!)}. '}'
                '${uploading ? 'Sending it to the server…' : problem ?? 'It is sent when the phone has internet.'}'
                '\nIt can no longer be edited.',
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: uploading ? null : onUploadNow,
              icon: const Icon(Icons.sync),
              label: const Text('Upload now'),
            ),
          ],
        ),
      ),
    );
  }
}
