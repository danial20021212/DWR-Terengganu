import 'dart:async';

import 'package:flutter/material.dart';

import '../data/reference_data.dart';
import '../models/app_user.dart';
import '../services/activity_api.dart';
import '../services/package_cache.dart';
import '../services/photo_store.dart';
import '../services/report_photo_cache.dart';
import '../utils/format.dart';
import 'report_view_page.dart';

/// How far back the list goes.
enum _Period {
  week('Last 7 days', 7),
  month('Last 30 days', 30),
  quarter('Last 90 days', 90),
  all('All time', null);

  const _Period(this.label, this.days);
  final String label;
  final int? days;

  /// The first report date in the period, in Malaysia. Null for all time.
  DateTime? get from {
    final days = this.days;
    if (days == null) return null;
    final today = malaysiaToday();
    return DateTime(today.year, today.month, today.day - (days - 1));
  }
}

/// The submitted reports of the user's package and RMU, from the server:
/// their own and everyone else's, read only. Admin and JKR see every package
/// and pick an RMU with chips, as does an account with a package but no RMU.
/// Filters by period, and searches by crew name or SN.
///
/// Works offline: each list loaded is saved on the phone (per RMU and
/// period, see [PackageCache]) and shows straight away the next time, while
/// the server is asked for the current one. Offline, search looks through
/// the saved list, and the server is asked again every 30 seconds while the
/// tab is on screen.
class PackageReportsPage extends StatefulWidget {
  const PackageReportsPage({
    super.key,
    required this.user,
    required this.api,
    required this.token,
    required this.onUnauthorized,
    required this.photos,
    required this.photoCache,
    required this.cache,
    required this.visible,
  });

  final AppUser user;
  final ActivityApi api;

  /// The token to read with. Null when the session has expired.
  final String? Function() token;

  /// The server refused the token (401).
  final Future<void> Function(String token) onUnauthorized;
  final PhotoStore photos;
  final ReportPhotoCache photoCache;
  final PackageCache cache;

  /// This tab is the one on screen.
  final bool visible;

  @override
  State<PackageReportsPage> createState() => _PackageReportsPageState();
}

class _PackageReportsPageState extends State<PackageReportsPage> {
  static const _pageSize = 30;

  /// Coming back to the tab or the app after this long loads the list again.
  static const _staleAfter = Duration(minutes: 5);

  /// Offline, the server is asked again this often while the tab shows.
  static const _retryAfter = Duration(seconds: 30);

  RmuOption? _rmu; // Null: every RMU.
  _Period _period = _Period.month;
  String _search = '';
  bool _searching = false;
  final _searchField = TextEditingController();
  Timer? _searchDelay;

  List<ReportSummary> _reports = [];
  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  /// The last try failed for lack of internet.
  bool _offline = false;

  /// When the server sent the list shown.
  DateTime? _updatedAt;

  /// The list shown is the one saved on the phone: the server has not
  /// answered since.
  bool _fromSaved = false;

  /// The view ([_viewKey]) and search the list shown is for.
  String? _shownView;
  String _shownSearch = '';

  /// The lists saved on the phone, by view, once read. Null: none saved.
  final _savedLists = <String, SavedList?>{};
  Timer? _retry;
  int _request = 0; // Increased so an older answer is ignored.

  List<RmuOption> _serverRmus = [];
  final _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;

  AppUser get _user => widget.user;
  bool get _hasNoPackage => !_user.seesAllReports && _user.package == null;
  bool get _stale =>
      _updatedAt == null || DateTime.now().difference(_updatedAt!) > _staleAfter;
  bool get _filtered => _rmu != null || _search.isNotEmpty;

  /// The account's own RMU, which the tab is kept to. Null when it may pick
  /// one: Admin and JKR, and an account without an RMU.
  RmuOption? get _ownRmu {
    final package = _user.package;
    final code = _user.rmuCode;
    if (_user.seesAllReports || package == null || code == null) return null;
    return RmuOption(
      package: package,
      rmuCode: code,
      rmuName: _user.rmuName ?? rmuByCode(code)?.name ?? code,
    );
  }

  /// The RMU the list shows. Null: every RMU the user may see.
  RmuOption? get _shownRmu => _ownRmu ?? _rmu;

  /// Which list the RMU and period picked give, to save it under.
  String get _viewKey {
    final rmu = _shownRmu;
    return '${rmu?.package ?? 'all'}-${rmu?.rmuCode ?? 'all'}-${_period.name}';
  }

  /// A saved list is only shown while the account has the package, RMU
  /// and level it was saved with.
  String get _accountKey =>
      '${_user.package}/${_user.rmuCode}/${_user.userLevel}';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _lifecycle = AppLifecycleListener(onResume: () {
      if (widget.visible && (_stale || _error != null)) _refresh();
    });
    _refresh();
  }

  @override
  void didUpdateWidget(PackageReportsPage old) {
    super.didUpdateWidget(old);
    if (old.user.package != _user.package ||
        old.user.rmuCode != _user.rmuCode ||
        old.user.userLevel != _user.userLevel) {
      // The server sent the account's package or RMU (e.g. the first check
      // after this update): start again with it. The lists saved for the
      // old ones are not wanted any more.
      _rmu = null;
      _savedLists.clear();
      _shownView = null;
      unawaited(widget.cache.clearLists(_user.id));
      _refresh();
    } else if (widget.visible &&
        !old.visible &&
        (_stale || _error != null)) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _retry?.cancel();
    _searchDelay?.cancel();
    _searchField.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 600) _loadPage(more: true);
  }

  Future<void> _refresh() async {
    if (_hasNoPackage) return;
    await Future.wait([_loadPage(), if (_ownRmu == null) _loadRmus()]);
  }

  /// The first page, or with [more] the next one. The list saved on the
  /// phone for the RMU and period picked shows while the first page loads,
  /// and stays when it can't be loaded.
  Future<void> _loadPage({bool more = false}) async {
    if (_hasNoPackage) return;
    if (more &&
        (_loading ||
            _loadingMore ||
            _fromSaved ||
            _offline ||
            _reports.length >= _total)) {
      return;
    }
    final request = more ? _request : ++_request;
    final view = _viewKey;
    final search = _search;
    if (!more) {
      _retry?.cancel();
      await _savedFor(view);
      if (!mounted || request != _request) return;
      // The list shown is for another RMU or period.
      if (_shownView != view) setState(_showSaved);
    }
    // A failed search shows the saved list, searched on the phone.
    bool shownIsOther() => _shownView != view || _shownSearch != search;

    final token = widget.token();
    if (token == null) {
      setState(() {
        _error = sessionExpiredForReports;
        _offline = false;
        if (!more && shownIsOther()) _showSaved();
      });
      return;
    }
    setState(() {
      if (more) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
    });
    try {
      final page = await widget.api.listReports(
        token,
        package: _shownRmu?.package,
        rmuCode: _shownRmu?.rmuCode,
        from: _period.from,
        search: search,
        offset: more ? _reports.length : 0,
        limit: _pageSize,
      );
      if (!mounted || request != _request) return;
      setState(() {
        if (more) {
          // A report submitted meanwhile shifts the pages by one.
          final shown = {for (final r in _reports) r.id};
          _reports = [
            ..._reports,
            ...page.reports.where((r) => !shown.contains(r.id)),
          ];
        } else {
          _reports = page.reports;
        }
        _total = page.total;
        _updatedAt = DateTime.now();
        _fromSaved = false;
        _shownView = view;
        _shownSearch = search;
        _error = null;
        _offline = false;
      });
      if (search.isEmpty) _save(view);
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.unauthorized) await widget.onUnauthorized(token);
      if (!mounted || request != _request) return;
      setState(() {
        _error = e.kind == ApiErrorKind.unauthorized
            ? sessionExpiredForReports
            : e.message;
        _offline = e.kind == ApiErrorKind.network;
        if (!more && shownIsOther()) _showSaved();
      });
      if (e.kind == ApiErrorKind.network || e.kind == ApiErrorKind.server) {
        _scheduleRetry();
      }
    } finally {
      if (mounted && request == _request) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  /// The list saved on the phone for [view], read once.
  Future<SavedList?> _savedFor(String view) async {
    if (_savedLists.containsKey(view)) return _savedLists[view];
    final saved = await widget.cache.loadList(_user.id, _accountKey, view);
    // A list the server sent meanwhile is newer.
    return _savedLists.putIfAbsent(view, () => saved);
  }

  /// Shows the list saved for the RMU and period picked, searched on the
  /// phone. Empty when none is saved. Call in setState.
  void _showSaved() {
    final view = _viewKey;
    final saved = _savedLists[view];
    final all = saved?.reports ?? const <ReportSummary>[];
    final search = _search;
    _reports = search.isEmpty
        ? all
        : [for (final r in all) if (_matches(r, search)) r];
    _total = search.isEmpty ? saved?.total ?? 0 : _reports.length;
    _updatedAt = saved?.savedAt;
    _fromSaved = saved != null;
    _shownView = view;
    _shownSearch = search;
  }

  /// As the server searches: the crew name contains [search], or the SN is
  /// that number.
  static bool _matches(ReportSummary report, String search) =>
      report.crewName.toLowerCase().contains(search.toLowerCase()) ||
      int.tryParse(search) == report.id;

  /// Saves the list shown as the one for [view].
  void _save(String view) {
    final list =
        SavedList(savedAt: _updatedAt!, total: _total, reports: _reports);
    _savedLists[view] = list;
    unawaited(widget.cache
        .saveList(_user.id, _accountKey, view, list)
        .catchError((Object e) => debugPrint('Could not save the list: $e')));
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(_retryAfter, () {
      // Off screen it waits: coming back to the tab asks again.
      if (mounted && widget.visible && _error != null) _refresh();
    });
  }

  /// The RMUs that have reports, for the filter. Without them the RMUs
  /// built into the app are offered.
  Future<void> _loadRmus() async {
    final token = widget.token();
    if (token == null) return;
    try {
      final found = await widget.api.rmuOptions(token);
      if (mounted) setState(() => _serverRmus = found);
    } on ApiException {
      // The built-in list will do.
    }
  }

  /// The RMU chips: the package's RMUs built into the app and the ones the
  /// server has reports for.
  List<RmuOption> get _rmuChoices {
    final byKey = <String, RmuOption>{};
    bool mine(int package) => _user.seesAllReports || package == _user.package;
    for (final r in rmus) {
      if (mine(r.package)) {
        byKey['${r.package}/${r.code}'] =
            RmuOption(package: r.package, rmuCode: r.code, rmuName: r.name);
      }
    }
    for (final o in _serverRmus) {
      if (mine(o.package)) byKey['${o.package}/${o.rmuCode}'] = o;
    }
    return byKey.values.toList()
      ..sort((a, b) => a.package != b.package
          ? a.package.compareTo(b.package)
          : a.rmuName.compareTo(b.rmuName));
  }

  void _pickRmu(RmuOption? rmu) {
    if (rmu?.rmuCode == _rmu?.rmuCode && rmu?.package == _rmu?.package) return;
    setState(() => _rmu = rmu);
    _jumpToTop();
    _loadPage();
  }

  void _pickPeriod(_Period period) {
    if (period == _period) return;
    setState(() => _period = period);
    _jumpToTop();
    _loadPage();
  }

  void _searchChanged(String text) {
    setState(() {}); // The clear button shows once there is text.
    _searchDelay?.cancel();
    // Wait until typing stops, so each letter doesn't ask the server.
    _searchDelay = Timer(const Duration(milliseconds: 400), () {
      if (text.trim() == _search) return;
      setState(() => _search = text.trim());
      _jumpToTop();
      _loadPage();
    });
  }

  void _closeSearch() {
    _searchDelay?.cancel();
    _searchField.clear();
    final hadSearch = _search.isNotEmpty;
    setState(() {
      _searching = false;
      _search = '';
    });
    if (hadSearch) _loadPage();
  }

  void _jumpToTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _open(ReportSummary report) => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReportViewPage(
            summary: report,
            userId: _user.id,
            api: widget.api,
            token: widget.token,
            onUnauthorized: widget.onUnauthorized,
            photos: widget.photos,
            photoCache: widget.photoCache,
            cache: widget.cache,
          ),
        ),
      );

  // ===================== UI =====================

  String get _title {
    if (_user.seesAllReports) return 'All packages';
    final own = _ownRmu;
    if (own != null) return 'Package ${own.package} · ${own.rmuName}';
    final package = _user.package;
    return package == null ? 'Package reports' : 'Package $package reports';
  }

  String get _updatedLine {
    final at = _updatedAt;
    if (at == null) return _loading ? 'Loading…' : 'Not loaded yet';
    final when = formatShortTime(at);
    if (!_fromSaved) return 'Updated $when';
    return _loading ? 'Saved $when · updating…' : 'Saved $when';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: _searching
            ? IconButton(
                tooltip: 'Close search',
                onPressed: _closeSearch,
                icon: const Icon(Icons.arrow_back),
              )
            : null,
        title: _searching
            ? TextField(
                controller: _searchField,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Crew name or SN',
                  border: InputBorder.none,
                ),
                onChanged: _searchChanged,
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_title),
                  Text(_updatedLine, style: theme.textTheme.bodySmall),
                ],
              ),
        actions: [
          if (!_searching && !_hasNoPackage)
            IconButton(
              tooltip: 'Search',
              onPressed: () => setState(() => _searching = true),
              icon: const Icon(Icons.search),
            ),
          if (_searching && _searchField.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              onPressed: () {
                _searchField.clear();
                _searchChanged('');
                setState(() {});
              },
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      body: _hasNoPackage
          ? _noPackage(theme)
          : Column(
              children: [
                _filters(theme),
                const Divider(height: 1),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refresh,
                    child: _body(theme),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _filters(ThemeData theme) {
    // An account with its own RMU sees only that one: nothing to pick.
    final choices = _ownRmu == null ? _rmuChoices : const <RmuOption>[];
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (choices.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  _rmuChip('All RMUs', null),
                  for (final rmu in choices)
                    _rmuChip(
                      _user.seesAllReports
                          ? 'P${rmu.package} ${rmu.rmuName}'
                          : rmu.rmuName,
                      rmu,
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                PopupMenuButton<_Period>(
                  tooltip: 'Period',
                  initialValue: _period,
                  onSelected: _pickPeriod,
                  itemBuilder: (_) => [
                    for (final p in _Period.values)
                      PopupMenuItem(value: p, child: Text(p.label)),
                  ],
                  child: Chip(
                    avatar: const Icon(Icons.date_range, size: 18),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_period.label),
                        const Icon(Icons.arrow_drop_down, size: 20),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _updatedAt == null
                        ? ''
                        : _total == 1
                            ? '1 report'
                            : '$_total reports',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rmuChip(String label, RmuOption? rmu) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: rmu?.rmuCode == _rmu?.rmuCode &&
              rmu?.package == _rmu?.package,
          onSelected: (_) => _pickRmu(rmu),
        ),
      );

  Widget _body(ThemeData theme) {
    if (_reports.isEmpty) {
      if (_loading) return _scrollable(const CircularProgressIndicator());
      // Nothing from the server, and nothing saved for this list.
      if (_error != null && _updatedAt == null) {
        return _scrollable(_message(
          theme,
          icon: Icons.cloud_off,
          title: 'Could not load the reports',
          text: _offline
              ? "${_error!}\n\nThis list isn't saved on this phone yet. "
                  'Connect to the internet to load it.'
              : _error!,
          action: FilledButton.tonalIcon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ));
      }
      final own = _ownRmu;
      return _scrollable(Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _banner(theme),
            ),
          _message(
            theme,
            icon: Icons.inbox_outlined,
            title: 'No reports found',
            text: _filtered || _period != _Period.all
                ? own == null
                    ? 'Try another RMU or a longer period, or clear the '
                        'search.'
                    : 'Try a longer period, or clear the search.'
                : own == null
                    ? 'Reports submitted in your package show here.'
                    : 'Reports submitted in ${own.rmuName} show here.',
          ),
        ],
      ));
    }

    // Day headers between the reports, which come newest day first.
    final items = <Object>[];
    DateTime? day;
    for (final r in _reports) {
      if (r.date != day) items.add(day = r.date);
      items.add(r);
    }
    final hasBanner = _error != null;
    final offset = hasBanner ? 1 : 0;
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: items.length + offset + 1,
      itemBuilder: (context, i) {
        if (hasBanner && i == 0) return _banner(theme);
        final index = i - offset;
        if (index == items.length) return _footer(theme);
        final item = items[index];
        if (item is DateTime) return _DayHeader(item);
        final report = item as ReportSummary;
        return _ReportCard(
          report: report,
          mine: report.submittedById == _user.id,
          onOpen: () => _open(report),
        );
      },
    );
  }

  Widget _footer(ThemeData theme) {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_reports.length < _total) {
      // The rest is on the server only.
      if (_fromSaved || _offline) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '${_reports.length} of $_total reports are saved on this phone.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        );
      }
      return Center(
        child: TextButton(
          onPressed: () => _loadPage(more: true),
          child: const Text('Show more'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        _total == 1 ? 'That is the only report.' : 'That is all $_total reports.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall,
      ),
    );
  }

  /// The list is shown, but the last try to update it failed. Offline it
  /// says when the list shown was saved.
  Widget _banner(ThemeData theme) {
    final at = _updatedAt;
    if (_offline && at != null) {
      final when = formatShortTime(at);
      return Card(
        margin: const EdgeInsets.only(top: 8, bottom: 4),
        color: theme.colorScheme.secondaryContainer,
        child: ListTile(
          leading: Icon(Icons.cloud_off,
              color: theme.colorScheme.onSecondaryContainer),
          title: const Text('Offline'),
          subtitle: Text(_fromSaved && _search.isNotEmpty
              ? 'Searching only the list saved $when.'
              : 'Showing the list saved $when. It updates when the phone '
                  'has internet.'),
          trailing: TextButton(onPressed: _refresh, child: const Text('Retry')),
        ),
      );
    }
    return _errorBanner(theme);
  }

  Widget _errorBanner(ThemeData theme) => Card(
        margin: const EdgeInsets.only(top: 8, bottom: 4),
        color: theme.colorScheme.errorContainer,
        child: ListTile(
          leading:
              Icon(Icons.cloud_off, color: theme.colorScheme.onErrorContainer),
          title: const Text('Could not update the list'),
          subtitle: Text(_error!),
          trailing: TextButton(onPressed: _refresh, child: const Text('Retry')),
        ),
      );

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
      Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleMedium),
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
      );

  Widget _noPackage(ThemeData theme) => Center(
        child: _message(
          theme,
          icon: Icons.group_off_outlined,
          title: "Your account isn't linked to a package",
          text: "Ask your admin to link it to one. Your package's reports "
              'show here after that, the next time the app has internet.',
        ),
      );
}

/// "Today", "Yesterday" or e.g. "Mon, 21 Dec 2026".
class _DayHeader extends StatelessWidget {
  const _DayHeader(this.date);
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

class _ReportCard extends StatelessWidget {
  const _ReportCard({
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
                    r.statusLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: r.isCompleted ? Colors.green.shade800 : null,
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
