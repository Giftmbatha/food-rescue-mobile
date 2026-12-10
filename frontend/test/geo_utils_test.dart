import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/core/utils/geo_utils.dart';

void main() {
  group('distanceInMeters', () {
    test('returns zero for the same point', () {
      final distance = distanceInMeters(
        fromLatitude: -26.2041,
        fromLongitude: 28.0473,
        toLatitude: -26.2041,
        toLongitude: 28.0473,
      );

      expect(distance, closeTo(0, 0.01));
    });

    test('matches a known short distance', () {
      // Two points roughly 1.1 km apart in Johannesburg.
      final distance = distanceInMeters(
        fromLatitude: -26.2041,
        fromLongitude: 28.0473,
        toLatitude: -26.2141,
        toLongitude: 28.0473,
      );

      expect(distance, closeTo(1112, 5));
    });

    test('is symmetric', () {
      final forward = distanceInMeters(
        fromLatitude: -26.2041,
        fromLongitude: 28.0473,
        toLatitude: -26.1041,
        toLongitude: 28.1473,
      );

      final backward = distanceInMeters(
        fromLatitude: -26.1041,
        fromLongitude: 28.1473,
        toLatitude: -26.2041,
        toLongitude: 28.0473,
      );

      expect(forward, closeTo(backward, 0.001));
    });
  });

  group('formatDistance', () {
    test('uses metres below one kilometre', () {
      expect(formatDistance(0), '0 m');
      expect(formatDistance(999.4), '999 m');
    });

    test('uses one decimal place below ten kilometres', () {
      expect(formatDistance(1000), '1.0 km');
      expect(formatDistance(2450), '2.5 km');
      expect(formatDistance(9899), '9.9 km');
    });

    test('rounds to whole kilometres at ten and above', () {
      expect(formatDistance(10400), '10 km');
      expect(formatDistance(25750), '26 km');
    });
  });
}
