/// Data classes for a site report. Everything is stored as JSON on the device.
/// Times are stored in UTC (ending in Z); older saves without a zone are read
/// as the phone's local time.
library;

// Limits of the PRIMS server (POST /api/daily-work-reports).
const maxPhotosPerReport = 20;
const maxTitleLength = 500;
const maxDescriptionLength = 5000;

/// Where a report's location came from.
enum LocationSource {
  photo('Photo'),
  button('Capture Location'),
  pin('Pinned on map');

  const LocationSource(this.label);
  final String label;
}

enum ReportStatus { draft, submitted }

/// The single location attached to a report.
class ReportLocation {
  const ReportLocation({
    required this.lat,
    required this.lng,
    required this.accuracy,
    required this.capturedAt,
    required this.source,
  });

  final double lat;
  final double lng;

  /// Accuracy in metres. Null for a pin placed by hand on the map.
  final double? accuracy;
  final DateTime capturedAt;
  final LocationSource source;

  Map<String, dynamic> toJson() => {
        'lat': lat,
        'lng': lng,
        'accuracy': accuracy,
        'capturedAt': capturedAt.toUtc().toIso8601String(),
        'source': source.name,
      };

  factory ReportLocation.fromJson(Map<String, dynamic> json) => ReportLocation(
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        accuracy: (json['accuracy'] as num?)?.toDouble(),
        capturedAt: DateTime.parse(json['capturedAt'] as String),
        source: LocationSource.values.byName(json['source'] as String),
      );
}

class Report {
  const Report({
    required this.id,
    required this.title,
    required this.description,
    required this.photos,
    required this.location,
    required this.status,
    required this.updatedAt,
    this.userId,
    this.submittedAt,
    this.serverId,
    this.uploadedAt,
    this.uploadError,
  });

  /// Made on the phone. Sent to the server as `clientId`.
  final String id;
  final String title;
  final String description;

  /// Photo file names only (not full paths). The files live in the app
  /// documents folder, whose full path can change on iOS after an update.
  final List<String> photos;
  final ReportLocation? location;
  final ReportStatus status;
  final DateTime updatedAt;

  /// Id of the user who owns the report. Null only for reports made before
  /// sign-in existed; they go to the first user who signs in.
  final int? userId;

  /// When Submit was tapped. Null for drafts.
  final DateTime? submittedAt;

  /// The report's id on the server, once uploaded.
  final int? serverId;

  /// When the server received it. Null until uploaded.
  final DateTime? uploadedAt;

  /// Why the server refused the last upload, or null.
  final String? uploadError;

  bool get isDraft => status == ReportStatus.draft;
  bool get isUploaded => uploadedAt != null;

  /// Submitted on the phone but not on the server yet.
  bool get waitingToUpload => status == ReportStatus.submitted && !isUploaded;

  /// Reports submitted before this field existed used updatedAt.
  DateTime get submittedTime => submittedAt ?? updatedAt;

  Report withUserId(int userId) => _copy(userId: userId);

  Report markUploaded({required int serverId, required DateTime uploadedAt}) =>
      _copy(serverId: serverId, uploadedAt: uploadedAt, clearUploadError: true);

  Report markUploadFailed(String error) => _copy(uploadError: error);

  Report _copy({
    int? userId,
    int? serverId,
    DateTime? uploadedAt,
    String? uploadError,
    bool clearUploadError = false,
  }) =>
      Report(
        id: id,
        title: title,
        description: description,
        photos: photos,
        location: location,
        status: status,
        updatedAt: updatedAt,
        userId: userId ?? this.userId,
        submittedAt: submittedAt,
        serverId: serverId ?? this.serverId,
        uploadedAt: uploadedAt ?? this.uploadedAt,
        uploadError:
            clearUploadError ? null : (uploadError ?? this.uploadError),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'photos': photos,
        'location': location?.toJson(),
        'status': status.name,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'userId': userId,
        'submittedAt': submittedAt?.toUtc().toIso8601String(),
        'serverId': serverId,
        'uploadedAt': uploadedAt?.toUtc().toIso8601String(),
        'uploadError': uploadError,
      };

  factory Report.fromJson(Map<String, dynamic> json) => Report(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        photos: List<String>.from(json['photos'] as List? ?? const []),
        location: json['location'] == null
            ? null
            : ReportLocation.fromJson(json['location'] as Map<String, dynamic>),
        status: ReportStatus.values.byName(json['status'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        userId: (json['userId'] as num?)?.toInt(),
        submittedAt: _time(json['submittedAt']),
        serverId: (json['serverId'] as num?)?.toInt(),
        uploadedAt: _time(json['uploadedAt']),
        uploadError: json['uploadError'] as String?,
      );

  static DateTime? _time(Object? value) =>
      value is String ? DateTime.parse(value) : null;
}
