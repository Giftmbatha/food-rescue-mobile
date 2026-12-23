import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/models/listing_model.dart';
import 'package:food_rescue_mobile/providers/connectivity_provider.dart';
import 'package:food_rescue_mobile/providers/listing_provider.dart';
import 'package:food_rescue_mobile/providers/location_provider.dart';
import 'package:food_rescue_mobile/repositories/listing_repository.dart';
import 'package:food_rescue_mobile/screens/ngo/nearby_map_screen.dart';
import 'package:food_rescue_mobile/services/api_service.dart';
import 'package:food_rescue_mobile/services/connectivity_service.dart';
import 'package:food_rescue_mobile/services/location_service.dart';

import 'support/cache_test_data.dart';

class _FixedLocationService extends LocationService {
  @override
  Future<LocationResult> getCurrentLocation() async {
    return const LocationResult.success(
      latitude: -26.2041,
      longitude: 28.0473,
    );
  }
}

class _StaticConnectivityService implements ConnectivityService {
  _StaticConnectivityService(this.connected);

  final bool connected;

  @override
  Future<bool> hasConnection() async => connected;

  @override
  Stream<bool> get onConnectivityChanged => const Stream<bool>.empty();
}

class _CachedListingRepository extends ListingRepository {
  _CachedListingRepository(this.listings) : super(ApiService());

  final List<ListingModel> listings;

  @override
  Future<List<ListingModel>> getNearbyListings({
    required double latitude,
    required double longitude,
    double distanceMeters = 5000,
  }) async {
    return listings;
  }
}

ListingModel _listing({
  required String id,
  required String title,
  required double latitude,
  required double longitude,
}) {
  return ListingModel.fromJson(
    listingJson(
      id: id,
      title: title,
      pickupLatitude: latitude,
      pickupLongitude: longitude,
    ),
  );
}

void main() {
  testWidgets('shows cached nearby donations when the device is offline',
      (tester) async {
    final listings = [
      _listing(
        id: 'far',
        title: 'Far Soup',
        latitude: -26.2100,
        longitude: 28.0473,
      ),
      _listing(
        id: 'near',
        title: 'Fresh Bread',
        latitude: -26.2041,
        longitude: 28.0473,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          locationServiceProvider.overrideWithValue(
            _FixedLocationService(),
          ),
          connectivityServiceProvider.overrideWithValue(
            _StaticConnectivityService(false),
          ),
          listingRepositoryProvider.overrideWithValue(
            _CachedListingRepository(listings),
          ),
        ],
        child: const MaterialApp(home: NearbyMapScreen()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Map unavailable offline'), findsOneWidget);
    expect(find.text('Showing cached donations nearby.'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);

    expect(find.text('Fresh Bread'), findsOneWidget);
    expect(find.text('Far Soup'), findsOneWidget);
    expect(find.text('5 km'), findsOneWidget);
    expect(find.text('10 km'), findsOneWidget);
    expect(find.text('25 km'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    // Closest cached donation is listed first.
    final nearTop = tester.getTopLeft(find.text('Fresh Bread')).dy;
    final farTop = tester.getTopLeft(find.text('Far Soup')).dy;
    expect(nearTop, lessThan(farTop));
  });

  testWidgets('shows an offline empty state when nothing is cached',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          locationServiceProvider.overrideWithValue(
            _FixedLocationService(),
          ),
          connectivityServiceProvider.overrideWithValue(
            _StaticConnectivityService(false),
          ),
          listingRepositoryProvider.overrideWithValue(
            _CachedListingRepository(const []),
          ),
        ],
        child: const MaterialApp(home: NearbyMapScreen()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Map unavailable offline'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
    expect(
      find.textContaining('No cached donations with a pickup location'),
      findsOneWidget,
    );
  });
}
