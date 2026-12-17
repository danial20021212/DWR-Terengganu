import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_user.dart';

class Session {
  const Session({required this.token, required this.user, this.expired = false});

  final String token;
  final AppUser user;

  /// The server rejected the token (401). The user keeps working offline but
  /// must sign in again before anything can be uploaded.
  final bool expired;
}

/// Keeps the token and user in the Keychain (iOS) / encrypted storage
/// (Android). The password is never stored.
class SessionStore {
  SessionStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              // Readable after the first unlock; not moved to other devices.
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  static const _tokenKey = 'auth_token';
  static const _userKey = 'auth_user';
  static const _expiredKey = 'auth_expired';
  static const _installedKey = 'app_installed';

  final FlutterSecureStorage _storage;

  Future<Session?> load() async {
    try {
      final token = await _storage.read(key: _tokenKey);
      final user = await _storage.read(key: _userKey);
      if (token == null || user == null) return null;
      return Session(
        token: token,
        user: AppUser.fromJson(jsonDecode(user) as Map<String, dynamic>),
        expired: await _storage.read(key: _expiredKey) == 'true',
      );
    } catch (e) {
      // Unreadable storage: treat as signed out.
      debugPrint('Could not read the saved session: $e');
      return null;
    }
  }

  Future<void> save(Session session) async {
    await _storage.write(key: _tokenKey, value: session.token);
    await _storage.write(key: _userKey, value: jsonEncode(session.user.toJson()));
    if (session.expired) {
      await _storage.write(key: _expiredKey, value: 'true');
    } else {
      await _storage.delete(key: _expiredKey);
    }
  }

  Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
    await _storage.delete(key: _expiredKey);
  }

  /// iOS keeps Keychain items after the app is deleted. Without this, a
  /// reinstalled app would start signed in as whoever used it before.
  Future<void> clearIfFreshInstall() async {
    final prefs = SharedPreferencesAsync();
    if (await prefs.getBool(_installedKey) == true) return;
    await clear();
    await prefs.setBool(_installedKey, true);
  }
}
