import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/app_user.dart';

enum ApiErrorKind {
  /// 401: wrong email/password, or the token is invalid or expired.
  unauthorized,

  /// 429: too many login attempts.
  tooManyAttempts,

  /// No answer: offline, server down, wrong address or timeout.
  network,

  /// Any other error reply from the server.
  server,

  /// The app was built without a usable API_BASE_URL.
  config,
}

class ApiException implements Exception {
  const ApiException(this.kind, this.message);

  final ApiErrorKind kind;

  /// Text to show to the user. The server's "detail" when it sent one.
  final String message;

  @override
  String toString() => message;
}

class LoginResult {
  const LoginResult({required this.token, required this.user});
  final String token;
  final AppUser user;
}

/// Calls the web system's auth API (PRIMS backend, /api/auth).
class AuthApi {
  AuthApi({
    required this.config,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  final ApiConfig config;
  final Duration timeout;
  final http.Client _client;

  /// Always asks for the 30-day token, so the app keeps working offline.
  Future<LoginResult> login(String email, String password) async {
    final json = await _send(
      (url) => _client.post(
        url,
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(
            {'email': email, 'password': password, 'remember': true}),
      ),
      '/api/auth/login',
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
    final json = await _send(
      (url) => _client.get(url, headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      }),
      '/api/auth/me',
    );
    final user = json['user'];
    if (user is! Map<String, dynamic>) {
      throw const ApiException(
          ApiErrorKind.server, 'Unexpected reply from the server.');
    }
    return AppUser.fromJson(user);
  }

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function(Uri url) request,
    String path,
  ) async {
    final configError = config.error;
    if (configError != null) {
      throw ApiException(ApiErrorKind.config, configError);
    }

    final http.Response res;
    try {
      res = await request(config.endpoint(path)).timeout(timeout);
    } on TimeoutException {
      throw ApiException(
        ApiErrorKind.network,
        'The server did not answer in time${_where()}. '
        'Check your internet connection and try again.',
      );
    } on http.ClientException {
      throw _unreachable();
    } on IOException {
      throw _unreachable();
    }

    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } on FormatException {
      // Not JSON, e.g. an HTML error page from a proxy.
    }

    final ok = res.statusCode >= 200 && res.statusCode < 300;
    if (ok && body != null) return body;

    final detail = body?['detail'];
    final message = detail is String && detail.isNotEmpty ? detail : null;
    throw switch (res.statusCode) {
      401 => ApiException(ApiErrorKind.unauthorized,
          message ?? 'Wrong email or password.'),
      429 => ApiException(ApiErrorKind.tooManyAttempts,
          message ?? 'Too many attempts. Please wait and try again.'),
      _ when ok => const ApiException(
          ApiErrorKind.server, 'Unexpected reply from the server.'),
      _ => ApiException(ApiErrorKind.server,
          message ?? 'Server error (${res.statusCode}). Try again later.'),
    };
  }

  ApiException _unreachable() => ApiException(
        ApiErrorKind.network,
        "Can't reach the server${_where()}. "
        'Check your internet connection and try again.',
      );

  /// The server address is shown in debug builds only, to help setup.
  String _where() => kDebugMode ? ' at ${config.baseUri}' : '';
}
