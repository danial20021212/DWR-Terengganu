import 'package:flutter/foundation.dart';

/// The server address, given at build time, e.g.
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.10:4000
/// It is the server root, without /api.
const _rawApiBaseUrl = String.fromEnvironment('API_BASE_URL');

class ApiConfig {
  const ApiConfig._(this.baseUri, this.error);

  /// The server root without a trailing slash. Null when [error] is set.
  final Uri? baseUri;

  /// Why the address can't be used, or null when it is fine.
  final String? error;

  /// Plain HTTP is allowed in debug builds only (local development).
  static final ApiConfig current =
      parse(_rawApiBaseUrl, allowHttp: kDebugMode);

  static ApiConfig parse(String raw, {required bool allowHttp}) {
    final text = raw.trim();
    if (text.isEmpty) {
      return const ApiConfig._(
        null,
        'No server address is set. Build the app with '
        '--dart-define=API_BASE_URL=<server address>.',
      );
    }
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return ApiConfig._(null, 'API_BASE_URL is not a valid address: $text');
    }
    if (!allowHttp && uri.scheme != 'https') {
      return const ApiConfig._(
        null,
        'Profile and release builds must use an https:// server address.',
      );
    }
    return ApiConfig._(
      Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
        path: uri.path.replaceAll(RegExp(r'/+$'), ''),
      ),
      null,
    );
  }

  /// Full address of an API path such as /api/auth/login.
  Uri endpoint(String path) =>
      baseUri!.replace(path: '${baseUri!.path}$path');
}
