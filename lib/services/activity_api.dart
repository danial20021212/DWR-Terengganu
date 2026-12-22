import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/activity.dart';
import '../models/site_location.dart';
import '../utils/format.dart';
import 'api_client.dart';

export 'api_client.dart' show ApiErrorKind, ApiException;

/// What the server answered to a submitted activity.
class UploadResult {
  const UploadResult({
    required this.sn,
    required this.receivedAt,
    required this.alreadyReceived,
    this.status,
  });

  /// The serial number the server gave the activity.
  final int sn;
  final DateTime receivedAt;

  /// The approval status, e.g. "0/3 pending". Null if the server sent none.
  final String? status;

  /// The server had it already from an earlier try.
  final bool alreadyReceived;
}

/// One of the user's reports on the server, as listed.
class ServerReportSummary {
  const ServerReportSummary({
    required this.id,
    required this.clientId,
    this.status,
  });

  /// The server id (the SN).
  final int id;

  /// The activity id made on the phone.
  final String clientId;

  /// The approval status, e.g. "1/3 pending". Null if the server sent none.
  final String? status;
}

/// Sends submitted activities to the PRIMS backend and reads them back
/// (/api/daily-work-reports).
class ActivityApi {
  ActivityApi({
    required ApiConfig config,
    http.Client? client,
    // Up to 20 photos on a slow site connection.
    Duration timeout = const Duration(minutes: 5),
  }) : _api = ApiClient(config: config, client: client, timeout: timeout);

  final ApiClient _api;
  static const _readTimeout = Duration(seconds: 30);
  static const _pageSize = 200;

  Map<String, String> _headers(String token) =>
      {'Authorization': 'Bearer $token', 'Accept': 'application/json'};

  /// Every report this user submitted, newest first. Throws [ApiException].
  Future<List<ServerReportSummary>> listMine(String token) async {
    final found = <ServerReportSummary>[];
    while (true) {
      final json = await _api.send(
        '/api/daily-work-reports',
        (url) => _api.httpClient.get(
          url.replace(queryParameters: {
            'mine': 'true',
            'limit': '$_pageSize',
            'offset': '${found.length}',
          }),
          headers: _headers(token),
        ),
        timeout: _readTimeout,
      );
      final reports = json['reports'];
      final total = json['total'];
      if (reports is! List || total is! int) throw _unexpected;
      for (final r in reports) {
        if (r is! Map<String, dynamic>) throw _unexpected;
        final id = r['id'];
        final clientId = r['clientId'];
        if (id is! int || clientId is! String) throw _unexpected;
        final status = r['status'];
        found.add(ServerReportSummary(
          id: id,
          clientId: clientId,
          status: status is String ? status : null,
        ));
      }
      if (reports.isEmpty || found.length >= total) return found;
    }
  }

  /// One report in full, as the server sends it. Throws [ApiException].
  Future<Map<String, dynamic>> getReport(String token, int id) async {
    final json = await _api.send(
      '/api/daily-work-reports/$id',
      (url) => _api.httpClient.get(url, headers: _headers(token)),
      timeout: _readTimeout,
    );
    final report = json['report'];
    if (report is! Map<String, dynamic>) throw _unexpected;
    return report;
  }

  /// A photo file, from its url in the report (/api/...). Throws
  /// [ApiException].
  Future<Uint8List> downloadPhoto(String token, String path) async {
    final configError = _api.config.error;
    if (configError != null) {
      throw ApiException(ApiErrorKind.config, configError);
    }
    final http.Response res;
    try {
      res = await _api.httpClient
          .get(_api.config.endpoint(path),
              headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(minutes: 2));
    } on TimeoutException {
      throw const ApiException(ApiErrorKind.network,
          'A photo took too long to download. Try again later.');
    } on http.ClientException {
      throw _photoUnreachable;
    } on IOException {
      throw _photoUnreachable;
    }
    if (res.statusCode == 200) return res.bodyBytes;
    throw switch (res.statusCode) {
      401 => const ApiException(ApiErrorKind.unauthorized,
          'Session expired, please sign in again.', statusCode: 401),
      >= 400 && < 500 => ApiException(ApiErrorKind.rejected,
          'A photo could not be downloaded (${res.statusCode}).',
          statusCode: res.statusCode),
      _ => ApiException(ApiErrorKind.server,
          'Server error (${res.statusCode}). Try again later.',
          statusCode: res.statusCode),
    };
  }

  static const _unexpected =
      ApiException(ApiErrorKind.server, 'Unexpected reply from the server.');
  static const _photoUnreachable = ApiException(ApiErrorKind.network,
      "Can't reach the server to download a photo. Try again later.");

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
    final status = report is Map<String, dynamic> ? report['status'] : null;
    return UploadResult(
      sn: sn,
      receivedAt: receivedAt,
      alreadyReceived: json['alreadyReceived'] == true,
      status: status is String ? status : null,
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

/// The phone's copy of a report read from the server (see
/// [ActivityApi.getReport]), for a phone that doesn't have it, e.g. after
/// the app was reinstalled. [beforePhotos] and [afterPhotos] are the names
/// of its downloaded photos. Throws [FormatException] when a field is wrong.
Activity activityFromServer(
  Map<String, dynamic> json, {
  required int userId,
  required List<String> beforePhotos,
  required List<String> afterPhotos,
}) {
  T field<T>(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is T) return value;
    throw FormatException('The report has no valid "$key".');
  }

  DateTime time(Map<String, dynamic> map, String key) {
    final value = DateTime.tryParse(field<String>(map, key));
    if (value == null) throw FormatException('The report has no valid "$key".');
    return value;
  }

  double? number(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value == null) return null;
    if (value is num) return value.toDouble();
    throw FormatException('The report has no valid "$key".');
  }

  List<Map<String, dynamic>> rows(String key) => [
        for (final row in field<List>(json, key))
          if (row is Map<String, dynamic>) row
      ];

  List<ResourceRow> resources(String key) => [
        for (final r in rows(key))
          ResourceRow(
            id: '${r['id']}',
            code: field<String>(r, 'code'),
            description: r['description'] as String? ?? '',
            quantity: number(r, 'quantity') ?? 0,
            unit: r['unit'] as String? ?? '',
            remarks: r['remarks'] as String? ?? '',
          ),
      ];

  final date = parseIsoDay(field<String>(json, 'date'));
  if (date == null) throw const FormatException('The report has no valid "date".');
  final location = field<Map<String, dynamic>>(json, 'location');
  final submittedAt = time(json, 'submittedAt');

  return Activity(
    id: field<String>(json, 'clientId'),
    userId: userId,
    createdAt: time(json, 'createdAt'),
    updatedAt: time(json, 'updatedAt'),
    date: date,
    rmuCode: field<String>(json, 'rmuCode'),
    rmuName: field<String>(json, 'rmuName'),
    division: json['division'] as String? ?? '',
    package: field<int>(json, 'package'),
    crewName: field<String>(json, 'crewName'),
    sn: field<int>(json, 'sn'),
    accomplishments: [
      for (final r in rows('accomplishments'))
        AccomplishmentRow(
          id: '${r['id']}',
          activityCode: field<String>(r, 'activityCode'),
          activityDescription: r['activityDescription'] as String? ?? '',
          routeNo: r['routeNo'] as String? ?? '',
          chainageFrom: r['chainageFrom'] as String? ?? '',
          chainageTo: r['chainageTo'] as String? ?? '',
          siteRef: r['siteRef'] as String? ?? '',
          arrive: r['arrive'] as String? ?? '',
          depart: r['depart'] as String? ?? '',
          length: number(r, 'length'),
          width: number(r, 'width'),
          depth: number(r, 'depth'),
          productionValue: number(r, 'productionValue'),
          unit: r['unit'] as String? ?? '',
          remarks: r['remarks'] as String? ?? '',
        ),
    ],
    labour: resources('labour'),
    equipment: resources('equipment'),
    material: resources('material'),
    generalRemarks: json['generalRemarks'] as String? ?? '',
    beforePhotos: beforePhotos,
    afterPhotos: afterPhotos,
    location: SiteLocation(
      lat: field<num>(location, 'lat').toDouble(),
      lng: field<num>(location, 'lng').toDouble(),
      accuracy: number(location, 'accuracy'),
      capturedAt: time(location, 'capturedAt'),
      source: LocationSource.values.asNameMap()[location['source']] ??
          LocationSource.button,
    ),
    status: ActivityStatus.submitted,
    submittedAt: submittedAt,
    uploadedAt: DateTime.tryParse(json['receivedAt'] as String? ?? '') ??
        submittedAt,
    approvalStatus: json['status'] is String ? json['status'] as String : null,
  );
}
