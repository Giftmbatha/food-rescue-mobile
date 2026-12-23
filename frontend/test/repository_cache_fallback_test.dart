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
import 'package:food_rescue_mobile/models/outbox_model.dart';
import 'package:food_rescue_mobile/models/sync_snapshot_model.dart';
import 'package:food_rescue_mobile/repositories/claim_repository.dart';
import 'package:food_rescue_mobile/repositories/listing_repository.dart';
import 'package:food_rescue_mobile/repositories/ngo_repository.dart';
import 'package:food_rescue_mobile/repositories/notification_repository.dart';
import 'package:food_rescue_mobile/repositories/profile_repository.dart';
import 'package:food_rescue_mobile/services/api_service.dart';
import 'package:food_rescue_mobile/services/outbox_service.dart';

import 'support/cache_test_data.dart';

String _route(http.Request request) {
  return request.url.path.replaceFirst('/api/v1', '');
}

http.Response _json(Object body, {int status = 200}) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
}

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

  ApiService offlineApi() {
    return apiWith(
      (_) async => throw const SocketException('offline'),
    );
  }

  Future<void> seedCache() async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [
            listingJson(id: 'listing-1', title: 'Cached Bread'),
            listingJson(
              id: 'listing-2',
              title: 'Cached Apples',
              category: 'PRODUCE',
            ),
          ],
          myListings: [
            listingJson(id: 'mine-1', title: 'My Cached Bread'),
          ],
          nearbyListings: [
            listingJson(id: 'listing-1', title: 'Cached Bread'),
          ],
          claims: [claimJson(id: 'claim-1', status: 'PENDING')],
          notifications: [
            notificationJson(id: 'note-1', isRead: false),
            notificationJson(id: 'note-2', isRead: true),
          ],
          unreadNotificationCount: 1,
        ),
      ),
      nearby: const NearbyQuery(latitude: -26.2041, longitude: 28.0473),
    );
  }

  group('ListingRepository', () {
    test('serves cached listings, details and nearby results when offline',
        () async {
      await seedCache();

      final repository = ListingRepository(
        offlineApi(),
        cache: () async => cache,
      );

      final all = await repository.getListings();
      expect(all.map((l) => l.id), containsAll(['listing-1', 'listing-2']));

      final bakery = await repository.getListings(
        filters: {'category': 'BAKERY'},
      );
      expect(bakery.map((l) => l.id), ['listing-1']);

      final produce = await repository.getListings(
        filters: {'category': 'PRODUCE'},
      );
      expect(produce.map((l) => l.id), ['listing-2']);

      final mine = await repository.getMyListings();
      expect(mine.single.id, 'mine-1');

      final nearby = await repository.getNearbyListings(
        latitude: -26.2041,
        longitude: 28.0473,
        distanceMeters: 5000,
      );
      expect(nearby.map((l) => l.id), contains('listing-1'));

      final detail = await repository.getListing('listing-1');
      expect(detail.title, 'Cached Bread');

      await expectLater(
        repository.getListing('missing'),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        repository.getMyListings(page: 1),
        throwsA(isA<ApiException>()),
      );
    });

    test('writes successful network reads and mutations into the cache',
        () async {
      final api = apiWith((request) async {
        final route = _route(request);

        if (request.method == 'GET' && route == '/listings') {
          return _json([
            listingJson(id: 'net-1', title: 'Network Bread'),
          ]);
        }

        if (request.method == 'GET' && route == '/listings/mine') {
          return _json({
            'content': [
              listingJson(id: 'mine-net', title: 'My Network Bread'),
            ],
          });
        }

        if (request.method == 'GET' && route == '/listings/nearby') {
          return _json([
            listingJson(
              id: 'near-net',
              title: 'Nearby Network Bread',
              pickupLatitude: -26.2100,
              pickupLongitude: 28.0473,
            ),
          ]);
        }

        if (request.method == 'GET' && route == '/listings/net-1') {
          return _json(listingJson(id: 'net-1', title: 'Network Detail'));
        }

        if (request.method == 'POST' && route == '/listings') {
          return _json(listingJson(id: 'created-1', title: 'Created Bread'));
        }

        if (request.method == 'PUT' && route == '/listings/created-1') {
          return _json(listingJson(id: 'created-1', title: 'Edited Bread'));
        }

        if (request.method == 'DELETE' && route == '/listings/created-1') {
          return http.Response('', 204);
        }

        return _json({'message': 'not found'}, status: 404);
      });

      final repository = ListingRepository(api, cache: () async => cache);

      await repository.getListings();
      expect(
        (await cache.getAvailableListings())!.single.id,
        'net-1',
      );

      await repository.getMyListings();
      expect((await cache.getMyListings())!.single.id, 'mine-net');

      await repository.getNearbyListings(
        latitude: -26.2041,
        longitude: 28.0473,
        distanceMeters: 5000,
      );
      final metadata = await cache.getMetadata();
      expect(metadata.nearbyLatitude, -26.2041);
      expect(metadata.nearbyListingsCachedAt, isNotNull);
      expect(
        (await cache.getNearbyListings(
          latitude: -26.2041,
          longitude: 28.0473,
          distanceMeters: 5000,
        ))!
            .map((l) => l.id),
        contains('near-net'),
      );

      final detail = await repository.getListing('net-1');
      expect(detail.title, 'Network Detail');
      expect((await cache.getListing('net-1'))!.title, 'Network Detail');

      final created = await repository.createListing(
        title: 'Created Bread',
        category: 'BAKERY',
        quantityKg: 5,
        expiryDate: DateTime.parse('2026-12-30T18:00:00'),
        pickupAddress: '12 Main Road',
        pickupWindow: '14:00 - 16:00',
      );
      expect(created.id, 'created-1');
      expect((await cache.getListing('created-1'))!.title, 'Created Bread');

      await repository.updateListing(
        'created-1',
        body: {'title': 'Edited Bread'},
      );
      expect((await cache.getListing('created-1'))!.title, 'Edited Bread');

      await repository.deleteListing('created-1');
      expect(await cache.getListing('created-1'), isNull);
    });

    test('does not serve cache for non-offline errors', () async {
      await seedCache();

      final api = apiWith(
        (_) async => _json({'message': 'Not found'}, status: 404),
      );
      final repository = ListingRepository(api, cache: () async => cache);

      await expectLater(
        repository.getListings(),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'status', 404),
        ),
      );
      expect((await cache.getAvailableListings())!.first.title,
          'Cached Bread');
    });
  });

  group('ClaimRepository', () {
    test('serves cached claims when offline', () async {
      await seedCache();

      final repository = ClaimRepository(
        offlineApi(),
        cache: () async => cache,
      );

      final claims = await repository.getMyClaims();
      expect(claims.single.id, 'claim-1');

      final claim = await repository.getClaim('claim-1');
      expect(claim.status, 'PENDING');
      expect(claim.updatedAt, DateTime.parse('2026-12-21T09:05:00'));

      await expectLater(
        repository.getClaim('missing'),
        throwsA(isA<ApiException>()),
      );
    });

    test('caches claim lists and every claim mutation', () async {
      final api = apiWith((request) async {
        final route = _route(request);

        if (request.method == 'GET' && route == '/claims') {
          return _json({
            'content': [
              claimJson(id: 'claim-net', status: 'PENDING'),
            ],
          });
        }

        if (request.method == 'GET' && route == '/claims/claim-net') {
          return _json(claimJson(id: 'claim-net', status: 'APPROVED'));
        }

        if (request.method == 'POST' && route == '/claims') {
          return _json(claimJson(id: 'claim-created', status: 'PENDING'));
        }

        if (request.method == 'POST' && route == '/claims/claim-net/cancel') {
          return _json(claimJson(id: 'claim-net', status: 'CANCELLED'));
        }

        if (request.method == 'PUT' && route == '/claims/claim-net/complete') {
          return _json(claimJson(id: 'claim-net', status: 'COMPLETED'));
        }

        if (request.method == 'PUT' && route == '/claims/claim-net/approve') {
          return _json(claimJson(id: 'claim-net', status: 'APPROVED'));
        }

        if (request.method == 'PUT' && route == '/claims/claim-net/reject') {
          return _json(claimJson(id: 'claim-net', status: 'REJECTED'));
        }

        return _json({'message': 'not found'}, status: 404);
      });

      final repository = ClaimRepository(api, cache: () async => cache);

      final list = await repository.getMyClaims();
      expect(list.single.id, 'claim-net');
      expect((await cache.getClaims())!.single.id, 'claim-net');

      final detail = await repository.getClaim('claim-net');
      expect(detail.status, 'APPROVED');
      expect((await cache.getClaim('claim-net'))!.status, 'APPROVED');

      final created = await repository.createClaim(
        listingId: 'listing-1',
        proposedPickupTime: DateTime.parse('2026-12-24T14:00:00'),
      );
      expect(created.id, 'claim-created');
      expect((await cache.getClaim('claim-created'))!.status, 'PENDING');

      await repository.cancelClaim('claim-net');
      expect((await cache.getClaim('claim-net'))!.status, 'CANCELLED');

      await repository.completeClaim('claim-net');
      expect((await cache.getClaim('claim-net'))!.status, 'COMPLETED');

      await repository.approveClaim(claimId: 'claim-net');
      expect((await cache.getClaim('claim-net'))!.status, 'APPROVED');

      await repository.rejectClaim(claimId: 'claim-net');
      expect((await cache.getClaim('claim-net'))!.status, 'REJECTED');
    });
  });

  group('NotificationRepository', () {
    test('serves cached notifications and queues offline read state', () async {
      await seedCache();
      final tempDir = await Directory.systemTemp.createTemp('food_rescue_read');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final outbox = OutboxService(
        cache: () async => cache,
        outboxDirectory: () async => tempDir,
      );
      final repository = NotificationRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      final notifications = await repository.getNotifications();
      expect(notifications, hasLength(2));
      expect(await repository.getUnreadCount(), 1);

      // Offline reads are applied optimistically and queued in the outbox.
      await repository.markAsRead('note-1');
      expect(await cache.getUnreadCount(), 0);
      expect(
        (await cache.getNotifications())!
            .firstWhere((n) => n.id == 'note-1')
            .isRead,
        isTrue,
      );
      final queued = await cache.getOutboxItems();
      expect(queued, hasLength(1));
      expect(queued.single.operation, OutboxOperation.notificationRead);
      expect(queued.single.entityId, 'note-1');

      await repository.markAllAsRead();
      expect(
        (await cache.getOutboxItems()).map((i) => i.operation),
        [
          OutboxOperation.notificationRead,
          OutboxOperation.notificationReadAll,
        ],
      );
    });

    test('rethrows when offline with an empty cache', () async {
      final repository = NotificationRepository(
        offlineApi(),
        cache: () async => cache,
      );

      await expectLater(
        repository.getNotifications(),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        repository.getUnreadCount(),
        throwsA(isA<ApiException>()),
      );
    });

    test('caches notification reads, unread count and read state', () async {
      final api = apiWith((request) async {
        final route = _route(request);

        if (request.method == 'GET' && route == '/notifications') {
          return _json({
            'data': [
              notificationJson(id: 'note-net-1', isRead: false),
              notificationJson(id: 'note-net-2', isRead: true),
            ],
          });
        }

        if (request.method == 'GET' &&
            route == '/notifications/unread-count') {
          return _json({
            'data': {'count': 1},
          });
        }

        if (request.method == 'PUT' &&
            route == '/notifications/note-net-1/read') {
          return _json({});
        }

        if (request.method == 'PUT' && route == '/notifications/read-all') {
          return _json({});
        }

        return _json({'message': 'not found'}, status: 404);
      });

      final repository = NotificationRepository(
        api,
        cache: () async => cache,
      );

      final notifications = await repository.getNotifications();
      expect(notifications, hasLength(2));
      expect((await cache.getNotifications()), hasLength(2));

      expect(await repository.getUnreadCount(), 1);
      expect(await cache.getUnreadCount(), 1);

      await repository.markAsRead('note-net-1');
      final cached = await cache.getNotifications();
      expect(cached!.firstWhere((n) => n.id == 'note-net-1').isRead, isTrue);
      expect(await cache.getUnreadCount(), 0);

      await repository.markAllAsRead();
      expect(
        (await cache.getNotifications())!.every((n) => n.isRead),
        isTrue,
      );
      expect(await cache.getUnreadCount(), 0);
    });
  });

  group('ProfileRepository and NgoRepository', () {
    test('serve cached profiles and stats when offline', () async {
      await seedCache();

      final profileRepository = ProfileRepository(
        offlineApi(),
        cache: () async => cache,
      );
      final ngoRepository = NgoRepository(
        offlineApi(),
        cache: () async => cache,
      );

      expect(
        (await profileRepository.getMyDonorProfile())!.orgName,
        'Local Bakery',
      );
      expect(
        (await profileRepository.getMyDonorStats()).totalListings,
        12,
      );
      expect(
        (await profileRepository.getMyNgoProfile())!.orgName,
        'Hope Kitchen',
      );
      expect((await ngoRepository.getMyProfile())!.orgName, 'Hope Kitchen');
      expect((await ngoRepository.getMyStats()).totalClaims, 9);
    });

    test('network updates refresh the cached profiles', () async {
      final api = apiWith((request) async {
        final route = _route(request);

        if (request.method == 'PUT' && route == '/donors/donor-1') {
          return _json({
            ...donorProfileJson(),
            'orgName': 'Updated Bakery',
          });
        }

        if (request.method == 'POST' && route == '/ngos') {
          return _json({
            ...ngoProfileJson(),
            'orgName': 'New Kitchen',
          });
        }

        if (request.method == 'PUT' && route == '/ngos/ngo-1') {
          return _json({
            ...ngoProfileJson(),
            'orgName': 'Updated Kitchen',
          });
        }

        if (request.method == 'GET' && route == '/donors/me/stats') {
          return _json({
            ...donorStatsJson(),
            'totalListings': 99,
          });
        }

        return _json({'message': 'not found'}, status: 404);
      });

      final profileRepository = ProfileRepository(
        api,
        cache: () async => cache,
      );
      final ngoRepository = NgoRepository(api, cache: () async => cache);

      final updatedDonor = await profileRepository.updateDonorProfile(
        id: 'donor-1',
        orgName: 'Updated Bakery',
        orgType: 'BAKERY',
        address: '12 Main Road',
        contactPerson: 'Thandi',
      );
      expect(updatedDonor.orgName, 'Updated Bakery');
      expect((await cache.getDonorProfile())!.orgName, 'Updated Bakery');

      final createdNgo = await profileRepository.createNgoProfile(
        orgName: 'New Kitchen',
        registrationNumber: 'NGO-123',
        address: '5 Church Street',
        contactPerson: 'Sipho',
        serviceArea: 'Johannesburg',
      );
      expect(createdNgo.orgName, 'New Kitchen');
      expect((await cache.getNgoProfile())!.orgName, 'New Kitchen');

      final updatedNgo = await ngoRepository.updateProfile(
        id: 'ngo-1',
        orgName: 'Updated Kitchen',
        regNumber: 'NGO-123',
        address: '5 Church Street',
      );
      expect(updatedNgo.orgName, 'Updated Kitchen');
      expect((await cache.getNgoProfile())!.orgName, 'Updated Kitchen');

      final stats = await profileRepository.getMyDonorStats();
      expect(stats.totalListings, 99);
      expect((await cache.getDonorStats())!.totalListings, 99);

      // A non-offline profile error keeps existing behaviour (null) and does
      // not wipe the cached profile.
      expect(await profileRepository.getMyDonorProfile(), isNull);
      expect((await cache.getDonorProfile())!.orgName, 'Updated Bakery');
    });
  });
}
