import 'package:flutter/material.dart';

import 'config/api_config.dart';
import 'screens/home_shell.dart';
import 'screens/login_page.dart';
import 'services/activity_store.dart';
import 'services/api_client.dart';
import 'services/auth_api.dart';
import 'services/auth_service.dart';
import 'services/location_service.dart';
import 'services/report_api.dart';
import 'services/report_store.dart';
import 'services/report_uploader.dart';
import 'services/session_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ReportStore();
  await store.init();

  final sessions = SessionStore();
  await sessions.clearIfFreshInstall();
  final auth = AuthService(
    api: AuthApi(config: ApiConfig.current),
    store: sessions,
    onSignedIn: (user) => store.claimUnownedReports(user.id),
  );
  // Only reads the device, so a signed-in user gets in even offline.
  await auth.load();

  final uploader = ReportUploader(
    api: ReportApi(ApiClient(config: ApiConfig.current)),
    store: store,
  );

  runApp(SiteReportApp(
    auth: auth,
    store: store,
    activityStore: ActivityStore(),
    uploader: uploader,
    locationService: LocationService(),
  ));
}

class SiteReportApp extends StatefulWidget {
  const SiteReportApp({
    super.key,
    required this.auth,
    required this.store,
    required this.activityStore,
    required this.uploader,
    required this.locationService,
  });

  final AuthService auth;
  final ReportStore store;
  final ActivityStore activityStore;
  final ReportUploader uploader;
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
          return HomeShell(
            // A different user gets fresh pages with their own reports.
            key: ValueKey(user.id),
            user: user,
            auth: widget.auth,
            store: widget.store,
            activityStore: widget.activityStore,
            uploader: widget.uploader,
            locationService: widget.locationService,
          );
        },
      ),
    );
  }
}
