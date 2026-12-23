import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/errors/app_exception.dart';
import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/data/cache/app_database.dart';
import 'package:food_rescue_mobile/data/cache/local_cache.dart';
import 'package:food_rescue_mobile/models/sync_snapshot_model.dart';
import 'package:food_rescue_mobile/repositories/sync_repository.dart';
import 'package:food_rescue_mobile/services/api_service.dart';

import 'support/cache_test_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;
  late LocalCache cache;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'access-token',
      'refresh_token': 'refresh-token',
    });
    database = AppDatabase(NativeDatabase.memory());
    cache = LocalCache(database);
  });

  tearDown(() async {
    await database.close();
  });

  ApiService apiWith(
    Future<http.Response> Function(http.Request request) handler,
  ) {
    return ApiService(
      client: MockClient(handler),
      tokenStorage: TokenStorage(),
    );
  }

  test('fetchSnapshot pulls the full snapshot and replaces the cache',
      () async {
    http.Request? captured;

    final api = apiWith((request) async {
      captured = request;
      return http.Response(
        jsonEncode(snapshotJson()),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final repository = SyncRepository(api, cache: () async => cache);
    final snapshot = await repository.fetchSnapshot();

    expect(captured, isNotNull);
    expect(captured!.method, 'GET');
    expect(captured!.url.path, '/api/v1/sync/snapshot');
    expect(captured!.url.queryParameters, isEmpty);
    expect(captured!.headers['Authorization'], 'Bearer access-token');

    expect(snapshot.version, 1);
    expect(snapshot.generatedAt, DateTime.parse('2026-12-23T08:00:00'));
    expect(snapshot.availableListings.single.title, 'Fresh Bread');
    expect(snapshot.myListings.single.title, 'My Bread');
    expect(snapshot.claims.single.status, 'PENDING');
    expect(snapshot.notifications, hasLength(1));
    expect(snapshot.unreadNotificationCount, 1);
    expect(snapshot.donorProfile?.orgName, 'Local Bakery');
    expect(snapshot.ngoProfile?.orgName, 'Hope Kitchen');
    expect(snapshot.includesNearby, isTrue);

    final available = await cache.getAvailableListings();
    expect(available!.single.id, 'listing-1');
    expect((await cache.getMyListings())!.single.id, 'mine-1');
    expect((await cache.getClaims())!.single.id, 'claim-1');
    expect((await cache.getNotifications())!.single.id, 'note-1');
    expect(await cache.getUnreadCount(), 1);
    expect((await cache.getDonorProfile())!.orgName, 'Local Bakery');
    expect((await cache.getDonorStats())!.totalListings, 12);
    expect((await cache.getNgoProfile())!.orgName, 'Hope Kitchen');
    expect((await cache.getNgoStats())!.totalClaims, 9);
    expect((await cache.getUser())!.email, 'donor@example.com');

    final metadata = await cache.getMetadata();
    expect(metadata.snapshotVersion, 1);
    expect(metadata.lastSyncedAt, isNotNull);
    expect(metadata.nearbyListingsCachedAt, isNull);
  });

  test('fetchSnapshot sends coordinates, caches nearby, unwraps data envelope',
      () async {
    http.Request? captured;

    final api = apiWith((request) async {
      captured = request;

      return http.Response(
        jsonEncode({
          'data': snapshotJson(
            nearbyListings: [
              listingJson(
                id: 'near-1',
                title: 'Nearby Soup',
                pickupLatitude: -26.2100,
                pickupLongitude: 28.0473,
              ),
            ],
          ),
        }),
        200,
      );
    });

    final repository = SyncRepository(api, cache: () async => cache);
    final snapshot = await repository.fetchSnapshot(
      latitude: -26.2041,
      longitude: 28.0473,
      distanceMeters: 10000,
    );

    expect(captured!.url.queryParameters, {
      'latitude': '-26.2041',
      'longitude': '28.0473',
      'distanceMeters': '10000.0',
    });
    expect(snapshot.nearbyListings.single.id, 'near-1');

    final metadata = await cache.getMetadata();
    expect(metadata.nearbyLatitude, -26.2041);
    expect(metadata.nearbyLongitude, 28.0473);
    expect(metadata.nearbyDistanceMeters, 10000);
    expect(metadata.nearbyListingsCachedAt, isNotNull);

    final nearby = await cache.getNearbyListings(
      latitude: -26.2041,
      longitude: 28.0473,
      distanceMeters: 10000,
    );
    expect(nearby!.map((l) => l.id), contains('near-1'));
  });

  test('failed refresh keeps the previous cache intact', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [
            listingJson(id: 'old-1', title: 'Before Refresh'),
          ],
          includeNearby: false,
        ),
      ),
    );

    final api = apiWith(
      (_) async => http.Response(
        jsonEncode({'message': 'Server unavailable'}),
        500,
      ),
    );
    final repository = SyncRepository(api, cache: () async => cache);

    await expectLater(
      repository.fetchSnapshot(),
      throwsA(isA<ApiException>()),
    );
    expect(
      (await cache.getAvailableListings())!.single.title,
      'Before Refresh',
    );

    final refreshed = await repository.refreshCache();
    expect(refreshed, isFalse);
    expect(
      (await cache.getAvailableListings())!.single.title,
      'Before Refresh',
    );
  });

  test('refreshCache returns false when the device is offline', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [
            listingJson(id: 'old-1', title: 'Before Offline'),
          ],
          includeNearby: false,
        ),
      ),
    );

    final api = apiWith(
      (_) async => throw const SocketException('offline'),
    );
    final repository = SyncRepository(api, cache: () async => cache);

    expect(await repository.refreshCache(), isFalse);
    expect(
      (await cache.getAvailableListings())!.single.title,
      'Before Offline',
    );
  });

  test('refreshCache returns true when the snapshot is applied', () async {
    final api = apiWith(
      (_) async => http.Response(jsonEncode(snapshotJson()), 200),
    );
    final repository = SyncRepository(api, cache: () async => cache);

    expect(await repository.refreshCache(), isTrue);
    expect((await cache.getAvailableListings())!.single.id, 'listing-1');
  });

  test('unknown snapshot versions do not overwrite the cache', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [
            listingJson(id: 'old-1', title: 'Known Version'),
          ],
          includeNearby: false,
        ),
      ),
    );

    final api = apiWith(
      (_) async => http.Response(
        jsonEncode(
          snapshotJson(
            version: 2,
            availableListings: [
              listingJson(id: 'new-1', title: 'Future Version'),
            ],
          ),
        ),
        200,
      ),
    );
    final repository = SyncRepository(api, cache: () async => cache);
    final snapshot = await repository.fetchSnapshot();

    expect(snapshot.version, 2);
    expect((await cache.getAvailableListings())!.single.title, 'Known Version');
  });

  test('works without an open cache (signed out / cache unavailable)',
      () async {
    final api = apiWith(
      (_) async => http.Response(jsonEncode(snapshotJson()), 200),
    );
    final repository = SyncRepository(api, cache: () async => null);

    final snapshot = await repository.fetchSnapshot();
    expect(snapshot.availableListings.single.id, 'listing-1');
  });
}
