/// Data classes for a site report. Everything is stored as JSON on the device.
library;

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
        'capturedAt': capturedAt.toIso8601String(),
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
  });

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

  bool get isDraft => status == ReportStatus.draft;

  Report withUserId(int userId) => Report(
        id: id,
        title: title,
        description: description,
        photos: photos,
        location: location,
        status: status,
        updatedAt: updatedAt,
        userId: userId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'photos': photos,
        'location': location?.toJson(),
        'status': status.name,
        'updatedAt': updatedAt.toIso8601String(),
        'userId': userId,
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
      );
}
