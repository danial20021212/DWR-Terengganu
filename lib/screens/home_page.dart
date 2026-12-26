import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/activity_api.dart';
import '../services/activity_store.dart';
import '../services/activity_uploader.dart';
import '../services/location_service.dart';
import '../services/package_cache.dart';
import '../services/photo_store.dart';
import '../services/report_photo_cache.dart';
import 'activities_page.dart';
import 'approvals_page.dart';
import 'package_reports_page.dart';
import 'profile_page.dart';

/// The signed-in user's home: a bottom bar between their own reports
/// (drafts, returned and submitted, which they work on), the reports waiting
/// for their approval (approvers only), their package's reports (everyone's,
/// read only) and their profile.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.user,
    required this.store,
    required this.photos,
    required this.locationService,
    required this.uploader,
    required this.onLogout,
    required this.api,
    required this.token,
    required this.onUnauthorized,
    required this.photoCache,
    required this.packageCache,
    required this.sessionExpired,
    required this.onRefreshAccount,
    required this.onChangePassword,
  });

  final AppUser user;
  final ActivityStore store;
  final PhotoStore photos;
  final LocationService locationService;
  final ActivityUploader uploader;
  final Future<void> Function() onLogout;
  final ActivityApi api;
  final String? Function() token;
  final Future<void> Function(String token) onUnauthorized;
  final ReportPhotoCache photoCache;

  /// The Package tab's lists and reports saved on the phone.
  final PackageCache packageCache;

  /// The server refused the saved token (see AuthService.sessionExpired).
  final bool sessionExpired;

  /// Gets the account's details from the server. Throws ApiException.
  final Future<void> Function() onRefreshAccount;

  /// Throws ApiException with a message for the user.
  final Future<void> Function(String currentPassword, String newPassword)
      onChangePassword;

  @override
  State<HomePage> createState() => _HomePageState();
}

enum _Tab { mine, approvals, package, profile }

class _HomePageState extends State<HomePage> {
  _Tab _selected = _Tab.mine;

  /// The Package and Profile tabs are built the first time they are opened,
  /// so the server is not asked for the package's reports until the user
  /// wants them. They are kept after that. Approvals is built at once, for
  /// the count on its icon.
  final _opened = {_Tab.mine, _Tab.approvals};

  /// How many reports wait for the user's approval. Null: not known.
  int? _waiting;

  /// How many reports the user approved or rejected here, so the Approvals
  /// and Package lists both load again after one.
  int _decisions = 0;

  void _decided() {
    if (mounted) setState(() => _decisions++);
  }

  /// The tabs this user has. The server may change their level.
  List<_Tab> get _tabs => [
        for (final tab in _Tab.values)
          if (tab != _Tab.approvals || widget.user.isApprover) tab,
      ];

  Widget _page(_Tab tab) => switch (tab) {
        _ when !_opened.contains(tab) => const SizedBox.shrink(),
        _Tab.mine => ActivitiesPage(
            user: widget.user,
            store: widget.store,
            photos: widget.photos,
            locationService: widget.locationService,
            uploader: widget.uploader,
          ),
        _Tab.approvals => ApprovalsPage(
            user: widget.user,
            api: widget.api,
            token: widget.token,
            onUnauthorized: widget.onUnauthorized,
            photos: widget.photos,
            photoCache: widget.photoCache,
            cache: widget.packageCache,
            visible: _selected == _Tab.approvals,
            decisions: _decisions,
            onDecided: _decided,
            onCount: (count) {
              if (mounted) setState(() => _waiting = count);
            },
          ),
        _Tab.package => PackageReportsPage(
            user: widget.user,
            api: widget.api,
            token: widget.token,
            onUnauthorized: widget.onUnauthorized,
            photos: widget.photos,
            photoCache: widget.photoCache,
            cache: widget.packageCache,
            visible: _selected == _Tab.package,
            decisions: _decisions,
            onDecided: _decided,
          ),
        _Tab.profile => ProfilePage(
            user: widget.user,
            store: widget.store,
            uploader: widget.uploader,
            sessionExpired: widget.sessionExpired,
            onRefresh: widget.onRefreshAccount,
            onChangePassword: widget.onChangePassword,
            onLogout: widget.onLogout,
            visible: _selected == _Tab.profile,
          ),
      };

  Widget _approvalsIcon(IconData icon) => Badge(
        isLabelVisible: (_waiting ?? 0) > 0,
        label: Text('$_waiting'),
        child: Icon(icon),
      );

  NavigationDestination _destination(_Tab tab) => switch (tab) {
        _Tab.mine => const NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: 'My reports',
          ),
        _Tab.approvals => NavigationDestination(
            icon: _approvalsIcon(Icons.fact_check_outlined),
            selectedIcon: _approvalsIcon(Icons.fact_check),
            label: 'Approvals',
          ),
        _Tab.package => const NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups),
            label: 'Package',
          ),
        _Tab.profile => const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
      };

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    // Approvals goes when the account is no longer an approver's.
    if (!tabs.contains(_selected)) _selected = _Tab.mine;
    final index = tabs.indexOf(_selected);
    return Scaffold(
      body: IndexedStack(
        index: index,
        children: [
          // Keyed, so the pages keep their state when a tab comes or goes.
          for (final tab in tabs)
            KeyedSubtree(key: ValueKey(tab), child: _page(tab)),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() {
          _selected = tabs[i];
          _opened.add(tabs[i]);
        }),
        destinations: [for (final tab in tabs) _destination(tab)],
      ),
    );
  }
}
