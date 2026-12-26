import 'dart:convert';
import 'dart:io';

import 'package:dwr_terengganu/config/api_config.dart';
import 'package:dwr_terengganu/data/reference_data.dart';
import 'package:dwr_terengganu/models/activity.dart';
import 'package:dwr_terengganu/models/app_user.dart';
import 'package:dwr_terengganu/screens/activities_page.dart';
import 'package:dwr_terengganu/screens/activity_page.dart';
import 'package:dwr_terengganu/screens/home_page.dart';
import 'package:dwr_terengganu/services/activity_api.dart';
import 'package:dwr_terengganu/services/activity_store.dart';
import 'package:dwr_terengganu/services/activity_uploader.dart';
import 'package:dwr_terengganu/services/location_service.dart';
import 'package:dwr_terengganu/services/package_cache.dart';
import 'package:dwr_terengganu/services/photo_store.dart';
import 'package:dwr_terengganu/services/report_photo_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final testServer = ApiConfig.parse('http://test.local', allowHttp: true);

const worker = AppUser(
    id: 7, email: '', name: 'ali', userLevel: 'Site Worker',
    package: 3, rmuCode: '304', rmuName: 'Mukah');
const supervisor = AppUser(
    id: 8, email: '', name: 'siti', userLevel: 'Site Supervisor',
    package: 3, rmuCode: '304', rmuName: 'Mukah');

/// An approval log entry as the server sends it.
Map<String, dynamic> logged(
  String action, {
  int? step,
  String by = 'siti',
  String level = 'Site Supervisor',
  String comment = '',
  List<Map<String, dynamic>>? changes,
}) =>
    {
      'id': 1,
      'action': action,
      'step': step,
      'stepLevel': step == null ? null : approvalLine[step - 1].party,
      'by': {'id': 8, 'username': by, 'userLevel': level},
      'comment': comment,
      'changes': changes,
      'at': '2026-12-20T10:00:00+08:00',
    };

final submitted = logged('submitted', by: 'ali', level: 'Site Worker');
final rejected = logged('rejected', step: 1, comment: 'Wrong chainage');

/// A report as the server sends it, in the list and in full.
Map<String, dynamic> serverReport({
  int sn = 41,
  String status = '0/3 pending',
  bool returned = false,
  int revision = 1,
  bool canApprove = false,
  String remarks = 'Siap.',
  List<Map<String, dynamic>> log = const [],
  List<Map<String, dynamic>> photos = const [],
}) =>
    {
      'id': sn,
      'sn': sn,
      'clientId': 'c$sn',
      'referenceNumber': 'P3/304/Mukah/2026/Dec/ALI CREW/$sn',
      'status': status,
      'returned': returned,
      'revision': revision,
      'canApprove': canApprove,
      'canEdit': returned,
      'date': '2026-12-19',
      'package': 3,
      'rmuCode': '304',
      'rmuName': 'Mukah',
      'division': 'Mukah',
      'crewName': 'ALI CREW',
      'submittedBy': {'id': 7, 'username': 'ali'},
      'activities': [
        {'code': '3018', 'description': 'Shallow Patching'},
      ],
      'counts': {'photos': photos.length, 'labour': 1},
      'generalRemarks': remarks,
      'accomplishments': [
        {
          'id': 4, 'rowId': 'r1', 'activityCode': '3018',
          'activityDescription': 'Shallow Patching', 'routeNo': '22',
          'chainageFrom': '1', 'chainageTo': '12', 'siteRef': 'R',
          'arrive': '08:00', 'depart': '11:30', 'length': 2, 'width': 1,
          'depth': null, 'productionValue': 2, 'unit': 'm2', 'remarks': '',
        },
      ],
      'labour': [
        {
          'id': 5, 'rowId': 'l1', 'code': 'L02',
          'description': 'General Worker', 'quantity': 3, 'unit': 'person',
          'remarks': '',
        },
      ],
      'equipment': <Object>[],
      'material': <Object>[],
      'location': {
        'lat': 2.9, 'lng': 112.1, 'accuracy': null, 'source': 'pin',
        'capturedAt': '2026-12-19T19:40:00+08:00',
      },
      'photos': photos,
      'approvalLog': log.isEmpty ? [submitted] : log,
      'createdAt': '2026-12-19T19:00:00+08:00',
      'updatedAt': '2026-12-19T19:50:00+08:00',
      'submittedAt': '2026-12-19T19:50:35.756+08:00',
      'receivedAt': '2026-12-19T19:50:36.104+08:00',
    };

Map<String, dynamic> serverPhoto(int id, String fileName, int size,
        {String kind = 'before'}) =>
    {
      'id': id,
      'kind': kind,
      'fileName': fileName,
      'contentType': 'image/jpeg',
      'sizeBytes': size,
      'url': '/api/daily-work-reports/41/photos/$id',
    };

http.Response jsonReply(Object body, [int status = 200]) => http.Response(
    jsonEncode(body), status,
    headers: {'content-type': 'application/json'});

const _changed = 'This report changed since you opened it.';

/// The backend with [reports], by SN. Approve, reject and an update do what
/// the real one does to the status, revision and log, for step 1.
class FakeBackend {
  FakeBackend(List<Map<String, dynamic>> reports)
      : reports = {for (final r in reports) r['id'] as int: r};

  final Map<int, Map<String, dynamic>> reports;
  bool online = true;

  /// Every request, and the JSON of the decisions and updates.
  final requests = <http.Request>[];
  final sent = <Map<String, dynamic>>[];
  int get awaitingAsked =>
      requests.where((r) => r.url.queryParameters['awaiting'] == 'me').length;

  Future<http.Response> call(http.Request request) async {
    requests.add(request);
    if (!online) throw http.ClientException('no signal');
    final path = request.url.path;
    if (path.endsWith('/filter-options')) return jsonReply({'options': []});
    if (path == '/api/daily-work-reports') {
      final list = [
        for (final r in reports.values)
          if (request.url.queryParameters['awaiting'] != 'me' ||
              r['canApprove'] == true)
            r,
      ];
      return jsonReply({'total': list.length, 'reports': list});
    }
    final match = RegExp(r'^/api/daily-work-reports/(\d+)(/approve|/reject)?$')
        .firstMatch(path);
    final report = reports[int.parse(match?[1] ?? '0')];
    if (match == null || report == null) {
      return jsonReply({'error': 'not_found', 'detail': 'No report.'}, 404);
    }
    if (request.method == 'GET') return jsonReply({'report': report});

    final update = request.method == 'PUT';
    final body = update ? reportField(request) : jsonDecode(request.body);
    sent.add(body as Map<String, dynamic>);
    if (body['revision'] != report['revision']) {
      return jsonReply({'error': 'report_changed', 'detail': _changed}, 409);
    }
    final approve = match[2] == '/approve';
    reports[report['id'] as int] = {
      ...report,
      'revision': (report['revision'] as int) + 1,
      'returned': !update && !approve,
      'canApprove': false,
      if (approve) 'status': '1/3 pending',
      if (update) 'generalRemarks': body['generalRemarks'],
      if (update)
        'photos': [
          for (final p in report['photos'] as List)
            if ((body['beforePhotos'] as List).any((b) => b['id'] == p['id']))
              p,
        ],
      'approvalLog': [
        ...report['approvalLog'] as List,
        if (update)
          logged('updated', by: 'ali', level: 'Site Worker', changes: [
            {'section': 'remarks', 'added': 0, 'changed': 1, 'removed': 0},
          ])
        else
          logged(approve ? 'approved' : 'rejected',
              step: 1, comment: body['comment'] as String),
      ],
    };
    return jsonReply({'report': reports[report['id']]});
  }
}

/// The "report" field of a multipart request.
Map<String, dynamic> reportField(http.Request request) {
  final text = utf8.decode(request.bodyBytes, allowMalformed: true);
  final start = text.indexOf('{', text.indexOf('name="report"'));
  return jsonDecode(text.substring(start, text.indexOf('\r\n--', start)))
      as Map<String, dynamic>;
}

late Directory folder;
late PhotoStore photos;

ActivityStore newStore() => ActivityStore(storage: MemoryTextStorage());

ActivityUploader uploaderFor(ActivityStore store, FakeBackend server) =>
    ActivityUploader(
      store: store,
      api: ActivityApi(config: testServer, client: MockClient(server.call)),
      photos: photos,
      token: () => 'good-token',
      onUnauthorized: (_) async {},
    );

Widget home(AppUser user, FakeBackend server) {
  final store = newStore();
  return MaterialApp(
    home: HomePage(
      user: user,
      store: store,
      photos: photos,
      locationService: LocationService(),
      // The user's own reports: none.
      uploader: uploaderFor(store, FakeBackend([])),
      onLogout: () async {},
      api: ActivityApi(config: testServer, client: MockClient(server.call)),
      token: () => 'good-token',
      onUnauthorized: (_) async {},
      photoCache: ReportPhotoCache(folder: folder),
      packageCache: PackageCache(storage: MemoryCacheStorage()),
      sessionExpired: false,
      onRefreshAccount: () async {},
      onChangePassword: (_, _) async {},
    ),
  );
}

/// The phone's copy of [report], for the worker who submitted it.
Activity onPhone(Map<String, dynamic> report,
        {List<String> before = const [], Map<String, int> ids = const {}}) =>
    activityFromServer(report,
        userId: worker.id,
        beforePhotos: before,
        afterPhotos: const [],
        photoIds: ids);

Future<String> photo(String name, int size) =>
    photos.saveBytes(List.filled(size, 1), preferredName: name);

void phoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

final approveButton = find.widgetWithText(FilledButton, 'Approve');
final rejectButton = find.widgetWithText(OutlinedButton, 'Reject');
Finder inDialog(String text) => find.descendant(
    of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, text));

Finder badge(String count) =>
    find.descendant(of: find.byType(Badge), matching: find.text(count));

void main() {
  setUpAll(() async {
    folder = await Directory.systemTemp.createTemp('dwr_approval');
    photos = PhotoStore(storage: MemoryTextStorage());
    await photos.init(folder: folder);
  });
  tearDownAll(() async {
    try {
      await folder.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a file; the temp folder is cleared later.
    }
  });

  group('Who does what', () {
    test('approvers approve, only a Site Worker creates reports', () {
      AppUser level(String? l) =>
          AppUser(id: 1, email: '', name: '', userLevel: l);
      for (final l in [
        'Site Supervisor', 'Engineering Consultant', 'JKR', 'Admin', //
      ]) {
        expect(level(l).isApprover, isTrue, reason: l);
        expect(level(l).createsReports, isFalse, reason: l);
      }
      expect(level('Site Worker').isApprover, isFalse);
      expect(level('Site Worker').createsReports, isTrue);
      // A session saved before the app knew the levels: the server decides.
      expect(level(null).isApprover, isFalse);
      expect(level(null).createsReports, isTrue);
    });

    testWidgets('a Site Worker has no Approvals tab', (tester) async {
      phoneScreen(tester);
      final server = FakeBackend([serverReport(canApprove: true)]);
      await tester.pumpWidget(home(worker, server));
      await tester.pumpAndSettle();
      expect(find.text('Approvals'), findsNothing);
      expect(find.text('New activity'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('an approver has the Approvals tab and no New activity',
        (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(home(
          supervisor,
          FakeBackend([
            serverReport(sn: 41, canApprove: true),
            serverReport(sn: 42, canApprove: true),
            serverReport(sn: 43, status: '1/3 pending'),
          ])));
      await tester.pumpAndSettle();
      expect(find.text('New activity'), findsNothing);
      expect(badge('2'), findsOneWidget);

      await tester.tap(find.text('Approvals'));
      await tester.pumpAndSettle();
      expect(find.text('To approve'), findsOneWidget);
      expect(find.text('Mukah · ALI CREW'), findsNWidgets(2));
    });

    testWidgets('an approver with no RMU is told why there is nothing',
        (tester) async {
      phoneScreen(tester);
      final server = FakeBackend([]);
      await tester.pumpWidget(home(
          const AppUser(
              id: 8, email: '', name: 'siti', package: 3,
              userLevel: 'Site Supervisor'),
          server));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approvals'));
      await tester.pumpAndSettle();
      expect(find.textContaining("isn't linked to a package and RMU"),
          findsOneWidget);
      expect(server.awaitingAsked, 0);
    });
  });

  group('Approve and reject', () {
    Future<FakeBackend> open(WidgetTester tester,
        {String tab = 'Approvals', bool canApprove = true}) async {
      phoneScreen(tester);
      final server = FakeBackend([serverReport(canApprove: canApprove)]);
      await tester.pumpWidget(home(supervisor, server));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mukah · ALI CREW'));
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets('approving sends the revision seen and updates the list',
        (tester) async {
      final server = await open(tester);
      expect(find.textContaining('Waiting for your approval'), findsOneWidget);

      await tester.tap(approveButton);
      await tester.pumpAndSettle();
      expect(find.text('Approve this report?'), findsOneWidget);
      expect(find.textContaining('Site Supervisor approval, 1 of 3'),
          findsOneWidget);
      await tester.enterText(find.byType(TextField), ' Good work ');
      await tester.tap(inDialog('Approve'));
      await tester.pumpAndSettle();

      expect(server.requests.where((r) => r.method == 'POST').single.url.path,
          '/api/daily-work-reports/41/approve');
      expect(server.sent, [
        {'revision': 1, 'comment': 'Good work'},
      ]);
      expect(find.text('SN 41 approved. Status: 1/3 pending.'), findsOneWidget);
      expect(find.text('Nothing to approve'), findsOneWidget);
      expect(badge('1'), findsNothing);
    });

    testWidgets('a rejection needs a comment', (tester) async {
      final server = await open(tester);
      await tester.tap(rejectButton);
      await tester.pumpAndSettle();
      expect(find.textContaining('It goes back to ali'), findsOneWidget);
      FilledButton button() => tester.widget(inDialog('Reject'));
      expect(button().onPressed, isNull);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(button().onPressed, isNull);

      await tester.enterText(find.byType(TextField), 'Wrong chainage');
      await tester.pump();
      await tester.tap(inDialog('Reject'));
      await tester.pumpAndSettle();
      expect(server.requests.where((r) => r.method == 'POST').single.url.path,
          '/api/daily-work-reports/41/reject');
      expect(server.sent.single['comment'], 'Wrong chainage');
      expect(find.text('SN 41 rejected. It is back with ali.'), findsOneWidget);
    });

    testWidgets('cancelling sends nothing', (tester) async {
      final server = await open(tester);
      await tester.tap(approveButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(server.sent, isEmpty);
      expect(approveButton, findsOneWidget);
    });

    testWidgets('someone else decided first: it shows the report as it is now',
        (tester) async {
      final server = await open(tester);
      server.reports[41] = serverReport(status: '1/3 pending', revision: 2);
      await tester.tap(approveButton);
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Approve'));
      await tester.pumpAndSettle();
      expect(find.text(_changed), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(approveButton, findsNothing);
      expect(find.textContaining('View only'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Nothing to approve'), findsOneWidget);
    });

    testWidgets('no internet: it says so and can be tried again',
        (tester) async {
      final server = await open(tester);
      server.online = false;
      await tester.tap(approveButton);
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Approve'));
      await tester.pumpAndSettle();
      expect(find.text('Not done'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(server.reports[41]!['status'], '0/3 pending');

      server.online = true;
      await tester.tap(approveButton);
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Approve'));
      await tester.pumpAndSettle();
      expect(server.reports[41]!['status'], '1/3 pending');
    });

    testWidgets('also from the Package tab, but not on a saved copy',
        (tester) async {
      final server = await open(tester, tab: 'Package');
      expect(approveButton, findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      server.online = false;
      await tester.tap(find.text('Mukah · ALI CREW'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Saved copy'), findsWidgets);
      expect(approveButton, findsNothing);
      expect(rejectButton, findsNothing);
    });

    testWidgets('no buttons when the server says it is not their turn',
        (tester) async {
      await open(tester, tab: 'Package', canApprove: false);
      expect(find.textContaining('View only'), findsOneWidget);
      expect(approveButton, findsNothing);
      expect(rejectButton, findsNothing);
    });
  });

  group('A returned report on the phone', () {
    test('a rejection reaches the phone, though the status is the same',
        () async {
      final name = await photo('kept.jpg', 5);
      final list = [serverPhoto(90, name, 5)];
      final store = newStore();
      // As it was uploaded from this phone: no photo ids known.
      await store.save(
          onPhone(serverReport(photos: list), before: [name]));
      final server = FakeBackend([
        serverReport(
            returned: true,
            revision: 2,
            photos: list,
            log: [submitted, rejected]),
      ]);
      await uploaderFor(store, server).uploadAll(worker.id);

      final a = (await store.get('c41'))!;
      expect(a.isReturned, isTrue);
      expect(a.canEdit, isTrue);
      expect(a.approvalStatusLabel, '0/3 pending');
      expect(a.lastRejection!.comment, 'Wrong chainage');
      expect(a.pendingWith!.party, 'Site Supervisor');
      // The photo on the phone is used, and known by its id now.
      expect(a.beforePhotos, [name]);
      expect(a.photoIds, {name: 90});
      expect(server.requests.where((r) => r.url.path.contains('/photos/')),
          isEmpty);
      // Rows keep the ids they had on the phone.
      expect(a.accomplishments.single.id, 'r1');
      expect(a.labour.single.id, 'l1');
      // Saved and read again the same.
      final again = Activity.fromJson(
          jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);
      expect(again.toJson(), a.toJson());
      expect(again.isReturned, isTrue);
    });

    test('changes not sent yet are kept when the phone checks the server',
        () async {
      final report = serverReport(
          returned: true, revision: 2, log: [submitted, rejected]);
      final store = newStore();
      await store.save(
          onPhone(report).copyWith(generalRemarks: 'Corrected on the phone'));
      await uploaderFor(store, FakeBackend([report])).uploadAll(worker.id);
      final a = (await store.get('c41'))!;
      expect(a.generalRemarks, 'Corrected on the phone');
      expect(a.isReturned, isTrue);
    });

    test('sending back sends the sections, new photos and the ids of the rest',
        () async {
      final kept = await photo('b1.jpg', 5);
      final gone = await photo('b2.jpg', 6);
      final added = await photo('b3.jpg', 7);
      final server = FakeBackend([
        serverReport(
          returned: true,
          revision: 2,
          photos: [serverPhoto(90, kept, 5), serverPhoto(91, gone, 6)],
          log: [submitted, rejected],
        ),
      ]);
      final store = newStore();
      final a = onPhone(server.reports[41]!,
              before: [kept, gone], ids: {kept: 90, gone: 91})
          .copyWith(
              beforePhotos: [kept, added],
              generalRemarks: 'Chainage corrected');
      await store.save(a);

      expect(await uploaderFor(store, server).sendBack(a), isTrue);

      final request = server.requests.first;
      expect(request.method, 'PUT');
      expect(request.url.path, '/api/daily-work-reports/41');
      final json = server.sent.single;
      expect(json['revision'], 2);
      expect(json['generalRemarks'], 'Chainage corrected');
      expect(json['beforePhotos'], [
        {'id': 90},
        {'name': added},
      ]);
      expect((json['accomplishments'] as List).single['id'], 'r1');
      // The main details are locked.
      for (final key in ['date', 'rmuCode', 'crewName', 'package']) {
        expect(json.containsKey(key), isFalse, reason: key);
      }
      // Only the new photo's file goes along.
      final body = utf8.decode(request.bodyBytes, allowMalformed: true);
      expect('filename='.allMatches(body).length, 1);
      expect(body, contains('filename="$added"'));

      final saved = (await store.get('c41'))!;
      expect(saved.isReturned, isFalse);
      expect(saved.canEdit, isFalse);
      expect(saved.revision, 3);
      expect(saved.approvalLog.last.action, ApprovalAction.updated);
      expect(photos.file(kept).existsSync(), isTrue);
    });

    test('changed on the server meanwhile: the phone takes that version',
        () async {
      final store = newStore();
      final a = onPhone(serverReport(returned: true, revision: 2))
          .copyWith(generalRemarks: 'Mine');
      await store.save(a);
      final server = FakeBackend([
        serverReport(revision: 3, remarks: 'Sent from another phone'),
      ]);
      expect(await uploaderFor(store, server).sendBack(a), isFalse);
      final saved = (await store.get('c41'))!;
      expect(saved.generalRemarks, 'Sent from another phone');
      expect(saved.canEdit, isFalse);
    });

    test('no internet: the changes stay on the phone', () async {
      final store = newStore();
      final server =
          FakeBackend([serverReport(returned: true, revision: 2)])
            ..online = false;
      final a = onPhone(server.reports[41]!).copyWith(generalRemarks: 'Mine');
      await store.save(a);
      await expectLater(uploaderFor(store, server).sendBack(a),
          throwsA(isA<ApiException>()));
      final saved = (await store.get('c41'))!;
      expect(saved.generalRemarks, 'Mine');
      expect(saved.isReturned, isTrue);
    });
  });

  group('Correcting a returned report', () {
    Future<(ActivityStore, FakeBackend)> start(
        WidgetTester tester, Widget Function(ActivityStore, ActivityUploader) of,
        {ActivitySection section = ActivitySection.accomplishment}) async {
      phoneScreen(tester);
      final report = serverReport(
          returned: true, revision: 2, log: [submitted, rejected]);
      final server = FakeBackend([report]);
      final store = newStore();
      await store.save(onPhone(report).copyWith(lastSection: section));
      await tester.pumpWidget(
          MaterialApp(home: of(store, uploaderFor(store, server))));
      await tester.pumpAndSettle();
      return (store, server);
    }

    Widget activityPage(ActivityStore store, ActivityUploader uploader,
            Activity activity) =>
        ActivityPage(
          user: worker,
          store: store,
          photos: photos,
          locationService: LocationService(),
          uploader: uploader,
          activity: activity,
        );

    testWidgets('it is in Returned with the reason, not in Submitted',
        (tester) async {
      await start(
          tester,
          (store, uploader) => ActivitiesPage(
                user: worker,
                store: store,
                photos: photos,
                locationService: LocationService(),
                uploader: uploader,
              ));
      expect(find.text('Drafts (0)'), findsOneWidget);
      expect(find.text('Returned (1)'), findsOneWidget);
      expect(find.text('Submitted (0)'), findsOneWidget);
      await tester.tap(find.text('Returned (1)'));
      await tester.pumpAndSettle();
      expect(find.text('siti (Site Supervisor): “Wrong chainage”'),
          findsOneWidget);
      expect(find.text('Rejected · 0/3'), findsOneWidget);

      await tester.tap(find.textContaining('Wrong chainage'));
      await tester.pumpAndSettle();
      expect(find.text('Rejected by siti (Site Supervisor)'), findsOneWidget);
      expect(find.text('Edit Details'), findsNothing); // Locked.
    });

    testWidgets('edit the remarks and send it back', (tester) async {
      late Activity activity;
      final (store, server) = await start(tester, (store, uploader) {
        activity = onPhone(serverReport(
                returned: true, revision: 2, log: [submitted, rejected]))
            .copyWith(lastSection: ActivitySection.remarks);
        return activityPage(store, uploader, activity);
      }, section: ActivitySection.remarks);

      await tester.enterText(find.byType(TextField), 'Chainage corrected');
      await tester.pump(const Duration(seconds: 2));
      expect((await store.get('c41'))!.generalRemarks, 'Chainage corrected');

      await tester.ensureVisible(find.widgetWithText(Tab, 'Approval'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'Approval'));
      await tester.pumpAndSettle();
      await tester.drag(
          find.text('Before you send it back'), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send back for approval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send back'));
      await tester.pumpAndSettle();

      expect(server.sent.single['generalRemarks'], 'Chainage corrected');
      expect(find.text('Sent back. It is waiting for Site Supervisor.'),
          findsOneWidget);
      expect(
          find.text('Pending approval by Site Supervisor'), findsOneWidget);
      expect(find.textContaining('Rejected by'), findsNothing);
      expect((await store.get('c41'))!.canEdit, isFalse);
    });

    testWidgets('no internet: it says the corrections are saved',
        (tester) async {
      final (store, server) = await start(
          tester,
          (store, uploader) => activityPage(
              store,
              uploader,
              onPhone(serverReport(
                      returned: true, revision: 2, log: [submitted, rejected]))
                  .copyWith(lastSection: ActivitySection.approval)),
          section: ActivitySection.approval);
      server.online = false;
      await tester.drag(
          find.text('Before you send it back'), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send back for approval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send back'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your corrections are saved on this phone'),
          findsOneWidget);
      expect(find.text('Send back for approval'), findsOneWidget);
      expect((await store.get('c41'))!.isReturned, isTrue);
    });

    testWidgets('the log lists every action, with what an update changed',
        (tester) async {
      phoneScreen(tester);
      final report = serverReport(status: '1/3 pending', revision: 4, log: [
        submitted,
        rejected,
        logged('updated', by: 'ali', level: 'Site Worker', changes: [
          {'section': 'labour', 'added': 1, 'changed': 2, 'removed': 0},
          {'section': 'location', 'added': 0, 'changed': 1, 'removed': 0},
        ]),
        logged('approved', step: 1, by: 'boss', level: 'Admin'),
      ]);
      final store = newStore();
      final a =
          onPhone(report).copyWith(lastSection: ActivitySection.approvalLog);
      await store.save(a);
      await tester.pumpWidget(MaterialApp(
          home: activityPage(
              store, uploaderFor(store, FakeBackend([report])), a)));
      await tester.pumpAndSettle();
      expect(find.text('ali (Site Worker)'), findsWidgets);
      await tester.drag(find.text('ali (Site Worker)').first,
          const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('“Wrong chainage”'), findsOneWidget);
      expect(find.text('Labour: 1 added, 2 changed\nLocation changed'),
          findsOneWidget);
      expect(find.text('boss (Admin, for Site Supervisor)'), findsOneWidget);
    });
  });
}
