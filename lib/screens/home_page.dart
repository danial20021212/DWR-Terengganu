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
import 'package_reports_page.dart';
import 'profile_page.dart';

/// The signed-in user's home: a bottom bar between their own reports
/// (drafts and submitted, which they work on), their package's reports
/// (everyone's, read only) and their profile.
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

class _HomePageState extends State<HomePage> {
  static const _package = 1;
  static const _profile = 2;

  int _index = 0;

  /// The Package and Profile tabs are built the first time they are opened,
  /// so the server is not asked for the package's reports until the user
  /// wants them. They are kept after that.
  final _opened = <int>{0};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          ActivitiesPage(
            user: widget.user,
            store: widget.store,
            photos: widget.photos,
            locationService: widget.locationService,
            uploader: widget.uploader,
          ),
          if (_opened.contains(_package))
            PackageReportsPage(
              user: widget.user,
              api: widget.api,
              token: widget.token,
              onUnauthorized: widget.onUnauthorized,
              photos: widget.photos,
              photoCache: widget.photoCache,
              cache: widget.packageCache,
              visible: _index == _package,
            )
          else
            const SizedBox.shrink(),
          if (_opened.contains(_profile))
            ProfilePage(
              user: widget.user,
              store: widget.store,
              uploader: widget.uploader,
              sessionExpired: widget.sessionExpired,
              onRefresh: widget.onRefreshAccount,
              onChangePassword: widget.onChangePassword,
              onLogout: widget.onLogout,
              visible: _index == _profile,
            )
          else
            const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          _opened.add(i);
        }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: 'My reports',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups),
            label: 'Package',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
