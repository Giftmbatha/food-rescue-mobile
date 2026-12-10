import 'dart:math' as math;

const double _earthRadiusMeters = 6371000;

/// Great-circle distance between two coordinates, in metres.
double distanceInMeters({
  required double fromLatitude,
  required double fromLongitude,
  required double toLatitude,
  required double toLongitude,
}) {
  final lat1 = _radians(fromLatitude);
  final lat2 = _radians(toLatitude);
  final deltaLat = _radians(toLatitude - fromLatitude);
  final deltaLng =
      _radians(toLongitude - fromLongitude);

  final a = math.sin(deltaLat / 2) *
          math.sin(deltaLat / 2) +
      math.cos(lat1) *
          math.cos(lat2) *
          math.sin(deltaLng / 2) *
          math.sin(deltaLng / 2);

  final c = 2 * math.atan2(
    math.sqrt(a),
    math.sqrt(1 - a),
  );

  return _earthRadiusMeters * c;
}

String formatDistance(double meters) {
  if (meters < 1000) {
    return '${meters.round()} m';
  }

  final km = meters / 1000;

  return km < 10
      ? '${km.toStringAsFixed(1)} km'
      : '${km.round()} km';
}

double _radians(double degrees) {
  return degrees * math.pi / 180;
}
