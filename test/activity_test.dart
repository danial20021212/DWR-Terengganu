import 'dart:convert';
import 'dart:io';

import 'package:dwr_terengganu/data/reference_data.dart';
import 'package:dwr_terengganu/models/activity.dart';
import 'package:dwr_terengganu/models/app_user.dart';
import 'package:dwr_terengganu/models/site_location.dart';
import 'package:dwr_terengganu/screens/activities_page.dart';
import 'package:dwr_terengganu/screens/activity_page.dart';
import 'package:dwr_terengganu/services/activity_store.dart';
import 'package:dwr_terengganu/services/location_service.dart';
import 'package:dwr_terengganu/services/photo_store.dart';
import 'package:dwr_terengganu/utils/format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

ActivityPage page(ActivityStore store, Activity activity) => ActivityPage(
      user: user,
      store: store,
      photos: photos,
      locationService: LocationService(),
      activity: activity,
    );

ActivitiesPage listPage(ActivityStore store) => ActivitiesPage(
      user: user,
      store: store,
      photos: photos,
      locationService: LocationService(),
      onLogout: () async {},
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
      expect(find.text('Edit Details'), findsNothing);
      expect(find.text('Submitted, waiting for approval'), findsOneWidget);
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
