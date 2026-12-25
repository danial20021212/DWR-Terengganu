import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/activity_api.dart';
import '../services/activity_store.dart';
import '../services/activity_uploader.dart';
import '../services/location_service.dart';
import '../services/photo_store.dart';
import '../services/report_photo_cache.dart';
import 'activities_page.dart';
import 'package_reports_page.dart';

/// The signed-in user's home: a bottom bar between their own reports
/// (drafts and submitted, which they work on) and their package's reports
/// (everyone's, read only).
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

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;

  /// The Package tab is built the first time it is opened, so the server is
  /// not asked for the package's reports until the user wants them. It is
  /// kept after that.
  bool _packageOpened = false;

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
            onLogout: widget.onLogout,
          ),
          if (_packageOpened)
            PackageReportsPage(
              user: widget.user,
              api: widget.api,
              token: widget.token,
              onUnauthorized: widget.onUnauthorized,
              photos: widget.photos,
              photoCache: widget.photoCache,
              visible: _index == 1,
            )
          else
            const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          if (i == 1) _packageOpened = true;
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
        ],
      ),
    );
  }
}
