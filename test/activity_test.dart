import 'dart:convert';
import 'dart:io';

import 'package:dwr_terengganu/config/api_config.dart';
import 'package:dwr_terengganu/data/reference_data.dart';
import 'package:dwr_terengganu/models/activity.dart';
import 'package:dwr_terengganu/models/app_user.dart';
import 'package:dwr_terengganu/models/site_location.dart';
import 'package:dwr_terengganu/screens/activities_page.dart';
import 'package:dwr_terengganu/screens/activity_page.dart';
import 'package:dwr_terengganu/services/activity_api.dart';
import 'package:dwr_terengganu/services/activity_store.dart';
import 'package:dwr_terengganu/services/activity_uploader.dart';
import 'package:dwr_terengganu/services/location_service.dart';
import 'package:dwr_terengganu/services/photo_store.dart';
import 'package:dwr_terengganu/utils/format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const user = AppUser(id: 7, email: 'ali@example.com', name: 'test');

Activity sample({
  String id = 'a1',
  int userId = 7,
  List<AccomplishmentRow> accomplishments = const [],
  List<ResourceRow> labour = const [],
  ActivitySection lastSection = ActivitySection.accomplishment,
  DateTime? updatedAt,
  SiteLocation? location,
  List<String> beforePhotos = const [],
}) {
  final mukah = rmuByCode('304')!;
  return Activity(
    id: id,
    userId: userId,
    createdAt: DateTime.utc(2026, 12, 18, 1),
    updatedAt: updatedAt ?? DateTime.utc(2026, 12, 18, 2),
    date: DateTime(2026, 12, 18),
    rmuCode: mukah.code,
    rmuName: mukah.name,
    division: mukah.division,
    package: mukah.package,
    crewName: 'test',
    accomplishments: accomplishments,
    labour: labour,
    lastSection: lastSection,
    location: location,
    beforePhotos: beforePhotos,
  );
}

final site = SiteLocation(
  lat: 2.9,
  lng: 112.1,
  accuracy: 8,
  capturedAt: DateTime.utc(2026, 12, 18, 1, 30),
  source: LocationSource.photo,
);

late Directory photoFolder;
late PhotoStore photos;

final testServer = ApiConfig.parse('http://test.local', allowHttp: true);

/// The server's answer to a stored report.
http.Response accepted(int sn) => http.Response(
      jsonEncode({
        'alreadyReceived': false,
        'report': {
          'sn': sn,
          'receivedAt': '2026-12-18T10:10:00+08:00',
          'status': '0/3 pending',
        },
      }),
      201,
      headers: {'content-type': 'application/json'},
    );

http.Response refused(int status, String detail) => http.Response(
      jsonEncode({'error': 'validation_failed', 'detail': detail}),
      status,
      headers: {'content-type': 'application/json'},
    );

/// A report as GET /api/daily-work-reports/:id returns it.
Map<String, dynamic> serverReport({
  int sn = 41,
  String clientId = 'from-server',
  String status = '0/3 pending',
  List<Map<String, dynamic>> photos = const [],
}) =>
    {
      'id': sn,
      'sn': sn,
      'referenceNumber': 'P3/304/Mukah/2026/Dec/Danial/$sn',
      'clientId': clientId,
      'status': status,
      'date': '2026-12-19',
      'package': 3,
      'rmuCode': '304',
      'rmuName': 'Mukah',
      'division': 'Mukah',
      'crewName': 'Danial',
      'submittedBy': {'id': 7, 'username': 'test'},
      'generalRemarks': 'Siap.',
      'accomplishments': [
        {
          'id': 4, 'activityCode': '1012', 'activityDescription': 'Cold Patch',
          'routeNo': '22', 'chainageFrom': '1', 'chainageTo': '12',
          'siteRef': 'R', 'arrive': null, 'depart': '11:30', 'length': 2,
          'width': null, 'depth': null, 'productionValue': 1, 'unit': 'm2',
          'remarks': '',
        },
      ],
      'labour': [
        {'id': 5, 'code': 'L02', 'description': 'General Worker',
         'quantity': 3, 'unit': 'person', 'remarks': ''},
      ],
      'equipment': <Object>[],
      'material': [
        {'id': 6, 'code': 'M25', 'description': 'Water', 'quantity': 200,
         'unit': 'L', 'remarks': ''},
      ],
      'location': {
        'lat': 2.9, 'lng': 112.1, 'accuracy': null, 'source': 'pin',
        'capturedAt': '2026-12-19T19:40:00+08:00',
      },
      'photos': photos,
      'createdAt': '2026-12-19T19:00:00+08:00',
      'updatedAt': '2026-12-19T19:50:00+08:00',
      'submittedAt': '2026-12-19T19:50:35.756+08:00',
      'receivedAt': '2026-12-19T19:50:36.104+08:00',
    };

http.Response jsonReply(Object body, [int status = 200]) => http.Response(
    jsonEncode(body), status,
    headers: {'content-type': 'application/json'});

/// A stand-in for the backend: accepts uploads as SN [sn], lists [stored]
/// (the user's reports) a page at a time, and serves them and [files]
/// (photo bytes by url path). [log] sees every request.
MockClientHandler fakeServer({
  int sn = 15,
  List<Map<String, dynamic>> stored = const [],
  Map<String, List<int>> files = const {},
  void Function(http.Request request)? log,
}) =>
    (request) async {
      log?.call(request);
      final path = request.url.path;
      if (request.method == 'POST') return accepted(sn);
      if (path == '/api/daily-work-reports') {
        final limit = int.parse(request.url.queryParameters['limit'] ?? '50');
        final offset = int.parse(request.url.queryParameters['offset'] ?? '0');
        return jsonReply({
          'total': stored.length,
          'limit': limit,
          'offset': offset,
          'reports': [
            for (final r in stored.skip(offset).take(limit))
              {'id': r['id'], 'clientId': r['clientId'], 'status': r['status']},
          ],
        });
      }
      if (files.containsKey(path)) {
        return http.Response.bytes(files[path]!, 200,
            headers: {'content-type': 'image/jpeg'});
      }
      final report =
          stored.where((r) => path == '/api/daily-work-reports/${r['id']}');
      if (report.isNotEmpty) return jsonReply({'report': report.first});
      return refused(404, 'This report does not exist, or you cannot see it.');
    };

/// An uploader that talks to [server] instead of the network. By default
/// the server accepts everything, as SN 15, and has nothing else.
ActivityUploader uploaderFor(
  ActivityStore store, {
  MockClientHandler? server,
  String? token = 'good-token',
  Future<void> Function(String token)? onUnauthorized,
}) =>
    ActivityUploader(
      store: store,
      api: ActivityApi(
        config: testServer,
        client: MockClient(server ?? fakeServer()),
      ),
      photos: photos,
      token: () => token,
      onUnauthorized: onUnauthorized ?? (_) async {},
    );

ActivityPage page(ActivityStore store, Activity activity,
        {ActivityUploader? uploader}) =>
    ActivityPage(
      user: user,
      store: store,
      photos: photos,
      locationService: LocationService(),
      uploader: uploader ?? uploaderFor(store),
      activity: activity,
    );

ActivitiesPage listPage(ActivityStore store, {ActivityUploader? uploader}) =>
    ActivitiesPage(
      user: user,
      store: store,
      photos: photos,
      locationService: LocationService(),
      uploader: uploader ?? uploaderFor(store),
      onLogout: () async {},
    );

/// Ready to submit, and submitted.
Activity submittedSample({String id = 'a1', int userId = 7}) => sample(
      id: id,
      userId: userId,
      accomplishments: const [route],
      labour: const [driver],
      location: site,
    ).copyWith(
      status: ActivityStatus.submitted,
      submittedAt: DateTime.utc(2026, 12, 18, 2, 5),
    );

const route = AccomplishmentRow(
  id: 'r1',
  activityCode: '3018',
  activityDescription: 'Shallow Patching',
  routeNo: 'Q1289',
  chainageFrom: '0+200',
  chainageTo: '0+300',
  siteRef: 'L',
  arrive: '08:00',
  depart: '12:00',
  length: 10.5,
  width: 2.3,
  depth: 0.05,
  productionValue: 24.15,
  unit: 'm2',
  remarks: 'Near the school',
);

const driver = ResourceRow(
  id: 'l1',
  code: 'L03',
  description: 'Driver',
  quantity: 2,
  unit: 'person',
);

/// A phone-sized screen, so the activity page lays out as on a phone.
void phoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> chooseFromDropdown(
    WidgetTester tester, String field, String item) async {
  await tester.tap(find.text(field));
  await tester.pumpAndSettle();
  // A long menu only builds the items in view: scroll to the one wanted.
  final menu = find
      .ancestor(
        of: find.byWidgetPredicate((w) => w is DropdownMenuItem).last,
        matching: find.byType(Scrollable),
      )
      .first;
  final inMenu = find.descendant(of: menu, matching: find.text(item));
  final position = tester.state<ScrollableState>(menu).position;
  while (inMenu.evaluate().isEmpty &&
      position.pixels < position.maxScrollExtent) {
    position.jumpTo(
        (position.pixels + 200).clamp(0, position.maxScrollExtent));
    await tester.pump();
  }
  await tester.ensureVisible(inMenu);
  await tester.pumpAndSettle();
  await tester.tap(inMenu);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    photoFolder = await Directory.systemTemp.createTemp('dwr_photos');
    photos = PhotoStore(storage: MemoryTextStorage());
    await photos.init(folder: photoFolder);
  });
  tearDownAll(() => photoFolder.delete(recursive: true));

  group('Dates', () {
    test('ISO week numbers match the web system', () {
      expect(isoWeek(DateTime(2026, 12, 18)), 51);
      expect(isoWeek(DateTime(2021, 1, 1)), 53); // Belongs to 2020.
      expect(isoWeek(DateTime(2025, 12, 29)), 1); // Belongs to 2026.
      expect(isoWeek(DateTime(2026, 1, 1)), 1);
    });

    test('Malaysia date and day formats', () {
      // 17:00 UTC is already the next day in Malaysia.
      expect(malaysiaToday(DateTime.utc(2026, 12, 18, 17)),
          DateTime(2026, 12, 19));
      expect(formatDay(DateTime(2026, 12, 18)), '18 Dec 2026');
      expect(isoDay(DateTime(2026, 2, 3)), '2026-02-03');
      expect(parseIsoDay('2026-02-03'), DateTime(2026, 2, 3));
      expect(parseIsoDay('bad'), isNull);
      expect(formatNumber(3), '3');
      expect(formatNumber(2.50), '2.5');
      expect(formatNumber(0.05), '0.05');
    });
  });

  group('Activity', () {
    test('reference number follows the web format', () {
      expect(sample().referenceNumber, 'P3/304/Mukah/2026/Dec/test/-');
      expect(sample().weekNo, 51);
    });

    test('survives a JSON round trip', () {
      final a = sample(
        accomplishments: const [route],
        labour: const [driver],
        lastSection: ActivitySection.labour,
        location: site,
        beforePhotos: const ['photo_1.jpg'],
      ).copyWith(
        generalRemarks: '1. PREMIX=9000KG',
        afterPhotos: const ['photo_2.jpg'],
        approvalStatus: '2/3 pending',
      );
      final copy = Activity.fromJson(
          jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);

      expect(copy.referenceNumber, a.referenceNumber);
      expect(copy.date, DateTime(2026, 12, 18));
      expect(copy.accomplishments.single.productionValue, 24.15);
      expect(copy.accomplishments.single.chainage, '0+200 ~ 0+300');
      expect(copy.labour.single.description, 'Driver');
      expect(copy.generalRemarks, '1. PREMIX=9000KG');
      expect(copy.lastSection, ActivitySection.labour);
      expect(copy.isDraft, isTrue);
      expect(copy.beforePhotos, ['photo_1.jpg']);
      expect(copy.afterPhotos, ['photo_2.jpg']);
      expect(copy.location!.source, LocationSource.photo);
      expect(copy.location!.accuracy, 8);
      expect(copy.rowCount(ActivitySection.images), 2);
      expect(copy.approvalStatus, '2/3 pending');
    });

    test('the approval status says who the report waits for', () {
      expect(sample().pendingWith, isNull); // a draft
      expect(submittedSample().pendingWith, isNull); // not uploaded yet

      final uploaded = submittedSample().copyWith(sn: 41);
      final pending = <String?, (String, String)>{
        null: ('Service Provider', '0/3 pending'), // server sent no status
        '0/3 pending': ('Service Provider', '0/3 pending'),
        '1/3 pending': ('Engineering Consultant', '1/3 pending'),
        '2/3 pending': ('JKR', '2/3 pending'),
      };
      for (final MapEntry(key: status, value: (party, label))
          in pending.entries) {
        final a = uploaded.copyWith(approvalStatus: status);
        expect(a.pendingWith?.party, party, reason: '$status');
        expect(a.approvalStatusLabel, label, reason: '$status');
        expect(a.isApprovalCompleted, isFalse, reason: '$status');
      }

      final done = uploaded.copyWith(approvalStatus: '3/3 completed');
      expect(done.isApprovalCompleted, isTrue);
      expect(done.pendingWith, isNull);
      expect(done.approvalsDone, 3);
      expect(done.approvalStatusLabel, '3/3 completed');
    });

    test('old drafts give their one activity to their rows', () {
      final json = sample().toJson()
        ..['activityCode'] = '1011'
        ..['activityDescription'] = 'Pothole Repair'
        ..['accomplishments'] = [
          {'id': 'old', 'routeNo': 'Q1'},
        ];
      final copy = Activity.fromJson(json);
      expect(copy.accomplishments.single.activityCode, '1011');
      expect(copy.activitySummary, '1011 - Pothole Repair');
      expect(copy.mainActivityCode, '1011');
    });

    test('drafts saved before the rename keep their production value', () {
      final row = AccomplishmentRow.fromJson(
          {'id': 'old', 'routeNo': 'Q1', 'quantity': 12.5, 'unit': 'm2'});
      expect(row.productionValue, 12.5);
      expect(row.toJson()['productionValue'], 12.5);
    });

    test('every accomplishment needs an activity to submit', () {
      final a = sample(
        accomplishments: [
          AccomplishmentRow.fromJson({'id': 'x', 'routeNo': 'Q1'}),
        ],
        labour: const [driver],
        location: site,
      );
      expect(a.missingForSubmit,
          ['Choose the activity of every accomplishment.']);
    });

    test('location can be cleared, and is kept otherwise', () {
      final a = sample(location: site);
      expect(a.copyWith(crewName: 'B').location, isNotNull);
      expect(a.copyWith(location: null).location, isNull);
    });

    test('needs an accomplishment, a labour row and a location to submit',
        () {
      expect(sample().missingForSubmit, hasLength(3));
      expect(
          sample(accomplishments: const [route], labour: const [driver])
              .missingForSubmit,
          ['Add the location (Image tab).']);
      expect(
          sample(
            accomplishments: const [route],
            labour: const [driver],
            location: site,
          ).missingForSubmit,
          isEmpty);
    });

    test('Edit Details keeps the rows', () {
      final a = sample(accomplishments: const [route]);
      final edited = a.withDetailsOf(
          sample().copyWith(rmu: rmuByCode('101'), crewName: 'Crew B'));
      expect(edited.rmuName, 'Kuching');
      expect(edited.crewName, 'Crew B');
      expect(edited.referenceNumber, 'P1/101/Kuching/2026/Dec/Crew B/-');
      expect(edited.accomplishments, hasLength(1));
    });
  });

  group('ActivityStore', () {
    test('keeps each user\'s activities apart, last edited first', () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(sample(id: 'old', updatedAt: DateTime.utc(2026, 1, 1)));
      await store.save(sample(id: 'new', updatedAt: DateTime.utc(2026, 2, 1)));
      await store.save(sample(id: 'other', userId: 8));

      expect((await store.load(7)).map((a) => a.id), ['new', 'old']);
      expect((await store.load(8)).map((a) => a.id), ['other']);

      await store.delete('old');
      expect((await store.load(7)).map((a) => a.id), ['new']);
    });

    test('quick saves in a row keep the last one', () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample();
      // Not awaited on purpose, as the page does.
      store.save(a.copyWith(generalRemarks: 'one'));
      store.save(a.copyWith(generalRemarks: 'two'));
      await store.save(a.copyWith(generalRemarks: 'three'));
      final saved = await store.load(7);
      expect(saved.single.generalRemarks, 'three');
    });
  });

  group('PhotoStore', () {
    test('remembers which activity the camera was opened for', () async {
      final store = PhotoStore(storage: MemoryTextStorage());
      await store.init(folder: photoFolder);
      expect(await store.loadPending(), isNull);
      await store.savePending(const PendingShot(
          userId: 7, activityId: 'a1', kind: PhotoKind.after));
      final pending = await store.loadPending();
      expect(pending!.activityId, 'a1');
      expect(pending.kind, PhotoKind.after);
      await store.clearPending();
      expect(await store.loadPending(), isNull);
    });

    test('deletes photo files, skipping missing ones', () async {
      final file = File('${photoFolder.path}/photo_del.jpg');
      await file.writeAsBytes([1, 2, 3]);
      await photos.delete(['photo_del.jpg', 'photo_gone.jpg']);
      expect(await file.exists(), isFalse);
    });
  });

  group('Upload', () {
    test('the report matches what the server expects', () {
      final a = submittedSample().copyWith(
        beforePhotos: ['b1.jpg', 'gone.jpg'],
        afterPhotos: ['a1.jpg'],
        generalRemarks: '  Hujan petang.  ',
      );
      final json = uploadJson(a, photos: {'b1.jpg', 'a1.jpg'});
      expect(json['clientId'], 'a1');
      expect(json['date'], '2026-12-18');
      expect(json['package'], 3);
      expect(json['rmuCode'], '304');
      expect(json['rmuName'], 'Mukah');
      expect(json['crewName'], 'test');
      expect(json['generalRemarks'], 'Hujan petang.');
      expect(json['beforePhotos'], ['b1.jpg']); // gone.jpg has no file
      expect(json['afterPhotos'], ['a1.jpg']);
      final row = (json['accomplishments'] as List).single as Map;
      expect(row['activityCode'], '3018');
      expect(row['routeNo'], 'Q1289');
      expect(row['productionValue'], 24.15);
      expect(row.containsKey('quantity'), isFalse);
      expect(((json['labour'] as List).single as Map)['code'], 'L03');
      expect(json['equipment'], isEmpty);
      final location = json['location'] as Map;
      expect(location['source'], 'photo');
      expect(location['capturedAt'], '2026-12-18T09:30:00.000+08:00');
      expect(json['submittedAt'], '2026-12-18T10:05:00.000+08:00');
      // Survives being sent as text.
      expect(jsonDecode(jsonEncode(json)), isA<Map>());
    });

    test('sends the report and the photo files with the token', () async {
      await photos.file('photo_up.jpg').writeAsBytes([0xff, 0xd8, 0xff, 1]);
      final a = submittedSample().copyWith(beforePhotos: ['photo_up.jpg']);
      late http.Request sent;
      final api = ActivityApi(
        config: testServer,
        client: MockClient((request) async {
          sent = request;
          return accepted(7);
        }),
      );

      final result = await api.submit('good-token', a, photos.file);

      expect(result.sn, 7);
      expect(result.receivedAt, DateTime.utc(2026, 12, 18, 2, 10));
      expect(sent.method, 'POST');
      expect(sent.url.toString(), 'http://test.local/api/daily-work-reports');
      expect(sent.headers['Authorization'], 'Bearer good-token');
      expect(sent.headers['content-type'], startsWith('multipart/form-data'));
      final body = latin1.decode(sent.bodyBytes);
      expect(body, contains('name="report"'));
      expect(body, contains('"clientId":"a1"'));
      expect(body, contains('name="photos"; filename="photo_up.jpg"'));
    });

    test('a received activity gets its SN; drafts and others are not sent',
        () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(submittedSample(id: 'mine'));
      await store.save(sample(id: 'draft'));
      await store.save(submittedSample(id: 'other', userId: 8));
      final requests = <String>[];
      final uploader = uploaderFor(store,
          server: fakeServer(
              sn: 31,
              log: (request) {
                if (request.method == 'POST') requests.add(request.url.path);
              }));

      await uploader.uploadAll(user.id);

      expect(requests, hasLength(1));
      final mine = (await store.get('mine'))!;
      expect(mine.sn, 31);
      expect(mine.isUploaded, isTrue);
      expect(mine.uploadedAt, DateTime.utc(2026, 12, 18, 2, 10));
      expect(mine.approvalStatus, '0/3 pending');
      expect(mine.pendingWith!.party, 'Service Provider');
      expect((await store.get('draft'))!.sn, isNull);
      expect((await store.get('other'))!.sn, isNull);
      expect(uploader.problem, isNull);

      // Already received: not sent again.
      await uploader.uploadAll(user.id);
      expect(requests, hasLength(1));
    });

    test('refused by the server: back to the drafts with the reason',
        () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(submittedSample());
      final uploader = uploaderFor(store,
          server: (_) async =>
              refused(400, 'Add at least one labour row.'));

      await uploader.uploadAll(user.id);

      final a = (await store.get('a1'))!;
      expect(a.isDraft, isTrue);
      expect(a.submittedAt, isNull);
      expect(a.uploadError, 'Add at least one labour row.');
      expect(a.lastSection, ActivitySection.approval);
      // Submitting again clears the reason.
      expect(
        a.copyWith(status: ActivityStatus.submitted, uploadError: null)
            .uploadError,
        isNull,
      );
    });

    test('no internet: keeps waiting and says why', () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(submittedSample());
      final uploader = uploaderFor(store,
          server: (_) async => throw http.ClientException('offline'));

      await uploader.uploadAll(user.id);

      final a = (await store.get('a1'))!;
      expect(a.waitingToUpload, isTrue);
      expect(a.uploadError, isNull);
      expect(uploader.problem, contains("Can't reach the server"));
      expect(uploader.busy, isFalse);
    });

    test('expired session: marks it and keeps waiting', () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(submittedSample());
      String? expired;
      final uploader = uploaderFor(store,
          server: (_) async => refused(401, 'Session expired'),
          onUnauthorized: (token) async => expired = token);

      await uploader.uploadAll(user.id);

      expect(expired, 'good-token');
      expect((await store.get('a1'))!.waitingToUpload, isTrue);
      expect(uploader.problem, ActivityUploader.sessionExpiredMessage);

      // Without a token nothing is sent.
      var sent = 0;
      final signedOut = uploaderFor(store,
          token: null, server: fakeServer(log: (_) => sent++));
      await signedOut.uploadAll(user.id);
      expect(sent, 0);
      expect(signedOut.problem, ActivityUploader.sessionExpiredMessage);
    });

    test('a store update keeps changes saved by others', () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = submittedSample();
      await store.save(a);
      await store.update('a1', (s) => s.copyWith(sn: 5));
      // A page that still holds the old copy only changes the tab.
      await store.update(
          'a1', (s) => s.copyWith(lastSection: ActivitySection.images));
      final saved = (await store.get('a1'))!;
      expect(saved.sn, 5);
      expect(saved.lastSection, ActivitySection.images);
      expect(await store.update('missing', (s) => s), isNull);
    });
  });

  group('Fetch from the server', () {
    test('a report missing on the phone is saved, with its photos', () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      final report = serverReport(photos: [
        {
          'id': 9, 'kind': 'before', 'fileName': 'photo_srv1.jpg',
          'contentType': 'image/jpeg', 'sizeBytes': 4,
          'url': '/api/daily-work-reports/41/photos/9',
        },
        {
          'id': 10, 'kind': 'after', 'fileName': 'photo_srv2.jpg',
          'contentType': 'image/jpeg', 'sizeBytes': 3,
          'url': '/api/daily-work-reports/41/photos/10',
        },
      ]);
      final requests = <String>[];
      final uploader = uploaderFor(store,
          server: fakeServer(
            stored: [report],
            files: {
              '/api/daily-work-reports/41/photos/9': [0xff, 0xd8, 0xff, 1],
              '/api/daily-work-reports/41/photos/10': [0xff, 0xd8, 0xff],
            },
            log: (r) => requests.add('${r.method} ${r.url.path}'),
          ));

      await uploader.uploadAll(user.id);

      expect(uploader.problem, isNull);
      final a = (await store.get('from-server'))!;
      expect(a.userId, user.id);
      expect(a.isUploaded, isTrue);
      expect(a.sn, 41);
      expect(a.approvalStatus, '0/3 pending');
      expect(a.referenceNumber, 'P3/304/Mukah/2026/Dec/Danial/41');
      expect(a.date, DateTime(2026, 12, 19));
      expect(a.generalRemarks, 'Siap.');
      expect(a.accomplishments.single.activityLabel, '1012 - Cold Patch');
      expect(a.accomplishments.single.arrive, '');
      expect(a.accomplishments.single.depart, '11:30');
      expect(a.accomplishments.single.length, 2);
      expect(a.labour.single.code, 'L02');
      expect(a.material.single.quantity, 200);
      expect(a.location!.source, LocationSource.pin);
      expect(a.location!.accuracy, isNull);
      expect(a.submittedAt, DateTime.utc(2026, 12, 19, 11, 50, 35, 756));
      expect(a.beforePhotos, ['photo_srv1.jpg']);
      expect(a.afterPhotos, ['photo_srv2.jpg']);
      expect(await photos.file('photo_srv1.jpg').readAsBytes(),
          [0xff, 0xd8, 0xff, 1]);
      expect(photos.file('photo_srv1.jpg.part').existsSync(), isFalse);

      // The next run finds it on the phone and fetches nothing more.
      requests.clear();
      await uploader.uploadAll(user.id);
      expect(requests, ['GET /api/daily-work-reports']);
      expect(await store.load(user.id), hasLength(1));
    });

    test('reports already on the phone are not fetched again', () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(submittedSample().copyWith(sn: 41));
      final requests = <String>[];
      final uploader = uploaderFor(store,
          server: fakeServer(
            stored: [serverReport(clientId: 'a1')],
            log: (r) => requests.add(r.url.path),
          ));

      await uploader.uploadAll(user.id);

      expect(requests, ['/api/daily-work-reports']);
      expect((await store.get('a1'))!.crewName, 'test'); // phone copy kept
    });

    test('an approval made on the server reaches the phone', () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(
          submittedSample().copyWith(sn: 41, approvalStatus: '0/3 pending'));
      final uploader = uploaderFor(store,
          server: fakeServer(stored: [
            serverReport(clientId: 'a1', status: '2/3 pending'),
          ]));

      await uploader.uploadAll(user.id);

      final a = (await store.get('a1'))!;
      expect(a.approvalStatus, '2/3 pending');
      expect(a.pendingWith!.party, 'JKR');
      expect(a.crewName, 'test'); // only the status is taken
      expect(uploader.problem, isNull);
    });

    test('a photo that will not download: nothing saved, tried next time',
        () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      final report = serverReport(photos: [
        {
          'id': 9, 'kind': 'before', 'fileName': 'photo_ok.jpg',
          'sizeBytes': 2, 'url': '/api/daily-work-reports/41/photos/9',
        },
        {
          'id': 10, 'kind': 'before', 'fileName': 'photo_gone.jpg',
          'sizeBytes': 2, 'url': '/api/daily-work-reports/41/photos/10',
        },
      ]);
      final uploader = uploaderFor(store,
          server: fakeServer(stored: [
            report
          ], files: {
            '/api/daily-work-reports/41/photos/9': [1, 2],
          }));

      await uploader.uploadAll(user.id);

      expect(await store.load(user.id), isEmpty);
      expect(uploader.problem, 'A photo could not be downloaded (404).');
      // The photo downloaded before the failure was not left behind.
      expect(photos.file('photo_ok.jpg').existsSync(), isFalse);
    });

    test('a report with a broken field is skipped, the others are saved',
        () async {
      final store = ActivityStore(storage: MemoryTextStorage());
      final broken = serverReport(sn: 50, clientId: 'broken')..['date'] = 'x';
      final uploader = uploaderFor(store,
          server: fakeServer(stored: [broken, serverReport(sn: 51)]));

      await uploader.uploadAll(user.id);

      expect((await store.load(user.id)).map((a) => a.id), ['from-server']);
      expect(uploader.problem, isNull);
    });

    test('lists every page of the user\'s reports', () async {
      final stored = [
        for (var i = 1; i <= 205; i++) {'id': i, 'clientId': 'c$i'},
      ];
      final api = ActivityApi(
          config: testServer,
          client: MockClient(fakeServer(stored: stored)));
      final mine = await api.listMine('good-token');
      expect(mine, hasLength(205));
      expect(mine.last.clientId, 'c205');
    });

    testWidgets('after a reinstall, Submitted shows the server reports',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage()); // empty
      await tester.pumpWidget(MaterialApp(
        home: listPage(store,
            uploader: uploaderFor(store,
                server: fakeServer(stored: [
                  serverReport(sn: 1, clientId: 'one'),
                  serverReport(sn: 2, clientId: 'two'),
                ]))),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Submitted (2)'), findsOneWidget);
      await tester.tap(find.text('Submitted (2)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('SN 1'), findsOneWidget);
      expect(find.textContaining('SN 2'), findsOneWidget);
      expect(find.text('1012 - Cold Patch'), findsNWidgets(2));
    });
  });

  group('Screens', () {
    testWidgets('create an activity, add a row, see it in drafts',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      await tester.pumpWidget(MaterialApp(
        home: listPage(store),
      ));
      await tester.pumpAndSettle();
      expect(find.text('No drafts.'), findsOneWidget);

      await tester.tap(find.text('New activity'));
      await tester.pumpAndSettle();
      // The crew name starts as the signed-in user's name.
      expect(find.widgetWithText(TextFormField, 'test'), findsOneWidget);
      await chooseFromDropdown(tester, 'RMU *', 'Mukah (304)');
      // The activity is chosen per accomplishment, not here.
      expect(find.text('Activity *'), findsNothing);
      await tester.tap(find.text('Create activity'));
      await tester.pumpAndSettle();

      // The activity page, saved already.
      expect(find.text('Mukah'), findsWidgets);
      expect(find.text('304'), findsOneWidget);
      expect(await store.load(user.id), hasLength(1));

      await tester.tap(find.text('Add accomplishment'));
      await tester.pumpAndSettle();
      await chooseFromDropdown(tester, 'Activity *', '3018 - Shallow Patching');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Route No *'), 'Q1289');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Length *'), '10');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Width *'), '2.5');
      await tester.pump();
      // Production value is worked out from the size.
      expect(
          find.widgetWithText(TextFormField, '25'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('3018 - Shallow Patching'), findsOneWidget);
      expect(find.text('Route Q1289'), findsOneWidget);
      final saved = (await store.load(user.id)).single;
      expect(saved.accomplishments.single.productionValue, 25);
      expect(saved.accomplishments.single.activityCode, '3018');

      // A second row starts with the same activity.
      await tester.tap(find.text('Add accomplishment'));
      await tester.pumpAndSettle();
      expect(find.text('3018 - Shallow Patching'), findsNWidgets(2));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Back to the list: the draft shows its progress.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Drafts (1)'), findsOneWidget);
      expect(find.textContaining('Mukah · test'), findsOneWidget);
      expect(find.text('3018 - Shallow Patching'), findsOneWidget);
      // No section chips on the card.
      expect(find.text('Accomplish.'), findsNothing);
    });

    test('every activity has its production value unit', () {
      expect(activityCodes, hasLength(38));
      expect(activityCodes.map((a) => a.code).toSet(), hasLength(38));
      expect(itemByCode(activityCodes, '1011')!.unit, 'm2');
      expect(itemByCode(activityCodes, '1032')!.unit, '1000sqm');
      expect(itemByCode(activityCodes, '6052')!.unit, 'nos');
      expect(itemByCode(activityCodes, '9500')!.unit, '');
      // A worked-out value comes out in the activity's own unit.
      for (final a in activityCodes) {
        if (a.formula.locked) expect(a.formula.unit, a.unit, reason: a.code);
      }
    });

    test('the activity table: which values are worked out, and how', () {
      Formula formula(String code) => itemByCode(activityCodes, code)!.formula;
      Set<Dimension> extras(String code) =>
          itemByCode(activityCodes, code)!.extras;

      // Lock Production Field ✗: typed in.
      for (final code in [
        '1051', '1061', '1071', '6052', '6062', '6063', //
        '9091', '9093', '9194', '9195', '9500',
      ]) {
        expect(formula(code), Formula.typed, reason: code);
      }
      expect(activityCodes.where((a) => a.formula.locked), hasLength(27));

      expect(formula('1012'), Formula.areaM2);
      expect(extras('1012'), {Dimension.depth});
      expect(formula('1021'), Formula.volumeM3);
      expect(formula('1032'), Formula.area1000sqm);
      expect(formula('1041'), Formula.lengthKm);
      expect(formula('1073'), Formula.lengthM);
      expect(formula('3015'), Formula.lengthOrWidthM);
      expect(extras('3015'), {Dimension.depth});
      expect(formula('3022'), Formula.lengthKm);
      expect(extras('3022'), {Dimension.width});
      expect(extras('3024'), {Dimension.width});
      expect(formula('9092'), Formula.lengthKm);
    });

    test('a formula works out the value from the size as entered', () {
      expect(Formula.areaM2.compute(length: 10, width: 2.5), 25);
      expect(Formula.areaM2.compute(length: 10), isNull);
      expect(Formula.volumeM3.compute(length: 2, width: 1.5, depth: 0.05),
          0.15);
      // km × m = 1000 m²: 0.2 km × 3 m = 600 m² = 0.6.
      expect(Formula.area1000sqm.compute(length: 0.2, width: 3), 0.6);
      expect(Formula.lengthKm.compute(length: 1.25, width: 4), 1.25);
      expect(Formula.lengthOrWidthM.compute(length: 12, width: 3), 12);
      expect(Formula.lengthOrWidthM.compute(width: 3), 3);
      expect(Formula.lengthOrWidthM.compute(), isNull);
      expect(Formula.typed.compute(length: 1, width: 1, depth: 1), isNull);
      // To 3 decimals.
      expect(Formula.areaM2.compute(length: 1.111, width: 1.111), 1.234);
    });

    testWidgets('choosing an activity sets its unit and works out the value',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample();
      await store.save(a);
      await tester.pumpWidget(MaterialApp(home: page(store, a)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add accomplishment'));
      await tester.pumpAndSettle();

      final unitBox = find.byKey(const ValueKey('unit'));
      final valueBox = find.descendant(
          of: find.byKey(const ValueKey('productionValue')),
          matching: find.byType(EditableText),
          matchRoot: true);
      // The box's texts are its label, Unit, and the unit itself.
      String unit() => tester
          .widgetList<Text>(
              find.descendant(of: unitBox, matching: find.byType(Text)))
          .map((t) => t.data)
          .singleWhere((text) => text != 'Unit')!;
      EditableText value() => tester.widget<EditableText>(valueBox);
      Finder field(String label) => find.widgetWithText(TextFormField, label);

      await chooseFromDropdown(tester, 'Activity *', '1011 - Pothole Repair');
      expect(unit(), 'm2');
      expect(find.text('Worked out from length (m) × width (m).'),
          findsOneWidget);
      // Depth is an extra: it may be filled in but doesn't count.
      expect(field('Depth'), findsOneWidget);
      await tester.enterText(field('Length *'), '200');
      await tester.enterText(field('Width *'), '3');
      await tester.enterText(field('Depth'), '0.05');
      await tester.pump();
      expect(value().controller.text, '600');
      // Locked: it can't be typed over.
      expect(value().readOnly, isTrue);

      // Grass cutting is length (km) × width (m), in 1000 m². The same
      // length is now shown in km: 0.2 km × 3 m = 0.6.
      await chooseFromDropdown(
          tester, '1011 - Pothole Repair', '1032 - Shoulder Grass Cutting');
      expect(unit(), '1000sqm');
      expect(tester.widget<TextFormField>(field('Length *')).controller!.text,
          '0.2');
      expect(find.text('km'), findsOneWidget);
      expect(field('Depth'), findsNothing);
      expect(value().controller.text, '0.6');

      // Culverts are counted: no size, and the value is typed in.
      await chooseFromDropdown(tester, '1032 - Shoulder Grass Cutting',
          '1051 - Routine Culvert Maintenance');
      expect(unit(), 'nos');
      expect(field('Length *'), findsNothing);
      expect(field('Width *'), findsNothing);
      expect(value().controller.text, '');
      expect(value().readOnly, isFalse);
      expect(find.text('Type in the value.'), findsOneWidget);
    });

    testWidgets('crack sealing takes the length, or else the width',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(accomplishments: const []);
      await store.save(a);
      await tester.pumpWidget(MaterialApp(home: page(store, a)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add accomplishment'));
      await tester.pumpAndSettle();
      await chooseFromDropdown(tester, 'Activity *', '3015 - Crack Sealing');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Route No *'), 'Q1');

      // Neither given: the length field asks for one of them.
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Length or width'), findsOneWidget);

      final value = find.descendant(
          of: find.byKey(const ValueKey('productionValue')),
          matching: find.byType(EditableText));
      String shown() => tester.widget<EditableText>(value).controller.text;
      await tester.enterText(find.widgetWithText(TextFormField, 'Width'), '3');
      await tester.pump();
      expect(shown(), '3');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Length'), '12.5');
      await tester.pump();
      expect(shown(), '12.5');

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final row = (await store.load(a.userId)).single.accomplishments.single;
      expect(row.productionValue, 12.5);
      expect(row.unit, 'm');
      expect(row.length, 12.5);
      expect(row.width, 3);
    });

    testWidgets('a length in km is saved in metres, unused sizes are dropped',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(accomplishments: const []);
      await store.save(a);
      await tester.pumpWidget(MaterialApp(home: page(store, a)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add accomplishment'));
      await tester.pumpAndSettle();
      Finder field(String label) => find.widgetWithText(TextFormField, label);

      // Filled in for patching, then the activity is changed to 3022.
      await chooseFromDropdown(tester, 'Activity *', '3018 - Shallow Patching');
      await tester.enterText(field('Route No *'), 'Q1');
      await tester.enterText(field('Length *'), '1250');
      await tester.enterText(field('Width *'), '4');
      await tester.enterText(field('Depth'), '0.05');
      await tester.pump();
      await chooseFromDropdown(tester, '3018 - Shallow Patching',
          '3022 - Reshape Unpaved Roadway');
      expect(
          find.text("Width is optional and doesn't change the production value."),
          findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final row = (await store.load(a.userId)).single.accomplishments.single;
      expect(row.activityCode, '3022');
      expect(row.unit, 'km');
      expect(row.productionValue, 1.25);
      expect(row.length, 1250);
      expect(row.width, 4);
      // 3022 has no depth.
      expect(row.depth, isNull);
      // The card shows the length as it was typed.
      expect(find.text('L 1.25 km × W 4 m'), findsOneWidget);

      // Opened again, the length is in km and the value still matches.
      await tester.tap(find.text('3022 - Reshape Unpaved Roadway'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(field('Length *')).controller!.text,
          '1.25');
    });

    testWidgets('a draft reopens on the tab it was left on', (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(labour: const [driver], lastSection: ActivitySection.labour);
      await store.save(a);
      await tester.pumpWidget(MaterialApp(
        home: page(store, a),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Driver'), findsOneWidget);
      expect(find.text('Add labour'), findsOneWidget);
    });

    testWidgets('general remarks save while typing', (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(lastSection: ActivitySection.remarks);
      await store.save(a);
      await tester.pumpWidget(MaterialApp(
        home: page(store, a),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '1. PREMIX=9000KG');
      await tester.pump(const Duration(seconds: 1));
      expect((await store.load(user.id)).single.generalRemarks,
          '1. PREMIX=9000KG');
    });

    testWidgets('general remarks save when leaving the page right away',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(lastSection: ActivitySection.remarks);
      await store.save(a);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => page(store, a),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Typed and left');
      await tester.pageBack(); // Before the typing timer fires.
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect((await store.load(user.id)).single.generalRemarks,
          'Typed and left');
    });

    testWidgets('submit from the Approval tab locks the activity',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(
        accomplishments: const [route],
        labour: const [driver],
        location: site,
        lastSection: ActivitySection.approval,
      );
      await store.save(a);
      await tester.pumpWidget(MaterialApp(
        home: page(store, a),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Edit Details'), findsOneWidget);

      // Scroll up the way a finger would, past the details card.
      await tester.drag(find.text('Before you submit'), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit for approval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();

      final saved = (await store.load(user.id)).single;
      expect(saved.isSubmitted, isTrue);
      expect(saved.submittedAt, isNotNull);
      // Sent to the (test) server straight away, which gave it SN 15.
      expect(saved.sn, 15);
      expect(find.text('Edit Details'), findsNothing);
      expect(find.text('Pending approval by Service Provider'), findsOneWidget);
      expect(find.textContaining('Status: 0/3 pending.'), findsOneWidget);
      expect(find.textContaining('SN 15'), findsWidgets);
      expect(find.text('P3/304/Mukah/2026/Dec/test/15'), findsOneWidget);
    });

    testWidgets('the Approval tab shows how far along the approval line it is',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      Future<void> open(String status) async {
        final a = submittedSample().copyWith(
          sn: 41,
          approvalStatus: status,
          lastSection: ActivitySection.approval,
        );
        await store.save(a);
        await tester.pumpWidget(
            MaterialApp(key: UniqueKey(), home: page(store, a)));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('JKR'), 100,
            scrollable: find.byType(Scrollable).last);
      }

      await open('1/3 pending');
      expect(find.text('Pending approval by Engineering Consultant'),
          findsOneWidget);
      expect(find.text('1/3 pending'), findsOneWidget); // the status chip
      expect(find.text('Approved'), findsOneWidget); // the Service Provider
      expect(find.text('Pending'), findsOneWidget); // the Engineering Consultant

      await open('3/3 completed');
      expect(find.text('Completed, approved by all'), findsOneWidget);
      expect(find.text('3/3 completed'), findsOneWidget);
      expect(find.text('Approved'), findsNWidgets(3));
      expect(find.text('Pending'), findsNothing);
    });

    testWidgets('offline, a submitted activity waits and can be retried',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(submittedSample());
      var online = false;
      final reachable = fakeServer(sn: 21);
      final uploader = uploaderFor(store, server: (request) async {
        if (!online) throw http.ClientException('no signal');
        return reachable(request);
      });
      await tester.pumpWidget(MaterialApp(
        home: listPage(store, uploader: uploader),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submitted (1)'));
      await tester.pumpAndSettle();

      expect(find.text('1 activity waiting to upload'), findsOneWidget);
      expect(find.textContaining("Can't reach the server"), findsOneWidget);
      expect(find.text('Waiting to upload'), findsOneWidget);

      online = true;
      await tester.tap(find.text('Upload now'));
      await tester.pumpAndSettle();

      expect(find.text('1 activity waiting to upload'), findsNothing);
      expect(find.textContaining('SN 21'), findsOneWidget);
      expect((await store.get('a1'))!.sn, 21);
    });

    testWidgets('a draft the server sent back shows why', (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(
        accomplishments: const [route],
        labour: const [driver],
        location: site,
        lastSection: ActivitySection.approval,
      ).copyWith(uploadError: 'The crew name cannot contain "/".');
      await store.save(a);
      await tester.pumpWidget(MaterialApp(home: page(store, a)));
      await tester.pumpAndSettle();

      expect(find.text('Sent back'), findsOneWidget);
      expect(find.text('The server did not accept this activity'),
          findsOneWidget);
      expect(find.textContaining('cannot contain "/"'), findsOneWidget);
    });

    testWidgets('submit is blocked until the required rows are there',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(lastSection: ActivitySection.approval);
      await tester.pumpWidget(MaterialApp(
        home: page(store, a),
      ));
      await tester.pumpAndSettle();

      final button = tester.widget<FilledButton>(find.ancestor(
          of: find.text('Submit for approval'),
          matching: find.byWidgetPredicate((w) => w is FilledButton)));
      expect(button.onPressed, isNull);
      expect(find.text('No labour rows'), findsOneWidget);
      expect(find.text('No location'), findsOneWidget);
    });

    testWidgets('Image tab shows photos and the location', (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(
        location: site,
        beforePhotos: const ['photo_a.jpg'],
        lastSection: ActivitySection.images,
      );
      await store.save(a);
      await tester.pumpWidget(MaterialApp(home: page(store, a)));
      await tester.pump();

      expect(find.text('Before (1)'), findsOneWidget);
      expect(find.text('After (0)'), findsOneWidget);
      expect(find.text('Before photo'), findsOneWidget);
      expect(find.text('After photo'), findsOneWidget);
      expect(find.text('Capture Location'), findsOneWidget);
      expect(find.text('Pin on Map'), findsOneWidget);
      expect(find.text('2.900000'), findsOneWidget); // Lat in the box.
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('a photo can be deleted from the viewer', (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      final a = sample(
        accomplishments: const [route],
        beforePhotos: const ['photo_b.jpg'],
        lastSection: ActivitySection.images,
      );
      await store.save(a);
      await tester.pumpWidget(MaterialApp(home: page(store, a)));
      await tester.pump();

      await tester.tap(find.byType(Image));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Before · Activity Code: 3018'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Before (0)'), findsOneWidget);
      expect((await store.load(user.id)).single.beforePhotos, isEmpty);
    });
  });
}
