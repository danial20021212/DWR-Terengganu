import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/activity_store.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/report_store.dart';
import '../services/report_uploader.dart';
import 'activities_page.dart';
import 'report_page.dart';

/// The signed-in home: daily work report activities, and the earlier
/// one-page site report with photos and GPS.
///
/// Both pages stay alive while switching, so the site report keeps its
/// unsaved form and keeps uploading in the background.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.user,
    required this.auth,
    required this.store,
    required this.activityStore,
    required this.uploader,
    required this.locationService,
  });

  final AppUser user;
  final AuthService auth;
  final ReportStore store;
  final ActivityStore activityStore;
  final ReportUploader uploader;
  final LocationService locationService;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _page = 0;

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'Your drafts and reports stay on this phone and come back when you '
          'sign in again. Signing in needs an internet connection.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok == true) await widget.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _page,
        children: [
          ActivitiesPage(
            user: widget.user,
            store: widget.activityStore,
            onLogout: _logout,
          ),
          ReportPage(
            user: widget.user,
            auth: widget.auth,
            store: widget.store,
            uploader: widget.uploader,
            locationService: widget.locationService,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _page,
        onDestinationSelected: (i) => setState(() => _page = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: 'Activities',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_camera_outlined),
            selectedIcon: Icon(Icons.photo_camera),
            label: 'Site report',
          ),
        ],
      ),
    );
  }
}
