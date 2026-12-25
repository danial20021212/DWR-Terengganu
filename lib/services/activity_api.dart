import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../data/reference_data.dart';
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

/// A report in the Package tab's list: its main details, without the rows.
/// It may be anyone's in the user's package.
class ReportSummary {
  const ReportSummary({
    required this.id,
    required this.date,
    required this.package,
    required this.rmuCode,
    required this.rmuName,
    required this.crewName,
    required this.submittedById,
    required this.submittedByName,
    required this.activities,
    required this.photoCount,
    required this.labourCount,
    this.status,
    this.submittedAt,
    this.json = const {},
  });

  /// The server id, which is also the SN.
  final int id;
  final DateTime date;
  final int package;
  final String rmuCode;
  final String rmuName;
  final String crewName;
  final int? submittedById;
  final String submittedByName;

  /// The activities done, each once, e.g. "3018 - Shallow Patching".
  final List<String> activities;
  final int photoCount;
  final int labourCount;

  /// e.g. "1/3 pending". Null if the server sent none.
  final String? status;
  final DateTime? submittedAt;

  /// As the server sent it, to save on the phone and read back with
  /// [ReportSummary.fromJson].
  final Map<String, dynamic> json;

  /// How many steps of [approvalLine] have approved.
  int get approvalsDone {
    final done = int.tryParse(status?.split('/').first.trim() ?? '');
    return (done ?? 0).clamp(0, approvalLine.length);
  }

  bool get isCompleted => approvalsDone == approvalLine.length;

  /// e.g. "2/3 pending" or "3/3 completed".
  String get statusLabel {
    final steps = approvalLine.length;
    return isCompleted ? '$steps/$steps completed' : '$approvalsDone/$steps pending';
  }

  /// Throws [FormatException] when a field the list needs is wrong.
  factory ReportSummary.fromJson(Map<String, dynamic> json) {
    T field<T>(String key) {
      final value = json[key];
      if (value is T) return value;
      throw FormatException('A report in the list has no valid "$key".');
    }

    final date = parseIsoDay(field<String>('date'));
    if (date == null) {
      throw const FormatException('A report in the list has no valid "date".');
    }
    final by = json['submittedBy'];
    final counts = json['counts'];
    int count(String key) =>
        counts is Map && counts[key] is int ? counts[key] as int : 0;
    final activities = json['activities'];
    return ReportSummary(
      id: field<int>('id'),
      date: date,
      package: field<int>('package'),
      rmuCode: field<String>('rmuCode'),
      rmuName: field<String>('rmuName'),
      crewName: field<String>('crewName'),
      submittedById: by is Map && by['id'] is int ? by['id'] as int : null,
      submittedByName:
          by is Map && by['username'] is String ? by['username'] as String : '',
      activities: [
        for (final a in activities is List ? activities : const [])
          if (a is Map && a['code'] is String)
            (a['description'] as String? ?? '').isEmpty
                ? a['code'] as String
                : '${a['code']} - ${a['description']}',
      ],
      photoCount: count('photos'),
      labourCount: count('labour'),
      status: json['status'] is String ? json['status'] as String : null,
      submittedAt: DateTime.tryParse(json['submittedAt'] as String? ?? ''),
      json: json,
    );
  }
}

/// One page of [ActivityApi.listReports].
class ReportPage {
  const ReportPage({required this.total, required this.reports});

  /// How many reports match, over all pages.
  final int total;
  final List<ReportSummary> reports;
}

/// A package and RMU that has reports the user may see, for the RMU filter.
class RmuOption {
  const RmuOption({
    required this.package,
    required this.rmuCode,
    required this.rmuName,
  });

  final int package;
  final String rmuCode;
  final String rmuName;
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

  /// The reports the user may see, newest day first: their own and every
  /// report of their package (an admin's: every package). Optional filters:
  /// one RMU, reports done on or after [from], and [search] for a crew name
  /// or SN. Throws [ApiException].
  Future<ReportPage> listReports(
    String token, {
    int? package,
    String? rmuCode,
    DateTime? from,
    String? search,
    int offset = 0,
    int limit = 30,
  }) async {
    final json = await _api.send(
      '/api/daily-work-reports',
      (url) => _api.httpClient.get(
        url.replace(queryParameters: {
          'sort': 'date:desc',
          'limit': '$limit',
          'offset': '$offset',
          if (package != null) 'package': '$package',
          'rmuCode': ?rmuCode,
          if (from != null) 'from': isoDay(from),
          if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
        }),
        headers: _headers(token),
      ),
      timeout: _readTimeout,
    );
    final reports = json['reports'];
    final total = json['total'];
    if (reports is! List || total is! int) throw _unexpected;
    final found = <ReportSummary>[];
    for (final r in reports) {
      if (r is! Map<String, dynamic>) throw _unexpected;
      try {
        found.add(ReportSummary.fromJson(r));
      } on FormatException {
        throw _unexpected;
      }
    }
    return ReportPage(total: total, reports: found);
  }

  /// Every package and RMU that has reports the user may see. Throws
  /// [ApiException].
  Future<List<RmuOption>> rmuOptions(String token) async {
    final json = await _api.send(
      '/api/daily-work-reports/filter-options',
      (url) => _api.httpClient.get(url, headers: _headers(token)),
      timeout: _readTimeout,
    );
    final options = json['options'];
    if (options is! List) throw _unexpected;
    final found = <RmuOption>[];
    final seen = <String>{};
    for (final o in options) {
      // One per package and RMU: the server lists each division too.
      if (o is! Map<String, dynamic>) continue;
      final package = o['package'];
      final code = o['rmuCode'];
      final name = o['rmuName'];
      if (package is! int || code is! String || name is! String) continue;
      if (seen.add('$package/$code')) {
        found.add(RmuOption(package: package, rmuCode: code, rmuName: name));
      }
    }
    return found;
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
