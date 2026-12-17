import 'dart:async';
import 'dart:io';

import 'package:geolocator/geolocator.dart';

/// Why getting the location failed.
enum LocationProblem { serviceOff, denied, deniedForever, timeout, other }

class LocationException implements Exception {
  const LocationException(this.problem, this.message);
  final LocationProblem problem;
  final String message;

  @override
  String toString() => message;
}

/// A fresh GPS fix.
class LocationFix {
  const LocationFix(this.position, {required this.preciseOff});
  final Position position;

  /// True when the user allowed only approximate location
  /// (iOS "Precise: Off", or Android "Approximate").
  final bool preciseOff;
}

/// Gets the current GPS position. Never returns the last known location.
class LocationService {
  static const timeout = Duration(seconds: 60);

  /// Checks that location is on and permission is granted, asking if needed.
  /// Throws [LocationException] if not.
  Future<void> ensureReady() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException(
        LocationProblem.serviceOff,
        'Location (GPS) is turned off. Turn it on and try again.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
        LocationProblem.deniedForever,
        'Location permission is blocked. Allow it in Settings to capture '
        'the location, or use Pin on Map.',
      );
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.unableToDetermine) {
      throw const LocationException(
        LocationProblem.denied,
        'Location permission was denied. Tap Capture Location to ask again, '
        'or use Pin on Map.',
      );
    }
  }

  /// Gets a new GPS fix, waiting up to [timeout].
  Future<LocationFix> getCurrent() async {
    await ensureReady();

    final preciseOff =
        await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced;

    // The location service may first hand back a cached fix. Ignore any fix
    // taken before this request started (small margin for clock differences).
    final notBefore = DateTime.now().subtract(const Duration(seconds: 5));
    final completer = Completer<Position>();
    final subscription = Geolocator.getPositionStream(
      locationSettings: _settings(),
    ).listen(
      (position) {
        if (!completer.isCompleted && !position.timestamp.isBefore(notBefore)) {
          completer.complete(position);
        }
      },
      onError: (Object error) {
        if (!completer.isCompleted) completer.completeError(error);
      },
    );

    try {
      final position = await completer.future.timeout(timeout);
      return LocationFix(position, preciseOff: preciseOff);
    } on TimeoutException {
      throw const LocationException(
        LocationProblem.timeout,
        'Could not get a GPS fix within 60 seconds. Move to an open area and '
        'retry, or use Pin on Map.',
      );
    } on LocationServiceDisabledException {
      throw const LocationException(
        LocationProblem.serviceOff,
        'Location (GPS) is turned off. Turn it on and try again.',
      );
    } on PermissionDeniedException {
      throw const LocationException(
        LocationProblem.denied,
        'Location permission was denied.',
      );
    } on LocationException {
      rethrow;
    } catch (e) {
      throw LocationException(LocationProblem.other, 'Could not get location: $e');
    } finally {
      await subscription.cancel();
    }
  }

  LocationSettings _settings() {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        maxUpdateAge: Duration.zero, // do not accept cached fixes
      );
    }
    if (Platform.isIOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
        allowBackgroundLocationUpdates: false,
        pauseLocationUpdatesAutomatically: false,
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.best);
  }

  Future<bool> openAppSettings() => Geolocator.openAppSettings();
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}
