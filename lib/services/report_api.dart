import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/report.dart';
import '../utils/format.dart';
import 'api_client.dart';

/// The server's answer to an upload.
class UploadReceipt {
  const UploadReceipt({
    required this.serverId,
    required this.receivedAt,
    required this.alreadyReceived,
  });

  final int serverId;
  final DateTime receivedAt;

  /// True when the server already had this report from an earlier upload.
  final bool alreadyReceived;
}

/// Sends submitted reports to the PRIMS backend.
class ReportApi {
  ReportApi(this._api);

  static const path = '/api/daily-work-reports';

  final ApiClient _api;

  /// Uploads [report] with its photos. Safe to repeat: the server keeps the
  /// first copy and answers "already received".
  /// Throws [ApiException] with a message for the user.
  Future<UploadReceipt> submit(
    Report report, {
    required String token,
    required File Function(String name) photoFile,
  }) async {
    final photos = <(String, File)>[];
    var totalBytes = 0;
    for (final name in report.photos) {
      final file = photoFile(name);
      if (!await file.exists()) {
        throw ApiException(
          ApiErrorKind.rejected,
          'The photo "$name" is missing on this phone, '
          'so the report cannot be uploaded.',
        );
      }
      totalBytes += await file.length();
      photos.add((name, file));
    }

    final json = await _api.send(
      path,
      (url) async {
        final request = http.MultipartRequest('POST', url)
          ..headers['Authorization'] = 'Bearer $token'
          ..headers['Accept'] = 'application/json'
          ..fields['report'] = jsonEncode(uploadJson(report));
        for (final (name, file) in photos) {
          // The server matches each file to report.photos by this name.
          request.files.add(await http.MultipartFile.fromPath(
              'photos', file.path,
              filename: name));
        }
        return http.Response.fromStream(await _api.httpClient.send(request));
      },
      // Photos take a while on a slow connection: 1 minute plus about
      // 1 second per 20 KB.
      timeout: Duration(seconds: 60 + totalBytes ~/ 20000),
    );

    final saved = json['report'];
    final id = saved is Map<String, dynamic> ? saved['id'] : null;
    if (id is! num) {
      throw const ApiException(
          ApiErrorKind.server, 'Unexpected reply from the server.');
    }
    final receivedAt = saved['receivedAt'];
    return UploadReceipt(
      serverId: id.toInt(),
      receivedAt: (receivedAt is String ? DateTime.tryParse(receivedAt) : null) ??
          DateTime.now(),
      alreadyReceived: json['alreadyReceived'] == true,
    );
  }
}

/// The `report` field of the upload. Times are sent as Malaysia time (+08:00).
Map<String, dynamic> uploadJson(Report report) {
  final location = report.location;
  return {
    'clientId': report.id,
    'title': report.title,
    'description': report.description,
    'photos': report.photos,
    'location': location == null
        ? null
        : {
            'lat': location.lat,
            'lng': location.lng,
            'accuracy': location.accuracy,
            'capturedAt': toMalaysiaIso(location.capturedAt),
            'source': location.source.name,
          },
    'updatedAt': toMalaysiaIso(report.updatedAt),
    'submittedAt': toMalaysiaIso(report.submittedTime),
  };
}
