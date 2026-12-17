import 'dart:async';
import 'dart:convert';

import 'package:dwr_terengganu/config/api_config.dart';
import 'package:dwr_terengganu/screens/login_page.dart';
import 'package:dwr_terengganu/services/auth_api.dart';
import 'package:dwr_terengganu/services/auth_service.dart';
import 'package:dwr_terengganu/services/session_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AuthService _auth(MockClientHandler handler) => AuthService(
      api: AuthApi(
        config: ApiConfig.parse('http://10.0.0.2:4000', allowHttp: true),
        client: MockClient(handler),
      ),
      store: SessionStore(),
      onSignedIn: (_) async {},
    );

Future<void> _fillIn(WidgetTester tester) async {
  await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'), 'ali@jkr.gov.my');
  await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'), 'wrong-pass');
}

bool _passwordHidden(WidgetTester tester) => tester
    .widget<EditableText>(find.descendant(
        of: find.widgetWithText(TextFormField, 'Password'),
        matching: find.byType(EditableText)))
    .obscureText;

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('shows the server detail on a wrong login', (tester) async {
    final reply = Completer<http.Response>();
    await tester.pumpWidget(MaterialApp(
      home: LoginPage(auth: _auth((_) => reply.future)),
    ));

    await _fillIn(tester);
    await tester.tap(find.text('Sign In'));
    await tester.pump();

    // Loading state while waiting for the server.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Sign In'), findsNothing);

    reply.complete(http.Response(
        jsonEncode({
          'error': 'invalid_credentials',
          'detail': 'Invalid username or password'
        }),
        401));
    await tester.pumpAndSettle();

    expect(find.text('Invalid username or password'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });

  testWidgets('asks for empty fields without calling the server',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: LoginPage(auth: _auth((_) async {
        calls++;
        return http.Response('{}', 200);
      })),
    ));

    await tester.tap(find.text('Sign In'));
    await tester.pump();

    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('password can be shown and hidden', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LoginPage(auth: _auth((_) async => http.Response('{}', 200))),
    ));

    expect(_passwordHidden(tester), isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(_passwordHidden(tester), isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(_passwordHidden(tester), isTrue);
  });

  testWidgets('without a server address, sign-in is blocked', (tester) async {
    final config = ApiConfig.parse('', allowHttp: true);
    await tester.pumpWidget(MaterialApp(
      home: LoginPage(
        auth: _auth((_) async => http.Response('{}', 200)),
        configError: config.error,
      ),
    ));

    expect(find.textContaining('API_BASE_URL'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
  });
}
