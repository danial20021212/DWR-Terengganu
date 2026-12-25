import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/app_user.dart';
import 'api_client.dart';

export 'api_client.dart' show ApiErrorKind, ApiException;

/// Shown when the server refused the saved token for an account change.
const sessionExpiredForAccount =
    'Your session has expired. Log out and sign in again first.';

class LoginResult {
  const LoginResult({required this.token, required this.user});
  final String token;
  final AppUser user;
}

/// Calls the web system's auth API (PRIMS backend, /api/auth).
class AuthApi {
  AuthApi({
    required ApiConfig config,
    http.Client? client,
    Duration timeout = const Duration(seconds: 15),
  }) : _api = ApiClient(config: config, client: client, timeout: timeout);

  final ApiClient _api;
  http.Client get _client => _api.httpClient;

  /// Always asks for the 30-day token, so the app keeps working offline.
  Future<LoginResult> login(String email, String password) async {
    final json = await _api.send(
      '/api/auth/login',
      (url) => _client.post(
        url,
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(
            {'email': email, 'password': password, 'remember': true}),
      ),
      unauthorizedMessage: 'Wrong email or password.',
      retryOnConnectionError: true,
    );
    final token = json['token'];
    final user = json['user'];
    if (token is! String || token.isEmpty || user is! Map<String, dynamic>) {
      throw const ApiException(
          ApiErrorKind.server, 'Unexpected reply from the server.');
    }
    return LoginResult(token: token, user: AppUser.fromJson(user));
  }

  /// Checks a token and returns the current user.
  Future<AppUser> me(String token) async {
    final json = await _api.send(
      '/api/auth/me',
      (url) => _client.get(url, headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      }),
      retryOnConnectionError: true,
    );
    final user = json['user'];
    if (user is! Map<String, dynamic>) {
      throw const ApiException(
          ApiErrorKind.server, 'Unexpected reply from the server.');
    }
    return AppUser.fromJson(user);
  }

  /// Changes the account's password. The token stays valid.
  ///
  /// A wrong current password or a too short new one is
  /// [ApiErrorKind.rejected], with the server's reason. Not retried after a
  /// dropped connection: the first try may have gone through, and the
  /// current password would then be wrong.
  Future<void> changePassword(
      String token, String currentPassword, String newPassword) async {
    await _api.send(
      '/api/auth/change-password',
      (url) => _client.post(
        url,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'currentPassword': currentPassword,
          'newPassword': newPassword,
        }),
      ),
      unauthorizedMessage: sessionExpiredForAccount,
    );
  }
}
