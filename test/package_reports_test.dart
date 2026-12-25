import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dwr_terengganu/config/api_config.dart';
import 'package:dwr_terengganu/models/app_user.dart';
import 'package:dwr_terengganu/screens/home_page.dart';
import 'package:dwr_terengganu/screens/package_reports_page.dart';
import 'package:dwr_terengganu/services/activity_api.dart';
import 'package:dwr_terengganu/services/activity_store.dart';
import 'package:dwr_terengganu/services/activity_uploader.dart';
import 'package:dwr_terengganu/services/location_service.dart';
import 'package:dwr_terengganu/services/package_cache.dart';
import 'package:dwr_terengganu/services/photo_store.dart';
import 'package:dwr_terengganu/services/report_photo_cache.dart';
import 'package:dwr_terengganu/utils/format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final testServer = ApiConfig.parse('http://test.local', allowHttp: true);

const fikri =
    AppUser(id: 7, email: 'fikri@srams.my', name: 'fikri', package: 3);

String day(int daysAgo) {
  final today = malaysiaToday();
  return isoDay(DateTime(today.year, today.month, today.day - daysAgo));
}

/// A report as GET /api/daily-work-reports lists it.
Map<String, dynamic> listed({
  required int sn,
  required String date,
  String rmuCode = '304',
  String rmuName = 'Mukah',
  String crew = 'ALI CREW',
  int byId = 9,
  String byName = 'ali',
  String status = '0/3 pending',
}) =>
    {
      'id': sn,
      'sn': sn,
      'clientId': 'c$sn',
      'status': status,
      'date': date,
      'package': 3,
      'rmuCode': rmuCode,
      'rmuName': rmuName,
      'division': rmuName,
      'crewName': crew,
      'submittedBy': {'id': byId, 'username': byName},
      'activities': [
        {'code': '3018', 'description': 'Shallow Patching'},
      ],
      'counts': {
        'accomplishments': 1,
        'labour': 4,
        'equipment': 0,
        'material': 0,
        'photos': 6,
      },
      'submittedAt': '${date}T09:14:00+08:00',
      'receivedAt': '${date}T09:15:00+08:00',
    };

/// A report in full, as GET /api/daily-work-reports/:id returns it.
Map<String, dynamic> full(int sn) => {
      ...listed(sn: sn, date: day(0)),
      'referenceNumber': 'P3/304/Mukah/2026/Dec/ALI CREW/$sn',
      'generalRemarks': 'Siap.',
      'accomplishments': [
        {
          'id': 4, 'activityCode': '3018',
          'activityDescription': 'Shallow Patching', 'routeNo': '22',
          'chainageFrom': '1', 'chainageTo': '12', 'siteRef': 'R',
          'arrive': '08:00', 'depart': '11:30', 'length': 2, 'width': 1,
          'depth': null, 'productionValue': 2, 'unit': 'm2', 'remarks': '',
        },
      ],
      'labour': [
        {'id': 5, 'code': 'L02', 'description': 'General Worker',
         'quantity': 3, 'unit': 'person', 'remarks': ''},
      ],
      'equipment': <Object>[],
      'material': <Object>[],
      'location': {
        'lat': 2.9, 'lng': 112.1, 'accuracy': null, 'source': 'pin',
        'capturedAt': '2026-12-19T19:40:00+08:00',
      },
      'photos': <Object>[],
      'createdAt': '2026-12-19T19:00:00+08:00',
      'updatedAt': '2026-12-19T19:50:00+08:00',
    };

http.Response jsonReply(Object body, [int status = 200]) => http.Response(
    jsonEncode(body), status,
    headers: {'content-type': 'application/json'});

/// The backend's list, filter-options and report endpoints over [reports].
/// [log] sees every request.
MockClientHandler fakeServer(
  List<Map<String, dynamic>> reports, {
  List<Map<String, dynamic>> options = const [],
  void Function(http.Request request)? log,
}) =>
    (request) async {
      log?.call(request);
      final path = request.url.path;
      final q = request.url.queryParameters;
      if (path == '/api/daily-work-reports/filter-options') {
        return jsonReply({'options': options});
      }
      if (path == '/api/daily-work-reports') {
        final matching = [
          for (final r in reports)
            if (q['rmuCode'] == null || r['rmuCode'] == q['rmuCode']) r,
        ];
        final limit = int.parse(q['limit'] ?? '50');
        final offset = int.parse(q['offset'] ?? '0');
        return jsonReply({
          'total': matching.length,
          'limit': limit,
          'offset': offset,
          'reports': matching.skip(offset).take(limit).toList(),
        });
      }
      final match = RegExp(r'^/api/daily-work-reports/(\d+)$').firstMatch(path);
      if (match != null) return jsonReply({'report': full(int.parse(match[1]!))});
      return jsonReply({'error': 'not_found'}, 404);
    };

late Directory folder;
late PhotoStore photos;

Widget app(AppUser user, MockClientHandler server, {PackageCache? cache}) =>
    MaterialApp(
      home: PackageReportsPage(
        user: user,
        api: ActivityApi(config: testServer, client: MockClient(server)),
        token: () => 'good-token',
        onUnauthorized: (_) async {},
        photos: photos,
        photoCache: ReportPhotoCache(folder: folder),
        cache: cache ?? PackageCache(storage: MemoryCacheStorage()),
        visible: true,
      ),
    );

/// [fakeServer], unreachable while [online] says no.
MockClientHandler switchable(
        List<Map<String, dynamic>> reports, bool Function() online) =>
    (request) async {
      if (!online()) throw http.ClientException('no signal');
      return fakeServer(reports)(request);
    };

void phoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() async {
    folder = await Directory.systemTemp.createTemp('dwr_package');
    photos = PhotoStore(storage: MemoryTextStorage());
    await photos.init(folder: folder);
  });
  tearDownAll(() async {
    try {
      await folder.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a photo that was shown; the temp folder is
      // cleared later.
    }
  });

  group('AppUser', () {
    test('keeps the package and user level the server sends', () {
      final user = AppUser.fromJson({
        'id': 5, 'email': 'userlevel1@srams.my', 'username': 'userlevel1',
        'name': 'userlevel1', 'userLevel': 'Site Worker', 'pkg': 3,
        'rmu': 'Mukah', 'rmuCode': '304',
      });
      expect(user.package, 3);
      expect(user.rmuCode, '304');
      expect(user.rmuName, 'Mukah');
      expect(user.seesAllReports, isFalse);
      final again = AppUser.fromJson(user.toJson());
      expect(again.package, 3);
      expect(again.rmuCode, '304');
      expect(again.rmuName, 'Mukah');
      expect(again.userLevel, 'Site Worker');
    });

    test('a session saved before has no package', () {
      final user = AppUser.fromJson(
          {'id': 7, 'email': 'fikri@srams.my', 'name': 'fikri'});
      expect(user.package, isNull);
      expect(user.seesAllReports, isFalse);
    });

    test('Admin and JKR see every report, the other levels do not', () {
      bool seesAll(String level) =>
          AppUser(id: 1, email: '', name: '', userLevel: level).seesAllReports;
      expect(seesAll('Admin'), isTrue);
      expect(seesAll('JKR'), isTrue);
      expect(seesAll('Engineering Consultant'), isFalse);
      expect(seesAll('Site Supervisor'), isFalse);
      expect(seesAll('Site Worker'), isFalse);
    });
  });

  group('ActivityApi.listReports', () {
    test('sends the filters and reads the summaries', () async {
      late Uri asked;
      final api = ActivityApi(
        config: testServer,
        client: MockClient((request) async {
          asked = request.url;
          return jsonReply({
            'total': 31,
            'limit': 30,
            'offset': 30,
            'reports': [
              listed(sn: 118, date: '2026-12-24', status: '2/3 pending'),
            ],
          });
        }),
      );
      final page = await api.listReports('good-token',
          rmuCode: '304',
          from: DateTime(2026, 11, 25),
          search: ' ali ',
          offset: 30);
      expect(asked.queryParameters, {
        'sort': 'date:desc',
        'limit': '30',
        'offset': '30',
        'rmuCode': '304',
        'from': '2026-11-25',
        'q': 'ali',
      });
      expect(page.total, 31);
      final r = page.reports.single;
      expect(r.id, 118);
      expect(r.date, DateTime(2026, 12, 24));
      expect(r.submittedByName, 'ali');
      expect(r.activities, ['3018 - Shallow Patching']);
      expect(r.photoCount, 6);
      expect(r.labourCount, 4);
      expect(r.approvalsDone, 2);
      expect(r.statusLabel, '2/3 pending');
    });
  });

  group('ReportPhotoCache', () {
    test('a kept photo is found again only when complete', () async {
      final cache = ReportPhotoCache(folder: folder);
      expect(await cache.find(1, 2, 'image/jpeg', 3), isNull);
      await cache.save(1, 2, 'image/jpeg', [1, 2, 3]);
      expect(await cache.find(1, 2, 'image/jpeg', 3), isNotNull);
      expect(await cache.find(1, 2, 'image/jpeg', 4), isNull);
    });
  });

  group('Package tab', () {
    testWidgets('lists the package reports by day, the user\'s own marked',
        (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(app(
        fikri,
        fakeServer([
          listed(sn: 120, date: day(0), crew: 'BAKAR CREW'),
          listed(sn: 118, date: day(0), byId: 7, byName: 'fikri'),
          listed(sn: 101, date: day(1), status: '3/3 completed'),
        ]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Package 3 reports'), findsOneWidget);
      expect(find.textContaining('Updated today'), findsOneWidget);
      expect(find.text('3 reports'), findsOneWidget);
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('YESTERDAY'), findsOneWidget);
      expect(find.text('Mukah · BAKAR CREW'), findsOneWidget);
      expect(find.text('You'), findsOneWidget); // Only on SN 118.
      expect(find.text('3/3 completed'), findsOneWidget);
      expect(find.text('That is all 3 reports.'), findsOneWidget);
    });

    testWidgets('an RMU chip asks the server for that RMU only',
        (tester) async {
      phoneScreen(tester);
      final asked = <Uri>[];
      await tester.pumpWidget(app(
        fikri,
        fakeServer(
          [
            listed(sn: 2, date: day(0)),
            listed(sn: 1, date: day(0), rmuCode: '305', rmuName: 'Dalat'),
          ],
          options: [
            {'package': 3, 'rmuCode': '305', 'rmuName': 'Dalat', 'division': 'Mukah'},
            {'package': 3, 'rmuCode': '304', 'rmuName': 'Mukah', 'division': 'Mukah'},
            // Another package: not offered to a package 3 user.
            {'package': 1, 'rmuCode': '101', 'rmuName': 'Kuching', 'division': 'Kuching'},
          ],
          log: (r) => asked.add(r.url),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('All RMUs'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Kuching'), findsNothing);
      expect(find.text('2 reports'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Dalat'));
      await tester.pumpAndSettle();
      expect(asked.last.queryParameters['rmuCode'], '305');
      expect(find.text('1 report'), findsOneWidget);
      expect(find.text('Dalat · ALI CREW'), findsOneWidget);
    });

    testWidgets('opening a report shows it read only', (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(app(
        fikri,
        fakeServer([listed(sn: 120, date: day(0))]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mukah · ALI CREW'));
      await tester.pumpAndSettle();
      expect(find.text('SN 120 · View only'), findsOneWidget);
      expect(find.textContaining('SUBMITTED BY'), findsOneWidget);
      expect(find.textContaining('3018 - Shallow Patching'), findsWidgets);
      expect(find.text('Edit Details'), findsNothing);
      expect(find.text('Add accomplishment'), findsNothing);
    });

    testWidgets('a report\'s photos download and show in the Images tab',
        (tester) async {
      phoneScreen(tester);
      final server = fakeServer([listed(sn: 120, date: day(0))]);
      var downloads = 0;
      await tester.pumpWidget(app(fikri, (request) async {
        final path = request.url.path;
        if (path == '/api/daily-work-reports/120') {
          return jsonReply({
            'report': {
              ...full(120),
              'photos': [
                {
                  'id': 31, 'kind': 'before', 'fileName': 'photo_x.jpg',
                  'contentType': 'image/jpeg', 'sizeBytes': 3,
                  'url': '/api/daily-work-reports/120/photos/31',
                },
              ],
            },
          });
        }
        if (path == '/api/daily-work-reports/120/photos/31') {
          downloads++;
          return http.Response.bytes([1, 2, 3], 200,
              headers: {'content-type': 'image/jpeg'});
        }
        return server(request);
      }));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mukah · ALI CREW'));
      await tester.pumpAndSettle();
      // The Image tab's badge counts the photo once it is shown. (The tab
      // itself has the map, which needs plugins the tests don't have.)
      final imageTab = find.ancestor(
          of: find.text('Image'), matching: find.byType(Tab));
      final badge = find.descendant(of: imageTab, matching: find.text('1'));
      // Saving the photo is real file work, outside the test's fake time:
      // it gets real time until the photo shows (a few seconds at most when
      // the other test files run alongside).
      final cache = ReportPhotoCache(folder: folder);
      File? kept;
      for (var i = 0;
          i < 200 && (kept == null || badge.evaluate().isEmpty);
          i++) {
        kept = await tester.runAsync<File?>(() async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          return cache.find(120, 31, 'image/jpeg', 3);
        });
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(downloads, 1);
      expect(kept, isNotNull);
      expect(badge, findsOneWidget);
    });

    testWidgets('the bottom bar switches between My reports and Package',
        (tester) async {
      phoneScreen(tester);
      final asked = <String>[];
      final server = fakeServer([listed(sn: 120, date: day(0))],
          log: (r) => asked.add(r.url.path));
      final store = ActivityStore(storage: MemoryTextStorage());
      final api = ActivityApi(config: testServer, client: MockClient(server));
      await tester.pumpWidget(MaterialApp(
        home: HomePage(
          user: fikri,
          store: store,
          photos: photos,
          locationService: LocationService(),
          uploader: ActivityUploader(
            store: store,
            // The user's own reports: none on the server.
            api: ActivityApi(
                config: testServer,
                client: MockClient(fakeServer(const []))),
            photos: photos,
            token: () => 'good-token',
            onUnauthorized: (_) async {},
          ),
          onLogout: () async {},
          api: api,
          token: () => 'good-token',
          onUnauthorized: (_) async {},
          photoCache: ReportPhotoCache(folder: folder),
          packageCache: PackageCache(storage: MemoryCacheStorage()),
          sessionExpired: false,
          onRefreshAccount: () async {},
          onChangePassword: (_, _) async {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Drafts (0)'), findsOneWidget);
      expect(find.text('New activity'), findsOneWidget);
      expect(asked, isEmpty); // The Package tab loads once opened.

      await tester.tap(find.text('Package'));
      await tester.pumpAndSettle();
      expect(find.text('Package 3 reports'), findsOneWidget);
      expect(find.text('Mukah · ALI CREW'), findsOneWidget);
      expect(find.text('New activity'), findsNothing);

      await tester.tap(find.text('My reports'));
      await tester.pumpAndSettle();
      expect(find.text('Drafts (0)'), findsOneWidget);
      // Logging out moved to the Profile tab.
      expect(find.text('Logout'), findsNothing);
      expect(find.text('Log out'), findsNothing);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('fikri@srams.my'), findsOneWidget);
      final logout = find.widgetWithText(OutlinedButton, 'Log out');
      await tester.scrollUntilVisible(logout, 200,
          scrollable: find.byType(Scrollable).last);
      expect(logout, findsOneWidget);
      expect(find.text('New activity'), findsNothing);
    });

    for (final level in ['Engineering Consultant', 'Site Supervisor', 'Site Worker']) {
      testWidgets('$level with an RMU sees only that package and RMU',
          (tester) async {
        phoneScreen(tester);
        final asked = <Uri>[];
        await tester.pumpWidget(app(
          AppUser(
            id: 5, email: 'u@srams.my', name: 'u', userLevel: level,
            package: 3, rmuCode: '304', rmuName: 'Mukah',
          ),
          fakeServer(
            [
              listed(sn: 2, date: day(0)),
              listed(sn: 1, date: day(0), rmuCode: '305', rmuName: 'Dalat'),
            ],
            options: [
              {'package': 3, 'rmuCode': '305', 'rmuName': 'Dalat', 'division': 'Mukah'},
              {'package': 3, 'rmuCode': '304', 'rmuName': 'Mukah', 'division': 'Mukah'},
            ],
            log: (r) => asked.add(r.url),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Package 3 · Mukah'), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNothing); // Nothing to pick.
        expect(asked.map((u) => u.path),
            isNot(contains('/api/daily-work-reports/filter-options')));
        expect(asked.last.queryParameters['package'], '3');
        expect(asked.last.queryParameters['rmuCode'], '304');
        expect(find.text('1 report'), findsOneWidget);
        expect(find.text('Mukah · ALI CREW'), findsOneWidget);
        expect(find.text('Dalat · ALI CREW'), findsNothing);
      });
    }

    for (final level in ['Admin', 'JKR']) {
      testWidgets('$level sees every package, with no package of its own',
          (tester) async {
        phoneScreen(tester);
        final asked = <Uri>[];
        await tester.pumpWidget(app(
          AppUser(id: 9, email: 'x@srams.my', name: 'x', userLevel: level),
          fakeServer(
            [
              listed(sn: 2, date: day(0)),
              listed(sn: 1, date: day(0), rmuCode: '101', rmuName: 'Kuching'),
            ],
            options: [
              {'package': 1, 'rmuCode': '101', 'rmuName': 'Kuching', 'division': 'Kuching'},
              {'package': 3, 'rmuCode': '304', 'rmuName': 'Mukah', 'division': 'Mukah'},
            ],
            log: (r) => asked.add(r.url),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('All packages'), findsOneWidget);
        expect(find.text('2 reports'), findsOneWidget);
        // Every package's RMUs, named with their package.
        expect(find.widgetWithText(ChoiceChip, 'P1 Kuching'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'P3 Mukah'), findsOneWidget);

        await tester.tap(find.widgetWithText(ChoiceChip, 'P1 Kuching'));
        await tester.pumpAndSettle();
        expect(asked.last.queryParameters['package'], '1');
        expect(asked.last.queryParameters['rmuCode'], '101');
        expect(find.text('1 report'), findsOneWidget);
      });
    }

    testWidgets('without a package it says so and asks nothing',
        (tester) async {
      phoneScreen(tester);
      var requests = 0;
      await tester.pumpWidget(app(
        const AppUser(id: 7, email: 'fikri@srams.my', name: 'fikri'),
        fakeServer(const [], log: (_) => requests++),
      ));
      await tester.pumpAndSettle();
      expect(find.text("Your account isn't linked to a package"),
          findsOneWidget);
      expect(requests, 0);
    });

    testWidgets('offline before the first load, it explains what to do',
        (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(app(
        fikri,
        (_) async => throw http.ClientException('no signal'),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Could not load the reports'), findsOneWidget);
      expect(find.textContaining('Connect to the internet'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  group('Offline', () {
    /// Loads the list once online, then "closes the app": the next
    /// [app] starts with only what was saved.
    Future<void> loadOnceThenClose(WidgetTester tester,
        MockClientHandler server, PackageCache cache) async {
      await tester.pumpWidget(app(fikri, server, cache: cache));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }

    testWidgets('the list saved last time shows without internet',
        (tester) async {
      phoneScreen(tester);
      final cache = PackageCache(storage: MemoryCacheStorage());
      var online = true;
      final server = switchable([
        listed(sn: 120, date: day(0), crew: 'BAKAR CREW'),
        listed(sn: 101, date: day(1)),
      ], () => online);
      await loadOnceThenClose(tester, server, cache);

      online = false;
      await tester.pumpWidget(app(fikri, server, cache: cache));
      await tester.pumpAndSettle();

      expect(find.text('Mukah · BAKAR CREW'), findsOneWidget);
      expect(find.text('Mukah · ALI CREW'), findsOneWidget);
      expect(find.text('2 reports'), findsOneWidget);
      expect(find.textContaining('Saved today'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.textContaining('Showing the list saved today'),
          findsOneWidget);
      expect(find.text('Could not load the reports'), findsNothing);
    });

    testWidgets('online, the saved list shows until the new one comes',
        (tester) async {
      phoneScreen(tester);
      final cache = PackageCache(storage: MemoryCacheStorage());
      await loadOnceThenClose(
          tester, fakeServer([listed(sn: 101, date: day(1), crew: 'OLD CREW')]),
          cache);

      final answer = Completer<void>();
      final server = fakeServer([
        listed(sn: 120, date: day(0), crew: 'NEW CREW'),
        listed(sn: 101, date: day(1), crew: 'OLD CREW'),
      ]);
      await tester.pumpWidget(app(fikri, (request) async {
        await answer.future;
        return server(request);
      }, cache: cache));
      await tester.pump();
      await tester.pump();
      expect(find.text('Mukah · OLD CREW'), findsOneWidget);
      expect(find.text('Mukah · NEW CREW'), findsNothing);
      expect(find.textContaining('updating'), findsOneWidget);

      answer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Mukah · NEW CREW'), findsOneWidget);
      expect(find.textContaining('Updated today'), findsOneWidget);
    });

    testWidgets('offline, it asks the server again every 30 seconds',
        (tester) async {
      phoneScreen(tester);
      final cache = PackageCache(storage: MemoryCacheStorage());
      var online = true;
      final reports = [listed(sn: 101, date: day(1))];
      final server = switchable(reports, () => online);
      await loadOnceThenClose(tester, server, cache);

      online = false;
      await tester.pumpWidget(app(fikri, server, cache: cache));
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);

      // Signal is back, and someone submitted a report meanwhile.
      online = true;
      reports.insert(0, listed(sn: 120, date: day(0), crew: 'NEW CREW'));
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsNothing);
      expect(find.text('Mukah · NEW CREW'), findsOneWidget);
      expect(find.textContaining('Updated today'), findsOneWidget);
    });

    testWidgets('offline, search looks through the saved list',
        (tester) async {
      phoneScreen(tester);
      final cache = PackageCache(storage: MemoryCacheStorage());
      var online = true;
      final server = switchable([
        listed(sn: 120, date: day(0), crew: 'BAKAR CREW'),
        listed(sn: 118, date: day(0)),
      ], () => online);
      await loadOnceThenClose(tester, server, cache);
      online = false;
      await tester.pumpWidget(app(fikri, server, cache: cache));
      await tester.pumpAndSettle();

      Future<void> search(String text) async {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await search('bakar');
      expect(find.text('Mukah · BAKAR CREW'), findsOneWidget);
      expect(find.text('Mukah · ALI CREW'), findsNothing);
      expect(find.textContaining('Searching only the list saved today'),
          findsOneWidget);

      await search('118'); // An SN.
      expect(find.text('Mukah · ALI CREW'), findsOneWidget);
      expect(find.text('Mukah · BAKAR CREW'), findsNothing);

      await search('nobody');
      expect(find.text('No reports found'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
    });

    testWidgets('offline, a period never loaded says it is not saved',
        (tester) async {
      phoneScreen(tester);
      final cache = PackageCache(storage: MemoryCacheStorage());
      var online = true;
      final server = switchable([listed(sn: 120, date: day(0))], () => online);
      await loadOnceThenClose(tester, server, cache);
      online = false;
      await tester.pumpWidget(app(fikri, server, cache: cache));
      await tester.pumpAndSettle();

      Future<void> pick(String period) async {
        await tester.tap(find.byTooltip('Period'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(period).last);
        await tester.pumpAndSettle();
      }

      await pick('Last 90 days');
      expect(find.textContaining("This list isn't saved on this phone yet"),
          findsOneWidget);
      expect(find.text('Mukah · ALI CREW'), findsNothing);

      await pick('Last 30 days');
      expect(find.text('Mukah · ALI CREW'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
    });

    testWidgets('a list saved for other account details is not shown',
        (tester) async {
      phoneScreen(tester);
      final cache = PackageCache(storage: MemoryCacheStorage());
      await loadOnceThenClose(
          tester, fakeServer([listed(sn: 120, date: day(0))]), cache);

      // The same account and list, but now an admin: the server would
      // send every package's reports.
      await tester.pumpWidget(app(
        const AppUser(
          id: 7, email: 'fikri@srams.my', name: 'fikri', package: 3,
          userLevel: 'Admin',
        ),
        (_) async => throw http.ClientException('no signal'),
        cache: cache,
      ));
      await tester.pumpAndSettle();
      expect(find.text('Mukah · ALI CREW'), findsNothing);
      expect(find.text('Could not load the reports'), findsOneWidget);
    });

    testWidgets('a report opened online opens again offline', (tester) async {
      phoneScreen(tester);
      var online = true;
      await tester.pumpWidget(app(
        fikri,
        switchable([listed(sn: 120, date: day(0))], () => online),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mukah · ALI CREW'));
      await tester.pumpAndSettle();
      expect(find.text('SN 120 · View only'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      online = false;
      await tester.tap(find.text('Mukah · ALI CREW'));
      await tester.pumpAndSettle();
      expect(find.text('SN 120 · View only · Saved copy'), findsOneWidget);
      expect(find.textContaining('Offline: showing the report as it was'),
          findsOneWidget);
      expect(find.textContaining('3018 - Shallow Patching'), findsWidgets);
    });

    testWidgets('a report never opened says to connect first',
        (tester) async {
      phoneScreen(tester);
      var online = true;
      await tester.pumpWidget(app(
        fikri,
        switchable([listed(sn: 120, date: day(0))], () => online),
      ));
      await tester.pumpAndSettle();

      online = false;
      await tester.tap(find.text('Mukah · ALI CREW'));
      await tester.pumpAndSettle();
      expect(find.text('Could not open this report'), findsOneWidget);
      expect(find.textContaining("This report isn't saved on this phone yet"),
          findsOneWidget);
    });
  });
}
