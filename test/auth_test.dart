import 'dart:async';
import 'dart:convert';

import 'package:dwr_terengganu/config/api_config.dart';
import 'package:dwr_terengganu/models/app_user.dart';
import 'package:dwr_terengganu/services/auth_api.dart';
import 'package:dwr_terengganu/services/auth_service.dart';
import 'package:dwr_terengganu/services/session_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _config =
    ApiConfig.parse('http://192.168.1.10:4000/', allowHttp: true);

const _userJson = {
  'id': 7,
  'email': 'ali@jkr.gov.my',
  'username': 'ali',
  'name': 'ali',
  'userLevel': 'User',
};

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

AuthApi _api(MockClientHandler handler,
        {Duration timeout = const Duration(seconds: 15)}) =>
    AuthApi(config: _config, client: MockClient(handler), timeout: timeout);

Future<ApiException> _loginError(AuthApi api) async {
  try {
    await api.login('ali@jkr.gov.my', 'secret');
  } on ApiException catch (e) {
    return e;
  }
  fail('login should have thrown');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ApiConfig', () {
    test('accepts http in debug and strips trailing slash', () {
      final c = ApiConfig.parse('http://192.168.1.10:4000/', allowHttp: true);
      expect(c.error, isNull);
      expect(c.endpoint('/api/auth/login').toString(),
          'http://192.168.1.10:4000/api/auth/login');
    });

    test('refuses plain http outside debug builds', () {
      expect(ApiConfig.parse('http://192.168.1.10:4000', allowHttp: false).error,
          isNotNull);
      expect(ApiConfig.parse('https://prims.example.my', allowHttp: false).error,
          isNull);
    });

    test('reports a missing or bad address', () {
      expect(ApiConfig.parse('', allowHttp: true).error, isNotNull);
      expect(ApiConfig.parse('192.168.1.10:4000', allowHttp: true).error,
          isNotNull);
    });
  });

  group('AuthApi', () {
    test('login sends remember: true and reads token and user', () async {
      late Map<String, dynamic> sent;
      final api = _api((req) async {
        expect(req.url.toString(), 'http://192.168.1.10:4000/api/auth/login');
        expect(req.headers['Content-Type'], startsWith('application/json'));
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return _json({'token': 'abc', 'user': _userJson}, 200);
      });

      final result = await api.login('ali@jkr.gov.my', 'secret');

      expect(sent, {
        'email': 'ali@jkr.gov.my',
        'password': 'secret',
        'remember': true,
      });
      expect(result.token, 'abc');
      expect(result.user.id, 7);
      expect(result.user.name, 'ali');
    });

    test('401 shows the server detail', () async {
      final e = await _loginError(_api((_) async => _json(
          {'error': 'invalid_credentials',
           'detail': 'Invalid username or password'}, 401)));
      expect(e.kind, ApiErrorKind.unauthorized);
      expect(e.message, 'Invalid username or password');
    });

    test('429 is too many attempts, with the server detail', () async {
      final e = await _loginError(_api((_) async => _json({
            'error': 'too_many_attempts',
            'detail': 'Too many login attempts. Try again in 15 minutes.'
          }, 429)));
      expect(e.kind, ApiErrorKind.tooManyAttempts);
      expect(e.message, contains('15 minutes'));
    });

    test('server unreachable is a network error', () async {
      final e = await _loginError(
          _api((_) async => throw http.ClientException('Connection refused')));
      expect(e.kind, ApiErrorKind.network);
      expect(e.message, contains("Can't reach the server"));
    });

    test('no answer in time is a network error', () async {
      final e = await _loginError(_api(
        (_) => Completer<http.Response>().future,
        timeout: const Duration(milliseconds: 50),
      ));
      expect(e.kind, ApiErrorKind.network);
      expect(e.message, contains('did not answer in time'));
    });

    test('a non-JSON error page still gives a message', () async {
      final e = await _loginError(
          _api((_) async => http.Response('<html>Bad Gateway</html>', 502)));
      expect(e.kind, ApiErrorKind.server);
      expect(e.message, contains('502'));
    });

    test('me sends the bearer token', () async {
      final api = _api((req) async {
        expect(req.url.path, '/api/auth/me');
        expect(req.headers['Authorization'], 'Bearer abc');
        return _json({'user': _userJson}, 200);
      });
      expect((await api.me('abc')).email, 'ali@jkr.gov.my');
    });
  });

  group('AuthService', () {
    late List<AppUser> signedIn;

    AuthService service(MockClientHandler handler) => AuthService(
          api: _api(handler),
          store: SessionStore(),
          onSignedIn: (user) async => signedIn.add(user),
        );

    Future<void> saveSession({bool expired = false}) => SessionStore().save(
          Session(
            token: 'abc',
            user: AppUser.fromJson(_userJson),
            expired: expired,
          ),
        );

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      signedIn = [];
    });

    test('sign-in saves token and user, never the password', () async {
      final auth = service(
          (_) async => _json({'token': 'abc', 'user': _userJson}, 200));

      await auth.signIn('ali@jkr.gov.my', 'secret-password');

      expect(auth.user!.id, 7);
      expect(signedIn.single.id, 7);
      final stored = await const FlutterSecureStorage().readAll();
      expect(stored['auth_token'], 'abc');
      expect(stored.values.join(), isNot(contains('secret-password')));
    });

    test('a saved session opens without the network', () async {
      await saveSession();
      final auth = service((_) async => throw http.ClientException('offline'));
      await auth.load();
      expect(auth.user!.name, 'ali');
      expect(auth.sessionExpired, isFalse);
    });

    test('network errors during the check keep the user signed in', () async {
      await saveSession();
      final auth = service((_) async => throw http.ClientException('offline'));
      await auth.load();
      await auth.checkSession(force: true);
      expect(auth.user, isNotNull);
      expect(auth.sessionExpired, isFalse);
    });

    test('401 during the check marks expired but does not sign out',
        () async {
      await saveSession();
      final auth = service((_) async => _json({
            'error': 'unauthorized',
            'detail': 'Session expired, please sign in again'
          }, 401));
      await auth.load();
      await auth.checkSession(force: true);
      expect(auth.user, isNotNull);
      expect(auth.sessionExpired, isTrue);

      // Still expired after a restart, even offline.
      final again = service((_) async => throw http.ClientException('offline'));
      await again.load();
      expect(again.sessionExpired, isTrue);
    });

    test('signing in again clears the expired flag', () async {
      await saveSession(expired: true);
      final auth = service(
          (_) async => _json({'token': 'new', 'user': _userJson}, 200));
      await auth.load();
      await auth.signIn('ali@jkr.gov.my', 'secret');
      expect(auth.sessionExpired, isFalse);
    });

    test('sign-out removes the token', () async {
      await saveSession();
      final auth = service((_) async => throw http.ClientException('offline'));
      await auth.load();
      await auth.signOut();
      expect(auth.user, isNull);
      expect(await const FlutterSecureStorage().read(key: 'auth_token'), isNull);
    });
  });
}
