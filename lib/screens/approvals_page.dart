import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/activity_api.dart';
import '../services/package_cache.dart';
import '../services/photo_store.dart';
import '../services/report_photo_cache.dart';
import '../utils/format.dart';
import '../widgets/report_card.dart';
import 'report_view_page.dart';

/// The reports waiting for the user to approve or reject, whatever their
/// date, the oldest day first. The server decides which ones they are. For
/// approvers only.
///
/// It needs internet: nothing is saved on the phone, since a report may have
/// been decided by someone else since.
class ApprovalsPage extends StatefulWidget {
  const ApprovalsPage({
    super.key,
    required this.user,
    required this.api,
    required this.token,
    required this.onUnauthorized,
    required this.photos,
    required this.photoCache,
    required this.cache,
    required this.visible,
    required this.decisions,
    required this.onDecided,
    required this.onCount,
  });

  final AppUser user;
  final ActivityApi api;

  /// The token to read with. Null when the session has expired.
  final String? Function() token;

  /// The server refused the token (401).
  final Future<void> Function(String token) onUnauthorized;
  final PhotoStore photos;
  final ReportPhotoCache photoCache;

  /// Where opened reports are saved, as the Package tab does.
  final PackageCache cache;

  /// This tab is on screen.
  final bool visible;

  /// Goes up when the user approved or rejected a report, here or in the
  /// Package tab: the list is loaded again then.
  final int decisions;
  final VoidCallback onDecided;

  /// Called with how many reports are waiting each time the server says.
  final ValueChanged<int> onCount;

  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> {
  /// The most the server sends at once. The others show once these are done.
  static const _limit = 200;

  List<ReportSummary> _reports = [];
  int _total = 0;
  bool _loading = false;
  String? _error;

  /// When the server sent the list shown. Null: not yet.
  DateTime? _updatedAt;
  int _request = 0; // Increased so an older answer is ignored.
  late final AppLifecycleListener _lifecycle;

  /// A Site Supervisor or Engineering Consultant acts in one package and RMU.
  bool get _hasNoRmu {
    final user = widget.user;
    return !user.seesAllReports &&
        (user.package == null || user.rmuCode == null);
  }

  @override
  void initState() {
    super.initState();
    // Also when another tab is on screen, for the count on the icon.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void didUpdateWidget(ApprovalsPage old) {
    super.didUpdateWidget(old);
    final user = widget.user;
    if (old.user.package != user.package ||
        old.user.rmuCode != user.rmuCode ||
        old.user.userLevel != user.userLevel) {
      _reports = [];
      _updatedAt = null;
      _refresh();
    } else if (old.decisions != widget.decisions ||
        (widget.visible && !old.visible)) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_hasNoRmu) return;
    final request = ++_request;
    final token = widget.token();
    // Called while the page builds too, so no setState here.
    _loading = token != null;
    if (token == null) {
      _error = sessionExpiredForReports;
      return;
    }
    try {
      final page =
          await widget.api.listReports(token, awaitingMe: true, limit: _limit);
      if (!mounted || request != _request) return;
      setState(() {
        _reports = page.reports;
        _total = page.total;
        _updatedAt = DateTime.now();
        _error = null;
        _loading = false;
      });
      widget.onCount(page.total);
    } on ApiException catch (e) {
      final expired = e.kind == ApiErrorKind.unauthorized;
      if (expired) await widget.onUnauthorized(token);
      if (!mounted || request != _request) return;
      setState(() {
        _error = expired ? sessionExpiredForReports : e.message;
        _loading = false;
      });
    }
  }

  Future<void> _open(ReportSummary report) => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReportViewPage(
            summary: report,
            userId: widget.user.id,
            api: widget.api,
            token: widget.token,
            onUnauthorized: widget.onUnauthorized,
            photos: widget.photos,
            photoCache: widget.photoCache,
            cache: widget.cache,
            onDecided: widget.onDecided,
          ),
        ),
      );

  // ===================== UI =====================

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final at = _updatedAt;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('To approve'),
            Text(
              at == null
                  ? (_loading ? 'Loading…' : 'Not loaded yet')
                  : 'Updated ${formatShortTime(at)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      body: _hasNoRmu
          ? _message(
              theme,
              icon: Icons.group_off_outlined,
              title: "Your account isn't linked to a package and RMU",
              text: 'Ask your admin to set them. The reports waiting for your '
                  'approval show here after that.',
            )
          : RefreshIndicator(onRefresh: _refresh, child: _body(theme)),
    );
  }

  Widget _body(ThemeData theme) {
    if (_reports.isEmpty) {
      final error = _error;
      return _scrollable(
        error != null
            ? _message(
                theme,
                icon: Icons.cloud_off,
                title: 'Could not load the reports',
                text: '$error\n\nApproving needs an internet connection.',
                action: FilledButton.tonalIcon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                ),
              )
            : _updatedAt == null
                ? const CircularProgressIndicator()
                : _message(
                    theme,
                    icon: Icons.task_alt,
                    title: 'Nothing to approve',
                    text: 'Reports waiting for your approval show here.',
                  ),
      );
    }

    // Day headers between the reports, which come oldest day first.
    final items = <Object>[];
    DateTime? day;
    for (final r in _reports) {
      if (r.date != day) items.add(day = r.date);
      items.add(r);
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        if (_error != null)
          Card(
            margin: const EdgeInsets.only(top: 8, bottom: 4),
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: Icon(Icons.cloud_off,
                  color: theme.colorScheme.onErrorContainer),
              title: const Text('Could not update the list'),
              subtitle: Text(_error!),
              trailing:
                  TextButton(onPressed: _refresh, child: const Text('Retry')),
            ),
          ),
        for (final item in items)
          if (item is DateTime)
            DayHeader(item)
          else if (item is ReportSummary)
            ReportCard(
              report: item,
              mine: false, // Nobody approves their own report.
              onOpen: () => _open(item),
            ),
        if (_total > _reports.length)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'The oldest ${_reports.length} of $_total. The others show once '
              'these are done.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  /// Pull to refresh needs something to scroll, even when the list is empty.
  Widget _scrollable(Widget child) => LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(child: child),
          ),
        ),
      );

  Widget _message(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String text,
    Widget? action,
  }) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: theme.colorScheme.outline),
              const SizedBox(height: 12),
              Text(title,
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (action != null) ...[const SizedBox(height: 16), action],
            ],
          ),
        ),
      );
}
