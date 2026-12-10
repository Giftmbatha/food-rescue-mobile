import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/models/ngo_model.dart';
import 'package:food_rescue_mobile/providers/location_provider.dart';
import 'package:food_rescue_mobile/providers/ngo_provider.dart';
import 'package:food_rescue_mobile/repositories/ngo_repository.dart';
import 'package:food_rescue_mobile/screens/ngo/nearby_map_screen.dart';
import 'package:food_rescue_mobile/services/location_service.dart';

class _DisabledLocationService extends LocationService {
  @override
  Future<LocationResult> getCurrentLocation() async {
    return const LocationResult.failure(
      LocationFailureReason.serviceDisabled,
    );
  }
}

class _EmptyNgoRepository implements NgoRepository {
  @override
  Future<NgoModel?> getMyProfile() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'shows a location error when services are disabled',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            locationServiceProvider.overrideWithValue(
              _DisabledLocationService(),
            ),
            ngoRepositoryProvider.overrideWithValue(
              _EmptyNgoRepository(),
            ),
          ],
          child: const MaterialApp(
            home: NearbyMapScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Location unavailable'), findsOneWidget);
      expect(
        find.textContaining(
          'Location services are turned off',
        ),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
    },
  );
}
