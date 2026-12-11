import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/widgets/pickup_location_card.dart';

void main() {
  group('buildPickupNavigationUri', () {
    test('prefers coordinates when they are available', () {
      final uri = buildPickupNavigationUri(
        address: '12 Main Road, Johannesburg',
        latitude: -26.2041,
        longitude: 28.0473,
      );

      expect(uri.host, 'www.google.com');
      expect(uri.path, '/maps/dir/');
      expect(
        uri.queryParameters['destination'],
        '-26.2041,28.0473',
      );
      expect(uri.queryParameters['travelmode'], 'driving');
    });

    test('falls back to the address without coordinates', () {
      final uri = buildPickupNavigationUri(
        address: '12 Main Road, Johannesburg',
      );

      expect(
        uri.queryParameters['destination'],
        '12 Main Road, Johannesburg',
      );
    });

    test('uses a placeholder when both address and coordinates are missing',
        () {
      final uri = buildPickupNavigationUri(address: '   ');

      expect(
        uri.queryParameters['destination'],
        'pickup location',
      );
    });
  });

  testWidgets(
    'shows the address and navigation fallback without coordinates',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PickupLocationCard(
              address: '12 Main Road, Johannesburg',
            ),
          ),
        ),
      );

      expect(
        find.text('12 Main Road, Johannesburg'),
        findsOneWidget,
      );
      expect(find.text('Navigate'), findsOneWidget);
      expect(
        find.textContaining('no pinned map location'),
        findsOneWidget,
      );
      expect(find.text('Map'), findsNothing);
    },
  );
}
