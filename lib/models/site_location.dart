/// Where an activity's location came from.
enum LocationSource {
  photo('Photo'),
  button('Capture Location'),
  pin('Pinned on map');

  const LocationSource(this.label);
  final String label;
}

/// The single location of an activity: where the work was done.
class SiteLocation {
  const SiteLocation({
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

  factory SiteLocation.fromJson(Map<String, dynamic> json) => SiteLocation(
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        accuracy: (json['accuracy'] as num?)?.toDouble(),
        capturedAt: DateTime.parse(json['capturedAt'] as String),
        source: LocationSource.values.asNameMap()[json['source']] ??
            LocationSource.button,
      );
}
