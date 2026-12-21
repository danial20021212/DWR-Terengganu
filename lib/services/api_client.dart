import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

enum ApiErrorKind {
  /// 401: wrong email/password, or the token is invalid or expired.
  unauthorized,

  /// 429: too many attempts.
  tooManyAttempts,

  /// No answer: offline, server down, wrong address or timeout.
  network,

  /// The server refused this request (other 4xx). Sending the same data again
  /// will not help.
  rejected,

  /// A server error (5xx) or an unexpected reply. Trying later may help.
  server,

  /// The app was built without a usable API_BASE_URL.
  config,
}

class ApiException implements Exception {
  const ApiException(this.kind, this.message, {this.statusCode});

  final ApiErrorKind kind;

  /// Text to show to the user. The server's "detail" when it sent one.
  final String message;

  /// The HTTP status, when the server answered.
  final int? statusCode;

  @override
  String toString() => message;
}

/// Sends requests to the PRIMS backend and turns failures into
/// [ApiException]s with a message for the user. Errors from the server are
/// JSON `{ error, detail }`.
class ApiClient {
  ApiClient({
    required this.config,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : httpClient = client ?? http.Client();

  final ApiConfig config;
  final Duration timeout;
  final http.Client httpClient;

  /// Runs [request] against [path] and returns the JSON reply.
  ///
  /// With [retryOnConnectionError], a request that could not be sent (dropped
  /// or refused connection) is tried once more on a new connection. Only for
  /// requests that are safe to repeat.
  Future<Map<String, dynamic>> send(
    String path,
    Future<http.Response> Function(Uri url) request, {
    Duration? timeout,
    String unauthorizedMessage = 'Session expired, please sign in again.',
    bool retryOnConnectionError = false,
  }) async {
    final configError = config.error;
    if (configError != null) {
      throw ApiException(ApiErrorKind.config, configError);
    }

    final url = config.endpoint(path);
    final http.Response res;
    try {
      res = await _attempt(url, request, timeout ?? this.timeout,
          retry: retryOnConnectionError);
    } on TimeoutException {
      throw ApiException(
        ApiErrorKind.network,
        'The server did not answer in time${_where()}. '
        'Check your internet connection and try again.',
      );
    } on http.ClientException catch (e) {
      debugPrint('Request to $url failed: $e');
      throw _unreachable();
    } on IOException catch (e) {
      debugPrint('Request to $url failed: $e');
      throw _unreachable();
    }

    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } on FormatException {
      // Not JSON, e.g. an HTML error page from a proxy.
    }

    final status = res.statusCode;
    final ok = status >= 200 && status < 300;
    if (ok && body != null) return body;

    final detail = body?['detail'];
    final message = detail is String && detail.isNotEmpty ? detail : null;
    throw switch (status) {
      401 => ApiException(ApiErrorKind.unauthorized,
          message ?? unauthorizedMessage, statusCode: status),
      429 => ApiException(ApiErrorKind.tooManyAttempts,
          message ?? 'Too many attempts. Please wait and try again.',
          statusCode: status),
      _ when ok => ApiException(
          ApiErrorKind.server, 'Unexpected reply from the server.',
          statusCode: status),
      // 408 (timeout) is worth trying again later, like a server error.
      >= 400 && < 500 when status != 408 => ApiException(
          ApiErrorKind.rejected,
          message ?? 'The server refused the request ($status).',
          statusCode: status),
      _ => ApiException(ApiErrorKind.server,
          message ?? 'Server error ($status). Try again later.',
          statusCode: status),
    };
  }

  Future<http.Response> _attempt(
    Uri url,
    Future<http.Response> Function(Uri url) request,
    Duration timeout, {
    required bool retry,
  }) async {
    try {
      return await request(url).timeout(timeout);
    } on Exception catch (e) {
      if (!retry || (e is! http.ClientException && e is! IOException)) {
        rethrow;
      }
      debugPrint('Request to $url failed, trying again: $e');
      return await request(url).timeout(timeout);
    }
  }

  ApiException _unreachable() => ApiException(
        ApiErrorKind.network,
        "Can't reach the server${_where()}. "
        'Check your internet connection and try again.',
      );

  /// The server address is shown in debug builds only, to help setup.
  String _where() => kDebugMode ? ' at ${config.baseUri}' : '';
}
