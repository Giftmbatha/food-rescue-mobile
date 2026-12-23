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
import 'support/outbox_test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;
  late LocalCache cache;
  late Directory tempDir;
  late FakeConnectivityService connectivity;
  late OutboxService outbox;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'access-token',
      'refresh_token': 'refresh-token',
    });
    ApiService.resetRefreshState();
    database = AppDatabase(NativeDatabase.memory());
    cache = LocalCache(database);
    tempDir = await Directory.systemTemp.createTemp('food_rescue_repo_outbox');
    connectivity = FakeConnectivityService(online: true);
    outbox = OutboxService(
      cache: () async => cache,
      connectivity: connectivity,
      outboxDirectory: () async => tempDir,
    );
  });

  tearDown(() async {
    await connectivity.dispose();
    await database.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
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
    return apiWith((_) async => throw const SocketException('offline'));
  }

  Future<void> seedCache() async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [
            listingJson(
              id: 'listing-1',
              title: 'Fresh Bread',
              updatedAt: '2026-12-20T10:05:00',
            ),
          ],
          myListings: [
            listingJson(
              id: 'mine-1',
              title: 'My Bread',
              updatedAt: '2026-12-20T10:05:00',
            ),
          ],
          nearbyListings: const [],
          claims: [
            claimJson(id: 'claim-1', status: 'PENDING'),
          ],
          notifications: [
            notificationJson(id: 'note-1', isRead: false),
            notificationJson(id: 'note-2', isRead: false),
          ],
          unreadNotificationCount: 2,
        ),
      ),
    );
  }

  Map<String, dynamic> decodedBody(http.Request request) {
    return jsonDecode(request.body) as Map<String, dynamic>;
  }

  group('ListingRepository offline writes', () {
    test('createListing queues staged photos and an optimistic listing',
        () async {
      await seedCache();
      final picked = await writeFakeImage(tempDir, 'loaf.jpg');
      final repository = ListingRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      final listing = await repository.createListing(
        title: 'Offline Loaf',
        category: 'BAKERY',
        quantityKg: 3.5,
        expiryDate: DateTime.utc(2026, 12, 30, 18),
        pickupAddress: '12 Main Road',
        pickupWindow: '14:00 - 16:00',
        localImagePaths: [picked],
        imageCaptions: const ['Fresh loaf'],
      );

      expect(listing.id, startsWith('local-listing-'));
      expect(listing.title, 'Offline Loaf');
      final item = (await cache.getOutboxItems()).single;
      expect(item.operation, OutboxOperation.listingCreate);
      expect(item.entityId, listing.id);
      expect(item.tempId, listing.id);
      expect(item.idempotencyKey, isNotEmpty);
      expect(item.label, 'Publish listing: Offline Loaf');
      expect(item.localImages, hasLength(1));
      expect(item.localImages.single, isNot(picked));
      expect(File(item.localImages.single).existsSync(), isTrue);
      expect(item.imageCaptions, ['Fresh loaf']);
      expect(item.body['title'], 'Offline Loaf');
      expect(item.body['expiryDate'], '2026-12-30T18:00:00.000Z');

      final mine = await cache.getMyListings();
      expect(mine!.map((l) => l.id), contains(listing.id));
    });

    test('createListing uploads photos before creating when online', () async {
      final picked = await writeFakeImage(tempDir, 'loaf.jpg');
      final requests = <http.Request>[];
      final api = apiWith((request) async {
        requests.add(request);
        if (routeOf(request) == '/images/upload') {
          return jsonResponse({'objectKey': 'listings/loaf.jpg'});
        }
        if (request.method == 'POST' && routeOf(request) == '/listings') {
          return jsonResponse(
            listingJson(id: 'server-listing-1', title: 'Online Loaf'),
          );
        }
        return errorResponse(status: 404, code: 'NOT_FOUND');
      });
      final repository = ListingRepository(
        api,
        cache: () async => cache,
        outbox: outbox,
      );

      final listing = await repository.createListing(
        title: 'Online Loaf',
        category: 'BAKERY',
        quantityKg: 3.5,
        expiryDate: DateTime.utc(2026, 12, 30, 18),
        pickupAddress: '12 Main Road',
        pickupWindow: '14:00 - 16:00',
        localImagePaths: [picked],
        imageCaptions: const ['Fresh loaf'],
      );

      expect(listing.id, 'server-listing-1');
      expect(requests.map((r) => routeOf(r)), [
        '/images/upload',
        '/listings',
      ]);
      final post = requests.last;
      expect(post.headers['Idempotency-Key'], isNotEmpty);
      final body = decodedBody(post);
      expect(body['imageObjectKeys'], ['listings/loaf.jpg']);
      expect(body['imageCaptions'], ['Fresh loaf']);
      expect(await cache.getOutboxItems(), isEmpty);
      expect((await cache.getListing('server-listing-1'))!.title,
          'Online Loaf');
    });

    test('updateListing queues optimistically and preserves updatedAt',
        () async {
      await seedCache();
      final picked = await writeFakeImage(tempDir, 'edit.jpg');
      final repository = ListingRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      await repository.updateListing(
        'listing-1',
        body: {'title': 'Edited Bread', 'quantityKg': 7.0},
        localImagePaths: [picked],
        expectedUpdatedAt: '2026-12-20T10:05:00',
      );

      final item = (await cache.getOutboxItems()).single;
      expect(item.operation, OutboxOperation.listingUpdate);
      expect(item.entityId, 'listing-1');
      expect(item.idempotencyKey, isNotEmpty);
      expect(item.label, 'Update listing: Edited Bread');
      expect(item.body['expectedUpdatedAt'], '2026-12-20T10:05:00');
      expect(item.localImages, hasLength(1));
      expect(File(item.localImages.single).existsSync(), isTrue);

      final cached = (await cache.getListing('listing-1'))!;
      expect(cached.title, 'Edited Bread');
      expect(cached.quantityKg, 7);
      expect(cached.updatedAt, DateTime.parse('2026-12-20T10:05:00'));
    });

    test('updateListing queues when the photo upload fails offline',
        () async {
      await seedCache();
      final picked = await writeFakeImage(tempDir, 'edit.jpg');
      final repository = ListingRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      await repository.updateListing(
        'listing-1',
        body: {'title': 'Edited Bread'},
        localImagePaths: [picked],
      );

      final item = (await cache.getOutboxItems()).single;
      expect(item.operation, OutboxOperation.listingUpdate);
      expect(item.localImages, hasLength(1));
      expect(File(item.localImages.single).existsSync(), isTrue);
      expect(item.body['title'], 'Edited Bread');
      // The repository falls back to the cached updatedAt as precondition.
      expect(item.body['expectedUpdatedAt'], isNotNull);
      expect((await cache.getListing('listing-1'))!.title, 'Edited Bread');
    });

    test('updateListing retries once on 428 with the latest timestamp',
        () async {
      await seedCache();
      final requests = <http.Request>[];
      final api = apiWith((request) async {
        requests.add(request);
        if (request.method == 'PUT' && routeOf(request) == '/listings/listing-1') {
          final body = decodedBody(request);
          if (body['expectedUpdatedAt'] == '2026-12-20T10:05:00.000') {
            return errorResponse(
              status: 428,
              code: 'PRECONDITION_REQUIRED',
              message: 'expectedUpdatedAt is stale.',
            );
          }
          expect(body['expectedUpdatedAt'], '2026-12-23T12:00:00');
          return jsonResponse(
            listingJson(
              id: 'listing-1',
              title: 'Edited Bread',
              updatedAt: '2026-12-23T12:01:00',
            ),
          );
        }
        if (request.method == 'GET' && routeOf(request) == '/listings/listing-1') {
          return jsonResponse(
            listingJson(
              id: 'listing-1',
              title: 'Server Bread',
              updatedAt: '2026-12-23T12:00:00',
            ),
          );
        }
        return errorResponse(status: 404, code: 'NOT_FOUND');
      });
      final repository = ListingRepository(
        api,
        cache: () async => cache,
        outbox: outbox,
      );

      await repository.updateListing(
        'listing-1',
        body: {'title': 'Edited Bread'},
      );

      expect(requests.map((r) => '${r.method} ${routeOf(r)}'), [
        'PUT /listings/listing-1',
        'GET /listings/listing-1',
        'PUT /listings/listing-1',
      ]);
      final putKeys = requests
          .where((r) => r.method == 'PUT')
          .map((r) => r.headers['Idempotency-Key'])
          .toList();
      expect(putKeys, hasLength(2));
      expect(putKeys.first, isNotEmpty);
      expect(putKeys.first, putKeys.last);
      expect(await cache.getOutboxItems(), isEmpty);
      final cached = (await cache.getListing('listing-1'))!;
      expect(cached.title, 'Edited Bread');
      expect(cached.updatedAt, DateTime.parse('2026-12-23T12:01:00'));
    });

    test('updateListing surfaces a 409 and caches the server entity',
        () async {
      await seedCache();
      final serverCopy = listingJson(
        id: 'listing-1',
        title: 'Server Changed Bread',
        quantityKg: 9,
        updatedAt: '2026-12-23T12:00:00',
      );
      final api = apiWith((request) async {
        return errorResponse(
          status: 409,
          code: 'STALE_WRITE',
          message: 'Listing was changed elsewhere.',
          data: serverCopy,
        );
      });
      final repository = ListingRepository(
        api,
        cache: () async => cache,
        outbox: outbox,
      );

      await expectLater(
        repository.updateListing('listing-1', body: {'title': 'My Edit'}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.message, 'message', 'Listing was changed elsewhere.'),
        ),
      );

      // A conflict is not queued automatically.
      expect(await cache.getOutboxItems(), isEmpty);
      final cached = (await cache.getListing('listing-1'))!;
      expect(cached.title, 'Server Changed Bread');
      expect(cached.quantityKg, 9);
    });

    test('deleteListing queues with the cached precondition when offline',
        () async {
      await seedCache();
      final repository = ListingRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      await repository.deleteListing('mine-1');

      final item = (await cache.getOutboxItems()).single;
      expect(item.operation, OutboxOperation.listingDelete);
      expect(item.entityId, 'mine-1');
      expect(item.label, 'Delete listing: My Bread');
      expect(item.query['expectedUpdatedAt'], '2026-12-20T10:05:00.000');
      expect(item.idempotencyKey, isNotEmpty);
      expect(await cache.getListing('mine-1'), isNull);
    });

    test('deleteListing retries once on 428 using the fetched timestamp',
        () async {
      await seedCache();
      final requests = <http.Request>[];
      final api = apiWith((request) async {
        requests.add(request);
        if (request.method == 'DELETE' &&
            routeOf(request) == '/listings/mine-1') {
          final expected = request.url.queryParameters['expectedUpdatedAt'];
          if (expected != null && expected.isNotEmpty && requests.length == 1) {
            return errorResponse(status: 428, code: 'PRECONDITION_REQUIRED');
          }
          if (expected == '2026-12-23T12:00:00') {
            return http.Response('', 204);
          }
          return errorResponse(status: 428, code: 'PRECONDITION_REQUIRED');
        }
        if (request.method == 'GET' &&
            routeOf(request) == '/listings/mine-1') {
          return jsonResponse(
            listingJson(
              id: 'mine-1',
              title: 'My Bread',
              updatedAt: '2026-12-23T12:00:00',
            ),
          );
        }
        return errorResponse(status: 404, code: 'NOT_FOUND');
      });
      final repository = ListingRepository(
        api,
        cache: () async => cache,
        outbox: outbox,
      );

      await repository.deleteListing('mine-1');

      // The cached timestamp is already sent, so the first DELETE succeeds
      // only if it matches; the handler forces a 428 then expects the GET.
      expect(requests.map((r) => r.method), ['DELETE', 'GET', 'DELETE']);
      expect(
        requests
            .where((r) => r.method == 'DELETE')
            .map((r) => r.headers['Idempotency-Key'])
            .toSet(),
        hasLength(1),
      );
      expect(await cache.getOutboxItems(), isEmpty);
      expect(await cache.getListing('mine-1'), isNull);
    });
  });

  group('ClaimRepository offline writes', () {
    test('createClaim queues an optimistic temp-id claim', () async {
      await seedCache();
      final repository = ClaimRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      final claim = await repository.createClaim(
        listingId: 'listing-1',
        proposedPickupTime: DateTime.utc(2026, 12, 24, 14),
        message: 'We can collect.',
      );

      expect(claim.id, startsWith('local-claim-'));
      expect(claim.status, 'PENDING');
      expect(claim.listingId, 'listing-1');
      expect(claim.listingTitle, 'Fresh Bread');

      final item = (await cache.getOutboxItems()).single;
      expect(item.operation, OutboxOperation.claimCreate);
      expect(item.entityId, claim.id);
      expect(item.tempId, claim.id);
      expect(item.idempotencyKey, isNotEmpty);
      expect(item.body['listingId'], 'listing-1');
      expect(item.body['message'], 'We can collect.');
      expect((await cache.getClaim(claim.id!))!.status, 'PENDING');
    });

    test('claim status changes and ratings queue optimistically', () async {
      await seedCache();
      final repository = ClaimRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      final cancelled = await repository.cancelClaim('claim-1');
      expect(cancelled.status, 'CANCELLED');
      expect((await cache.getClaim('claim-1'))!.status, 'CANCELLED');

      final approved = await repository.approveClaim(
        claimId: 'claim-1',
        donorResponse: 'Collect at 3pm.',
      );
      expect(approved.status, 'APPROVED');
      expect(approved.donorResponse, 'Collect at 3pm.');
      expect((await cache.getClaim('claim-1'))!.status, 'APPROVED');

      final rejected = await repository.rejectClaim(
        claimId: 'claim-1',
        donorResponse: 'Already taken.',
      );
      expect(rejected.status, 'REJECTED');
      expect((await cache.getClaim('claim-1'))!.status, 'REJECTED');

      final completed = await repository.completeClaim('claim-1');
      expect(completed.status, 'COMPLETED');
      expect(completed.completedAt, isNotNull);
      expect((await cache.getClaim('claim-1'))!.status, 'COMPLETED');

      await repository.submitRating(
        claimId: 'claim-1',
        score: 5,
        comment: 'Smooth pickup.',
      );
      expect((await cache.getClaim('claim-1'))!.canRate, isFalse);

      final items = await cache.getOutboxItems();
      expect(
        items.map((i) => i.operation),
        [
          OutboxOperation.claimCancel,
          OutboxOperation.claimApprove,
          OutboxOperation.claimReject,
          OutboxOperation.claimComplete,
          OutboxOperation.ratingCreate,
        ],
      );
      expect(items.every((i) => i.idempotencyKey.isNotEmpty), isTrue);
      expect(items[1].body['donorResponse'], 'Collect at 3pm.');
      expect(items[2].body['donorResponse'], 'Already taken.');
      expect(items[4].body, {
        'claimId': 'claim-1',
        'score': 5,
        'comment': 'Smooth pickup.',
      });
      expect(items.map((i) => i.entityId).toSet(), {'claim-1'});
    });

    test('a rejected claim action is surfaced and never queued', () async {
      await seedCache();
      final api = apiWith((request) async {
        return errorResponse(
          status: 400,
          code: 'INVALID_CLAIM_STATE',
          message: 'Claim cannot be cancelled.',
        );
      });
      final repository = ClaimRepository(
        api,
        cache: () async => cache,
        outbox: outbox,
      );

      await expectLater(
        repository.cancelClaim('claim-1'),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'status', 400),
        ),
      );

      expect(await cache.getOutboxItems(), isEmpty);
      expect((await cache.getClaim('claim-1'))!.status, 'PENDING');
    });
  });

  group('NotificationRepository offline writes', () {
    test('markAsRead and markAllAsRead update the cache and queue', () async {
      await seedCache();
      final repository = NotificationRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      await repository.markAsRead('note-1');
      var notifications = (await cache.getNotifications())!;
      expect(
        notifications.firstWhere((n) => n.id == 'note-1').isRead,
        isTrue,
      );
      expect(
        notifications.firstWhere((n) => n.id == 'note-2').isRead,
        isFalse,
      );
      expect(await cache.getUnreadCount(), 1);

      await repository.markAllAsRead();
      notifications = (await cache.getNotifications())!;
      expect(notifications.every((n) => n.isRead), isTrue);
      expect(await cache.getUnreadCount(), 0);

      final items = await cache.getOutboxItems();
      expect(
        items.map((i) => i.operation),
        [
          OutboxOperation.notificationRead,
          OutboxOperation.notificationReadAll,
        ],
      );
      expect(items.first.entityId, 'note-1');
      expect(items.first.idempotencyKey, isNotEmpty);
      expect(items.last.idempotencyKey, isNotEmpty);
    });
  });

  group('Profile and NGO offline writes', () {
    test('donor and NGO updates patch cached profiles and queue', () async {
      await seedCache();
      final profileRepository = ProfileRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );
      final ngoRepository = NgoRepository(
        offlineApi(),
        cache: () async => cache,
        outbox: outbox,
      );

      final donor = await profileRepository.updateDonorProfile(
        id: 'donor-1',
        orgName: 'Offline Bakery',
        orgType: 'BAKERY',
        address: '12 Main Road',
        contactPerson: 'Thandi',
      );
      expect(donor.orgName, 'Offline Bakery');
      expect((await cache.getDonorProfile())!.orgName, 'Offline Bakery');

      final ngo = await ngoRepository.updateProfile(
        id: 'ngo-1',
        orgName: 'Offline Kitchen',
        regNumber: 'NGO-123',
        address: '5 Church Street',
      );
      expect(ngo.orgName, 'Offline Kitchen');
      expect((await cache.getNgoProfile())!.orgName, 'Offline Kitchen');

      final items = await cache.getOutboxItems();
      expect(
        items.map((i) => i.operation),
        [
          OutboxOperation.donorProfileUpdate,
          OutboxOperation.ngoProfileUpdate,
        ],
      );
      expect(items.first.entityId, 'donor-1');
      expect(items.first.body['orgName'], 'Offline Bakery');
      expect(items.last.entityId, 'ngo-1');
      expect(items.last.body['orgName'], 'Offline Kitchen');
      expect(items.every((i) => i.idempotencyKey.isNotEmpty), isTrue);
    });

    test('validation errors from profile updates are not queued', () async {
      await seedCache();
      final api = apiWith((request) async {
        return errorResponse(
          status: 400,
          code: 'VALIDATION_ERROR',
          message: 'Organisation name is required.',
        );
      });
      final repository = ProfileRepository(
        api,
        cache: () async => cache,
        outbox: outbox,
      );

      await expectLater(
        repository.updateDonorProfile(
          id: 'donor-1',
          orgName: '',
          orgType: 'BAKERY',
          address: '12 Main Road',
          contactPerson: 'Thandi',
        ),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'status', 400),
        ),
      );

      expect(await cache.getOutboxItems(), isEmpty);
      expect((await cache.getDonorProfile())!.orgName, 'Local Bakery');
    });
  });
}
