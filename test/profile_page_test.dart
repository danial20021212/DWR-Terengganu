import 'package:dwr_terengganu/config/api_config.dart';
import 'package:dwr_terengganu/data/reference_data.dart';
import 'package:dwr_terengganu/models/activity.dart';
import 'package:dwr_terengganu/models/app_user.dart';
import 'package:dwr_terengganu/screens/profile_page.dart';
import 'package:dwr_terengganu/services/activity_api.dart';
import 'package:dwr_terengganu/services/activity_store.dart';
import 'package:dwr_terengganu/services/activity_uploader.dart';
import 'package:dwr_terengganu/services/photo_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const kuchingWorker = AppUser(
  id: 16,
  email: 'package1kuching@srams.my',
  name: 'package1kuching',
  userLevel: 'Site Worker',
  package: 1,
  rmuCode: '101',
  rmuName: 'Kuching',
);

Activity activity(String id,
    {int userId = 16, bool submitted = false, int? sn}) {
  final kuching = rmuByCode('101')!;
  return Activity(
    id: id,
    userId: userId,
    createdAt: DateTime.utc(2026, 12, 24, 1),
    updatedAt: DateTime.utc(2026, 12, 24, 2),
    date: DateTime(2026, 12, 24),
    rmuCode: kuching.code,
    rmuName: kuching.name,
    division: kuching.division,
    package: kuching.package,
    crewName: 'crew',
    status: submitted ? ActivityStatus.submitted : ActivityStatus.draft,
    submittedAt: submitted ? DateTime.utc(2026, 12, 24, 3) : null,
    sn: sn,
  );
}

/// Never asked: the Profile tab only reads the uploader's state.
ActivityUploader uploaderFor(ActivityStore store) => ActivityUploader(
      store: store,
      api: ActivityApi(
        config: ApiConfig.parse('http://test.local', allowHttp: true),
        client: MockClient((_) async => http.Response('{}', 500)),
      ),
      photos: PhotoStore(storage: MemoryTextStorage()),
      token: () => 'good-token',
      onUnauthorized: (_) async {},
    );

Widget profile(
  AppUser user, {
  ActivityStore? store,
  bool sessionExpired = false,
  Future<void> Function()? onRefresh,
  Future<void> Function(String, String)? onChangePassword,
  Future<void> Function()? onLogout,
}) {
  final s = store ?? ActivityStore(storage: MemoryTextStorage());
  return MaterialApp(
    home: ProfilePage(
      user: user,
      store: s,
      uploader: uploaderFor(s),
      sessionExpired: sessionExpired,
      onRefresh: onRefresh ?? () async {},
      onChangePassword: onChangePassword ?? (_, _) async {},
      onLogout: onLogout ?? () async {},
    ),
  );
}

Finder tile(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(ListTile));

void phoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

void main() {
  group('Work area', () {
    testWidgets('a Site Worker sees their package and RMU', (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(profile(kuchingWorker));
      await tester.pumpAndSettle();

      expect(find.text('package1kuching'), findsOneWidget);
      expect(find.text('package1kuching@srams.my'), findsOneWidget);
      expect(find.text('Site Worker'), findsOneWidget);
      expect(find.text('P'), findsOneWidget); // The initial.
      expect(find.text('Package 1'), findsOneWidget);
      expect(find.text('Kuching (101)'), findsOneWidget);
      expect(
          find.text(
              'The Package tab shows the reports of Package 1 · Kuching.'),
          findsOneWidget);
    });

    testWidgets('an older saved session with only the RMU code still names it',
        (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(profile(const AppUser(
        id: 16, email: 'p@srams.my', name: 'p', userLevel: 'Site Worker',
        package: 1, rmuCode: '101',
      )));
      await tester.pumpAndSettle();
      expect(find.text('Kuching (101)'), findsOneWidget);
    });

    for (final level in ['Admin', 'JKR']) {
      testWidgets('$level sees every package', (tester) async {
        phoneScreen(tester);
        await tester.pumpWidget(profile(AppUser(
            id: 1, email: 'a@srams.my', name: 'admin', userLevel: level)));
        await tester.pumpAndSettle();

        expect(find.text('All packages'), findsOneWidget);
        expect(find.text('All RMUs'), findsOneWidget);
        expect(
            find.text('As $level, the Package tab shows the reports of every '
                'package and RMU.'),
            findsOneWidget);
      });
    }

    testWidgets('a package without an RMU sees the whole package',
        (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(profile(const AppUser(
          id: 6, email: 's@srams.my', name: 's',
          userLevel: 'Site Supervisor', package: 3)));
      await tester.pumpAndSettle();

      expect(find.text('All RMUs in the package'), findsOneWidget);
      expect(
          find.text('The Package tab shows the reports of every RMU in '
              'Package 3.'),
          findsOneWidget);
    });

    testWidgets('no package says to ask an admin', (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(profile(const AppUser(
          id: 6, email: 's@srams.my', name: 's', userLevel: 'Site Worker')));
      await tester.pumpAndSettle();

      expect(find.text('Not set'), findsNWidgets(2));
      expect(find.textContaining('Ask an admin to set one.'), findsOneWidget);
    });

    testWidgets('new details from the server are shown', (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      await tester.pumpWidget(profile(kuchingWorker, store: store));
      await tester.pumpAndSettle();
      expect(find.text('Kuching (101)'), findsOneWidget);

      await tester.pumpWidget(profile(
        const AppUser(
          id: 16, email: 'package1kuching@srams.my', name: 'package1kuching',
          userLevel: 'Engineering Consultant', package: 1, rmuCode: '102',
          rmuName: 'Sibu',
        ),
        store: store,
      ));
      await tester.pumpAndSettle();
      expect(find.text('Sibu (102)'), findsOneWidget);
      expect(find.text('Engineering Consultant'), findsOneWidget);
    });
  });

  group('On this phone', () {
    testWidgets('counts only this user\'s drafts and reports', (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      for (final a in [
        activity('d1'),
        activity('d2'),
        activity('w1', submitted: true),
        activity('u1', submitted: true, sn: 101),
        activity('u2', submitted: true, sn: 102),
        activity('u3', submitted: true, sn: 103),
        activity('other', userId: 99),
      ]) {
        await store.save(a);
      }
      await tester.pumpWidget(profile(kuchingWorker, store: store));
      await tester.pumpAndSettle();

      expect(find.descendant(of: tile('Drafts'), matching: find.text('2')),
          findsOneWidget);
      expect(
          find.descendant(
              of: tile('Waiting to upload'), matching: find.text('1')),
          findsOneWidget);
      expect(find.descendant(of: tile('Uploaded'), matching: find.text('3')),
          findsOneWidget);
      expect(find.text('They are sent when the phone has internet.'),
          findsOneWidget);
    });
  });

  group('Change password', () {
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.text('Change password'));
      await tester.pumpAndSettle();
    }

    Future<void> fill(WidgetTester tester, String current, String next,
        String again) async {
      final fields = find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField));
      await tester.enterText(fields.at(0), current);
      await tester.enterText(fields.at(1), next);
      await tester.enterText(fields.at(2), again);
      await tester.tap(find.widgetWithText(FilledButton, 'Change'));
      await tester.pumpAndSettle();
    }

    testWidgets('checks the new password before asking the server',
        (tester) async {
      phoneScreen(tester);
      var asked = 0;
      await tester.pumpWidget(profile(kuchingWorker,
          onChangePassword: (_, _) async => asked++));
      await tester.pumpAndSettle();
      await open(tester);

      await fill(tester, 'random', 'short', 'short');
      expect(find.text('The new password needs at least 8 characters.'),
          findsOneWidget);

      await fill(tester, 'random', 'longer-one', 'longer-two');
      expect(find.text('The new passwords do not match.'), findsOneWidget);

      await fill(tester, 'random12', 'random12', 'random12');
      expect(find.text('The new password is the same as the current one.'),
          findsOneWidget);

      await fill(tester, '', 'longer-one', 'longer-one');
      expect(find.text('Enter your current password.'), findsOneWidget);

      expect(asked, 0);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('sends both passwords and says when it worked',
        (tester) async {
      phoneScreen(tester);
      final sent = <String>[];
      await tester.pumpWidget(profile(kuchingWorker,
          onChangePassword: (current, next) async =>
              sent.addAll([current, next])));
      await tester.pumpAndSettle();
      await open(tester);

      await fill(tester, 'random', 'new-password', 'new-password');

      expect(sent, ['random', 'new-password']);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
          find.text('Password changed. Use the new one next time you sign in.'),
          findsOneWidget);
    });

    testWidgets("shows the server's reason and stays open", (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(profile(kuchingWorker,
          onChangePassword: (_, _) async => throw const ApiException(
              ApiErrorKind.rejected, 'Current password is incorrect')));
      await tester.pumpAndSettle();
      await open(tester);

      await fill(tester, 'wrong', 'new-password', 'new-password');

      expect(find.text('Current password is incorrect'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('is off while the session is expired', (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(profile(kuchingWorker, sessionExpired: true));
      await tester.pumpAndSettle();

      expect(find.text('Session expired'), findsOneWidget);
      expect(find.text('Signed in'), findsNothing);
      expect(tester.widget<ListTile>(tile('Change password')).enabled, isFalse);
      await tester.tap(find.text('Change password'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('Log out', () {
    /// The button is below the fold on a phone.
    Future<void> tapLogout(WidgetTester tester) async {
      final button = find.widgetWithText(OutlinedButton, 'Log out');
      await tester.scrollUntilVisible(button, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('asks first, and warns about reports not uploaded yet',
        (tester) async {
      phoneScreen(tester);
      final store = ActivityStore(storage: MemoryTextStorage());
      await store.save(activity('w1', submitted: true));
      var loggedOut = 0;
      await tester.pumpWidget(profile(kuchingWorker,
          store: store, onLogout: () async => loggedOut++));
      await tester.pumpAndSettle();

      await tapLogout(tester);
      expect(find.textContaining('1 report is still waiting to upload'),
          findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(loggedOut, 0);

      await tapLogout(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pumpAndSettle();
      expect(loggedOut, 1);
    });

    testWidgets('with nothing waiting, says the drafts stay', (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(profile(kuchingWorker));
      await tester.pumpAndSettle();

      await tapLogout(tester);
      expect(find.textContaining('Your drafts stay on this phone'),
          findsOneWidget);
      expect(find.textContaining('waiting to upload'), findsNothing);
    });
  });

  group('Pull to refresh', () {
    testWidgets('asks the server for the account', (tester) async {
      phoneScreen(tester);
      var asked = 0;
      await tester.pumpWidget(
          profile(kuchingWorker, onRefresh: () async => asked++));
      await tester.pumpAndSettle();

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('offline keeps the saved details and says why',
        (tester) async {
      phoneScreen(tester);
      await tester.pumpWidget(profile(kuchingWorker,
          onRefresh: () async => throw const ApiException(
              ApiErrorKind.network, "Can't reach the server.")));
      await tester.pumpAndSettle();

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(
          find.text("Showing the details saved on this phone. Can't reach "
              'the server.'),
          findsOneWidget);
      expect(find.text('Kuching (101)'), findsOneWidget);
    });
  });
}
