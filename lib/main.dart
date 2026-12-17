import 'package:flutter/material.dart';

import 'screens/report_page.dart';
import 'services/location_service.dart';
import 'services/report_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ReportStore();
  await store.init();
  runApp(SiteReportApp(store: store));
}

class SiteReportApp extends StatelessWidget {
  const SiteReportApp({super.key, required this.store});

  final ReportStore store;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DWR Site Report',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.blue),
      home: ReportPage(store: store, locationService: LocationService()),
    );
  }
}
