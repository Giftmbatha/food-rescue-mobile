import 'dart:async';

import 'package:flutter/foundation.dart';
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
    this.fromLastKnown = false,
  }) : failure = null;

  const LocationResult.failure(this.failure)
      : latitude = null,
        longitude = null,
        fromLastKnown = false;

  final double? latitude;
  final double? longitude;

  /// True when a live GPS fix was not available and a cached position was
  /// used instead. The map shows a banner so the user is not misled.
  final bool fromLastKnown;

  final LocationFailureReason? failure;

  bool get hasPosition =>
      latitude != null && longitude != null;

  String get message {
    switch (failure) {
      case LocationFailureReason.serviceDisabled:
        return 'Location services are turned off on this device. '
            'Turn them on to see donations near you.';
      case LocationFailureReason.permissionDenied:
        return 'Food Rescue does not have location permission. '
            'Tap Try again and choose Allow.';
      case LocationFailureReason.permissionDeniedForever:
        return 'Location permission is blocked for Food Rescue. '
            'Open app settings and allow location.';
      case LocationFailureReason.unavailable:
        return 'We could not get a GPS fix. Move near a window '
            'or try again.';
      case null:
        return '';
    }
  }
}

/// Thin wrapper around Geolocator so the map and listing screens can be
/// tested with a fake location source.
class LocationService {
  static const Duration _fixTimeout =
      Duration(seconds: 20);

  static const Duration _maxLastKnownAge =
      Duration(hours: 24);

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

      if (permission ==
          LocationPermission.unableToDetermine) {
        return const LocationResult.failure(
          LocationFailureReason.unavailable,
        );
      }

      try {
        final position =
            await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: _fixTimeout,
          ),
        );

        return LocationResult.success(
          latitude: position.latitude,
          longitude: position.longitude,
        );
      } on TimeoutException {
        debugPrint(
          'LocationService: live GPS fix timed out',
        );
      } on PermissionDeniedException {
        return const LocationResult.failure(
          LocationFailureReason.permissionDenied,
        );
      } on LocationServiceDisabledException {
        return const LocationResult.failure(
          LocationFailureReason.serviceDisabled,
        );
      } catch (error) {
        debugPrint(
          'LocationService: getCurrentPosition failed: '
          '$error',
        );
      }

      // A cached fix still lets the map open when the device cannot get a
      // satellite lock indoors.
      final lastKnown = await _lastKnownPosition();

      if (lastKnown != null) {
        return LocationResult.success(
          latitude: lastKnown.latitude,
          longitude: lastKnown.longitude,
          fromLastKnown: true,
        );
      }

      return const LocationResult.failure(
        LocationFailureReason.unavailable,
      );
    } catch (error) {
      debugPrint(
        'LocationService: unexpected failure: $error',
      );

      return const LocationResult.failure(
        LocationFailureReason.unavailable,
      );
    }
  }

  Future<Position?> _lastKnownPosition() async {
    try {
      final position =
          await Geolocator.getLastKnownPosition();

      if (position == null) {
        return null;
      }

      final age =
          DateTime.now().difference(position.timestamp);

      if (age > _maxLastKnownAge) {
        return null;
      }

      return position;
    } catch (error) {
      debugPrint(
        'LocationService: last known position failed: '
        '$error',
      );

      return null;
    }
  }

  Future<bool> openAppSettings() {
    return Geolocator.openAppSettings();
  }

  Future<bool> openLocationSettings() {
    return Geolocator.openLocationSettings();
  }
}
