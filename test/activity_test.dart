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
        'report': {'sn': sn, 'receivedAt': '2026-12-18T10:10:00+08:00'},
      }),
      201,
      headers: {'content-type': 'application/json'},
    );

http.Response refused(int status, String detail) => http.Response(
      jsonEncode({'error': 'validation_failed', 'detail': detail}),
      status,
      headers: {'content-type': 'application/json'},
    );

/// An uploader that talks to [server] instead of the network. By default
/// the server accepts everything, as SN 15.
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
        client: MockClient(server ?? (_) async => accepted(15)),
      ),
      photoFile: photos.file,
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
  quantity: 24.15,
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
  await tester.tap(find.text(item).last);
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
      );
      final copy = Activity.fromJson(
          jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);

      expect(copy.referenceNumber, a.referenceNumber);
      expect(copy.date, DateTime(2026, 12, 18));
      expect(copy.accomplishments.single.quantity, 24.15);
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
      expect(row['quantity'], 24.15);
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
      final uploader = uploaderFor(store, server: (request) async {
        requests.add(request.url.path);
        return accepted(31);
      });

      await uploader.uploadAll(user.id);

      expect(requests, hasLength(1));
      final mine = (await store.get('mine'))!;
      expect(mine.sn, 31);
      expect(mine.isUploaded, isTrue);
      expect(mine.uploadedAt, DateTime.utc(2026, 12, 18, 2, 10));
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
      final signedOut = uploaderFor(store, token: null, server: (_) async {
        sent++;
        return accepted(1);
      });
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
          find.widgetWithText(TextFormField, 'Length'), '10');
      await tester.enterText(find.widgetWithText(TextFormField, 'Width'), '2.5');
      await tester.pump();
      // Production value is worked out from the size.
      expect(
          find.widgetWithText(TextFormField, '25'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('3018 - Shallow Patching'), findsOneWidget);
      expect(find.text('Route Q1289'), findsOneWidget);
      final saved = (await store.load(user.id)).single;
      expect(saved.accomplishments.single.quantity, 25);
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
      expect(find.text('Submitted, waiting for approval'), findsOneWidget);
      expect(find.textContaining('SN 15'), findsWidgets);
      expect(find.text('P3/304/Mukah/2026/Dec/test/15'), findsOneWidget);
    });

    testWidgets('offline, a submitted activity waits and can be retried',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(submittedSample());
      var online = false;
      final uploader = uploaderFor(store, server: (_) async {
        if (!online) throw http.ClientException('no signal');
        return accepted(21);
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
