import 'package:geolocator/geolocator.dart';

enum LocationFailureReason {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  unavailable,
}

class LocationResult {
  const LocationResult.success({
    required double this.latitude,
    required double this.longitude,
  }) : failure = null;

  const LocationResult.failure(this.failure)
      : latitude = null,
        longitude = null;

  final double? latitude;
  final double? longitude;
  final LocationFailureReason? failure;

  bool get hasPosition =>
      latitude != null && longitude != null;

  String get message {
    switch (failure) {
      case LocationFailureReason.serviceDisabled:
        return 'Location services are turned off. '
            'Enable them to see donations near you.';
      case LocationFailureReason.permissionDenied:
        return 'Location permission was denied. '
            'Allow it to see donations near you.';
      case LocationFailureReason.permissionDeniedForever:
        return 'Location permission is permanently denied. '
            'Open the app settings to allow it.';
      case LocationFailureReason.unavailable:
        return 'We could not determine your current location.';
      case null:
        return '';
    }
  }
}

/// Thin wrapper around Geolocator so the map and listing screens can be
/// tested with a fake location source.
class LocationService {
  Future<LocationResult> getCurrentLocation() async {
    try {
      final serviceEnabled =
          await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        return const LocationResult.failure(
          LocationFailureReason.serviceDisabled,
        );
      }

      var permission =
          await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission =
            await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        return const LocationResult.failure(
          LocationFailureReason.permissionDenied,
        );
      }

      if (permission ==
          LocationPermission.deniedForever) {
        return const LocationResult.failure(
          LocationFailureReason.permissionDeniedForever,
        );
      }

      final position =
          await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      return LocationResult.success(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (_) {
      return const LocationResult.failure(
        LocationFailureReason.unavailable,
      );
    }
  }

  Future<bool> openAppSettings() {
    return Geolocator.openAppSettings();
  }

  Future<bool> openLocationSettings() {
    return Geolocator.openLocationSettings();
  }
}
