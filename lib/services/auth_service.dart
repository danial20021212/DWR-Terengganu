import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import 'auth_api.dart';
import 'session_store.dart';

/// Who is signed in. Works offline once signed in: the saved session is used
/// straight away and only checked with the server when it can be reached.
class AuthService extends ChangeNotifier {
  AuthService({
    required this._api,
    required this._store,
    required this.onSignedIn,
  });

  final AuthApi _api;
  final SessionStore _store;

  /// Runs after each successful sign-in, before the report page opens.
  final Future<void> Function(AppUser user) onSignedIn;

  static const _recheckAfter = Duration(minutes: 5);

  Session? _session;
  bool _checking = false;
  DateTime? _lastChecked;

  AppUser? get user => _session?.user;
  String? get token => _session?.token;
  bool get sessionExpired => _session?.expired ?? false;

  /// Called when the server refused [token] during an upload (401).
  /// The user stays signed in and keeps working offline. Ignored when that
  /// token is no longer the current one (signed out or in again meanwhile).
  Future<void> markSessionExpired(String token) async {
    final session = _session;
    if (session == null || session.expired || session.token != token) return;
    await _replace(
        Session(token: session.token, user: session.user, expired: true));
  }

  /// Reads the saved session from the device. No network needed.
  Future<void> load() async {
    _session = await _store.load();
  }

  /// Needs the server. Throws [ApiException] with a message for the user.
  Future<void> signIn(String email, String password) async {
    final result = await _api.login(email, password);
    await onSignedIn(result.user);
    final session = Session(token: result.token, user: result.user);
    await _store.save(session);
    _session = session;
    _lastChecked = DateTime.now();
    notifyListeners();
  }

  /// Removes the token. Reports on the device are not touched.
  Future<void> signOut() async {
    await _store.clear();
    _session = null;
    notifyListeners();
  }

  /// Checks the saved token with the server, in the background.
  ///
  /// Never signs the user out: a 401 only marks the session as expired, and
  /// network or server errors are ignored until the next check.
  Future<void> checkSession({bool force = false}) async {
    final session = _session;
    if (session == null || session.expired || _checking) return;
    final last = _lastChecked;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < _recheckAfter) {
      return;
    }

    _checking = true;
    try {
      final user = await _api.me(session.token);
      _lastChecked = DateTime.now();
      // Ignore the answer if the user signed out or in again meanwhile.
      if (!identical(_session, session)) return;
      await _replace(Session(token: session.token, user: user));
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.unauthorized && identical(_session, session)) {
        await _replace(
            Session(token: session.token, user: session.user, expired: true));
      }
    } catch (e) {
      debugPrint('Session check failed: $e');
    } finally {
      _checking = false;
    }
  }

  Future<void> _replace(Session session) async {
    await _store.save(session);
    _session = session;
    notifyListeners();
  }
}
