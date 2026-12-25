import 'package:flutter/material.dart';

import 'config/api_config.dart';
import 'screens/home_page.dart';
import 'screens/login_page.dart';
import 'services/activity_api.dart';
import 'services/activity_store.dart';
import 'services/activity_uploader.dart';
import 'services/auth_api.dart';
import 'services/auth_service.dart';
import 'services/location_service.dart';
import 'services/package_cache.dart';
import 'services/photo_store.dart';
import 'services/report_photo_cache.dart';
import 'services/session_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final photos = PhotoStore();
  await photos.init();

  final sessions = SessionStore();
  await sessions.clearIfFreshInstall();
  final auth = AuthService(
    api: AuthApi(config: ApiConfig.current),
    store: sessions,
    onSignedIn: (_) async {},
  );
  // Only reads the device, so a signed-in user gets in even offline.
  await auth.load();

  final activityStore = ActivityStore();
  final activityApi = ActivityApi(config: ApiConfig.current);
  final uploader = ActivityUploader(
    store: activityStore,
    api: activityApi,
    photos: photos,
    token: () => auth.sessionExpired ? null : auth.token,
    onUnauthorized: auth.markSessionExpired,
  );

  runApp(SiteReportApp(
    auth: auth,
    activityStore: activityStore,
    activityApi: activityApi,
    uploader: uploader,
    photos: photos,
    photoCache: ReportPhotoCache(),
    packageCache: PackageCache(),
    locationService: LocationService(),
  ));
}

class SiteReportApp extends StatefulWidget {
  const SiteReportApp({
    super.key,
    required this.auth,
    required this.activityStore,
    required this.activityApi,
    required this.uploader,
    required this.photos,
    required this.photoCache,
    required this.packageCache,
    required this.locationService,
  });

  final AuthService auth;
  final ActivityStore activityStore;
  final ActivityApi activityApi;
  final ActivityUploader uploader;
  final PhotoStore photos;
  final ReportPhotoCache photoCache;
  final PackageCache packageCache;
  final LocationService locationService;

  @override
  State<SiteReportApp> createState() => _SiteReportAppState();
}

class _SiteReportAppState extends State<SiteReportApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.auth.checkSession(force: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back to the app is a good time to check the session again,
    // e.g. after the phone got signal back.
    if (state == AppLifecycleState.resumed) widget.auth.checkSession();
  }

  /// Other people's reports are not kept on the phone after logging out.
  /// The user's own drafts and reports are.
  Future<void> _logout(int userId) async {
    try {
      await widget.packageCache.clear(userId);
      await widget.photoCache.clear();
    } catch (e) {
      debugPrint('Could not delete the saved Package reports: $e');
    }
    await widget.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DWR Site Report',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.blue),
      home: ListenableBuilder(
        listenable: widget.auth,
        builder: (context, _) {
          final user = widget.auth.user;
          if (user == null) {
            return LoginPage(
              auth: widget.auth,
              configError: ApiConfig.current.error,
            );
          }
          final auth = widget.auth;
          return HomePage(
            // A different user gets a fresh page with their own activities.
            key: ValueKey(user.id),
            user: user,
            store: widget.activityStore,
            photos: widget.photos,
            locationService: widget.locationService,
            uploader: widget.uploader,
            onLogout: () => _logout(user.id),
            api: widget.activityApi,
            token: () => auth.sessionExpired ? null : auth.token,
            onUnauthorized: auth.markSessionExpired,
            photoCache: widget.photoCache,
            packageCache: widget.packageCache,
            sessionExpired: auth.sessionExpired,
            onRefreshAccount: auth.refreshUser,
            onChangePassword: auth.changePassword,
          );
        },
      ),
    );
  }
}
