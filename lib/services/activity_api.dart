import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/activity.dart';
import '../utils/format.dart';
import 'api_client.dart';

export 'api_client.dart' show ApiErrorKind, ApiException;

/// What the server answered to a submitted activity.
class UploadResult {
  const UploadResult({
    required this.sn,
    required this.receivedAt,
    required this.alreadyReceived,
  });

  /// The serial number the server gave the activity.
  final int sn;
  final DateTime receivedAt;

  /// The server had it already from an earlier try.
  final bool alreadyReceived;
}

/// Sends submitted activities to the PRIMS backend
/// (POST /api/daily-work-reports).
class ActivityApi {
  ActivityApi({
    required ApiConfig config,
    http.Client? client,
    // Up to 20 photos on a slow site connection.
    Duration timeout = const Duration(minutes: 5),
  }) : _api = ApiClient(config: config, client: client, timeout: timeout);

  final ApiClient _api;

  /// Sends [activity] with its photos. [photoFile] gives the file of a photo
  /// name; photos whose file is gone are left out. Throws [ApiException].
  Future<UploadResult> submit(
    String token,
    Activity activity,
    File Function(String name) photoFile,
  ) async {
    final files = <String, File>{
      for (final name in activity.allPhotos)
        if (photoFile(name).existsSync()) name: photoFile(name),
    };
    final json = await _api.send(
      '/api/daily-work-reports',
      (url) async {
        final request = http.MultipartRequest('POST', url)
          ..headers.addAll({
            'Authorization': 'Bearer $token',
            'Accept': 'application/json',
          })
          ..fields['report'] =
              jsonEncode(uploadJson(activity, photos: files.keys.toSet()));
        for (final MapEntry(key: name, value: file) in files.entries) {
          request.files.add(
              await http.MultipartFile.fromPath('photos', file.path, filename: name));
        }
        return http.Response.fromStream(await _api.httpClient.send(request));
      },
    );
    final report = json['report'];
    final sn = report is Map<String, dynamic> ? report['sn'] : null;
    final receivedAt = report is Map<String, dynamic>
        ? DateTime.tryParse('${report['receivedAt']}')
        : null;
    if (sn is! int || receivedAt == null) {
      throw const ApiException(
          ApiErrorKind.server, 'Unexpected reply from the server.');
    }
    return UploadResult(
      sn: sn,
      receivedAt: receivedAt,
      alreadyReceived: json['alreadyReceived'] == true,
    );
  }
}

/// The "report" field the server expects. Times are Malaysia time. Only the
/// photo names in [photos] are listed (the ones whose file is sent).
Map<String, dynamic> uploadJson(Activity a, {required Set<String> photos}) {
  final location = a.location;
  return {
    'clientId': a.id,
    'date': isoDay(a.date),
    'package': a.package,
    'rmuCode': a.rmuCode,
    'rmuName': a.rmuName,
    'division': a.division,
    'crewName': a.crewName.trim(),
    'generalRemarks': a.generalRemarks.trim(),
    'accomplishments': [for (final r in a.accomplishments) r.toJson()],
    'labour': [for (final r in a.labour) r.toJson()],
    'equipment': [for (final r in a.equipment) r.toJson()],
    'material': [for (final r in a.material) r.toJson()],
    'beforePhotos': [for (final n in a.beforePhotos) if (photos.contains(n)) n],
    'afterPhotos': [for (final n in a.afterPhotos) if (photos.contains(n)) n],
    'location': location == null
        ? null
        : {
            'lat': location.lat,
            'lng': location.lng,
            'accuracy': location.accuracy,
            'source': location.source.name,
            'capturedAt': toMalaysiaIso(location.capturedAt),
          },
    'createdAt': toMalaysiaIso(a.createdAt),
    'updatedAt': toMalaysiaIso(a.updatedAt),
    'submittedAt': toMalaysiaIso(a.submittedAt ?? a.updatedAt),
  };
}
