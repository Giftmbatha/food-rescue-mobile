import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/data/cache/app_database.dart';
import 'package:food_rescue_mobile/data/cache/local_cache.dart';
import 'package:food_rescue_mobile/models/outbox_model.dart';
import 'package:food_rescue_mobile/models/sync_snapshot_model.dart';
import 'package:food_rescue_mobile/services/api_service.dart';
import 'package:food_rescue_mobile/services/outbox_service.dart';
import 'package:food_rescue_mobile/services/sync_coordinator.dart';

import 'support/cache_test_data.dart';
import 'support/outbox_test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;
  late LocalCache cache;
  late Directory tempDir;
  late FakeConnectivityService connectivity;
  late OutboxService outbox;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'access-token',
      'refresh_token': 'refresh-token',
    });
    ApiService.resetRefreshState();
    database = AppDatabase(NativeDatabase.memory());
    cache = LocalCache(database);
    tempDir = await Directory.systemTemp.createTemp('food_rescue_coordinator');
    connectivity = FakeConnectivityService(online: true);
    outbox = OutboxService(
      cache: () async => cache,
      connectivity: connectivity,
      outboxDirectory: () async => tempDir,
    );
    now = DateTime.utc(2026, 12, 23, 10);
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

  SyncCoordinator buildCoordinator(
    ApiService api, {
    Future<void> Function()? onSynced,
    DateTime Function()? clock,
    Duration Function(int attempts)? backoff,
  }) {
    final coordinator = SyncCoordinator(
      api: api,
      cacheLookup: () async => cache,
      outbox: outbox,
      connectivity: connectivity,
      onSynced: onSynced,
      clock: clock ?? () => now,
      backoff: backoff,
    );
    addTearDown(coordinator.dispose);
    return coordinator;
  }

  Future<void> seedListings({
    String title = 'Fresh Bread',
    String? updatedAt = '2026-12-23T10:00:00',
    String id = 'listing-1',
  }) async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [
            listingJson(id: id, title: title, updatedAt: updatedAt),
          ],
          myListings: [
            listingJson(id: id, title: title, updatedAt: updatedAt),
          ],
          nearbyListings: const [],
          claims: const [],
          notifications: const [],
          unreadNotificationCount: 0,
          includeProfiles: false,
        ),
      ),
    );
  }

  Map<String, dynamic> decodedBody(http.Request request) {
    return jsonDecode(request.body) as Map<String, dynamic>;
  }

  test('drains the queue FIFO with stable idempotency keys', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: const [],
          myListings: const [],
          nearbyListings: const [],
          claims: const [],
          notifications: [
            notificationJson(id: 'note-1', isRead: false),
            notificationJson(id: 'note-2', isRead: false),
          ],
          unreadNotificationCount: 2,
        ),
      ),
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-note-1',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.ratingCreate,
      entityId: 'claim-1',
      label: 'Rate claim',
      payload: {
        'body': {'claimId': 'claim-1', 'score': 5},
      },
      idempotencyKey: 'key-rating',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.donorProfileUpdate,
      entityId: 'donor-1',
      label: 'Update profile',
      payload: {
        'body': {'orgName': 'New Bakery'},
      },
      idempotencyKey: 'key-donor',
    );

    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      switch (routeOf(request)) {
        case '/notifications/note-1/read':
          return jsonResponse(notificationJson(id: 'note-1', isRead: true));
        case '/ratings':
          return jsonResponse({'id': 'rating-1'}, status: 201);
        case '/donors/donor-1':
          return jsonResponse({
            ...donorProfileJson(),
            'orgName': 'New Bakery',
          });
        default:
          return errorResponse(status: 404, code: 'NOT_FOUND');
      }
    });

    var syncedCallbacks = 0;
    final coordinator = buildCoordinator(
      api,
      onSynced: () async {
        syncedCallbacks++;
      },
    );

    final result = await coordinator.sync(force: true);

    expect(result.synced, 3);
    expect(result.failed, 0);
    expect(result.pending, 0);
    expect(result.isComplete, isTrue);

    expect(requests.map((r) => '${r.method} ${routeOf(r)}'), [
      'PUT /notifications/note-1/read',
      'POST /ratings',
      'PUT /donors/donor-1',
    ]);
    expect(
      requests.map((r) => r.headers['Idempotency-Key']),
      ['key-note-1', 'key-rating', 'key-donor'],
    );
    expect(decodedBody(requests[1])['score'], 5);

    expect(await cache.getOutboxItems(), isEmpty);
    expect(
      (await cache.getNotifications())!
          .firstWhere((n) => n.id == 'note-1')
          .isRead,
      isTrue,
    );
    expect((await cache.getDonorProfile())!.orgName, 'New Bakery');
    expect(syncedCallbacks, 1);
  });

  test('concurrent sync calls share a single in-flight run', () async {
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-1',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-2',
      label: 'Read note 2',
      payload: const {},
      idempotencyKey: 'key-2',
    );

    final started = Completer<void>();
    final release = Completer<void>();
    var noteOneCalls = 0;
    final api = apiWith((request) async {
      if (routeOf(request) == '/notifications/note-1/read') {
        noteOneCalls++;
        if (!started.isCompleted) started.complete();
        await release.future;
        return jsonResponse(notificationJson(id: 'note-1', isRead: true));
      }
      if (routeOf(request) == '/notifications/note-2/read') {
        return jsonResponse(notificationJson(id: 'note-2', isRead: true));
      }
      return errorResponse(status: 404, code: 'NOT_FOUND');
    });
    final coordinator = buildCoordinator(api);

    final first = coordinator.sync(force: true);
    final second = coordinator.sync(force: true);

    await started.future;
    expect(noteOneCalls, 1);
    release.complete();

    final results = await Future.wait([first, second]);
    expect(results[0].synced, 2);
    expect(results[1].synced, 2);
    expect(noteOneCalls, 1);
    expect(await cache.getOutboxItems(), isEmpty);
  });

  test('does not send while offline unless forced', () async {
    connectivity.setOnline(false);
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-1',
    );

    var calls = 0;
    final api = apiWith((request) async {
      calls++;
      return jsonResponse(notificationJson(id: 'note-1', isRead: true));
    });
    final coordinator = buildCoordinator(api);

    final offlineResult = await coordinator.sync();
    expect(offlineResult.synced, 0);
    expect(offlineResult.pending, 1);
    expect(calls, 0);

    final forcedResult = await coordinator.sync(force: true);
    expect(forcedResult.synced, 1);
    expect(calls, 1);
    expect(await cache.getOutboxItems(), isEmpty);
  });

  test('428 on a listing update fills expectedUpdatedAt and retries once',
      () async {
    await seedListings(updatedAt: '2026-12-23T10:00:00');
    await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'listing-1',
      label: 'Update listing',
      payload: {
        'body': {'title': 'My Edit'},
      },
      idempotencyKey: 'key-update',
    );

    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      if (request.method == 'PUT' && routeOf(request) == '/listings/listing-1') {
        if (requests.length == 1) {
          return errorResponse(
            status: 428,
            code: 'PRECONDITION_REQUIRED',
            message: 'expectedUpdatedAt is required.',
          );
        }
        return jsonResponse(
          listingJson(
            id: 'listing-1',
            title: 'My Edit',
            updatedAt: '2026-12-23T11:00:00',
          ),
        );
      }
      return errorResponse(status: 404, code: 'NOT_FOUND');
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(result.synced, 1);
    expect(result.failed, 0);
    expect(requests, hasLength(2));
    expect(requests.every((r) => r.method == 'PUT'), isTrue);
    expect(
      requests.map((r) => r.headers['Idempotency-Key']),
      ['key-update', 'key-update'],
    );
    expect(
      decodedBody(requests.first).containsKey('expectedUpdatedAt'),
      isFalse,
    );
    expect(
      decodedBody(requests.last)['expectedUpdatedAt'],
      '2026-12-23T10:00:00.000',
    );
    expect(await cache.getOutboxItems(), isEmpty);
    final cached = (await cache.getListing('listing-1'))!;
    expect(cached.title, 'My Edit');
    expect(cached.updatedAt, DateTime.parse('2026-12-23T11:00:00'));
  });

  test('428 resolves expectedUpdatedAt from GET when the cache has none',
      () async {
    await seedListings(updatedAt: null);
    await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'listing-1',
      label: 'Update listing',
      payload: {
        'body': {'title': 'My Edit'},
      },
      idempotencyKey: 'key-update',
    );

    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      if (request.method == 'PUT' && routeOf(request) == '/listings/listing-1') {
        final body = decodedBody(request);
        if (!body.containsKey('expectedUpdatedAt')) {
          return errorResponse(status: 428, code: 'PRECONDITION_REQUIRED');
        }
        return jsonResponse(
          listingJson(
            id: 'listing-1',
            title: 'My Edit',
            updatedAt: '2026-12-23T12:00:00',
          ),
        );
      }
      if (request.method == 'GET' && routeOf(request) == '/listings/listing-1') {
        return jsonResponse(
          listingJson(
            id: 'listing-1',
            title: 'Fresh Bread',
            updatedAt: '2026-12-23T09:00:00',
          ),
        );
      }
      return errorResponse(status: 404, code: 'NOT_FOUND');
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(result.synced, 1);
    expect(requests.map((r) => '${r.method} ${routeOf(r)}'), [
      'PUT /listings/listing-1',
      'GET /listings/listing-1',
      'PUT /listings/listing-1',
    ]);
    expect(
      decodedBody(requests.last)['expectedUpdatedAt'],
      '2026-12-23T09:00:00',
    );
  });

  test('a second 428 fails the item permanently without another retry',
      () async {
    await seedListings(updatedAt: '2026-12-23T10:00:00');
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'listing-1',
      label: 'Update listing',
      payload: {
        'body': {'title': 'My Edit'},
      },
      idempotencyKey: 'key-update',
    );

    var calls = 0;
    final api = apiWith((request) async {
      calls++;
      return errorResponse(
        status: 428,
        code: 'PRECONDITION_REQUIRED',
        message: 'Precondition required.',
      );
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(calls, 2);
    expect(result.synced, 0);
    expect(result.failed, 1);
    expect(result.pending, 0);
    final stored = (await cache.getOutboxItem(item.id))!;
    expect(stored.status, OutboxStatus.failed);
    expect(stored.errorCode, OutboxErrorCode.preconditionRequired);
    expect(stored.lastError, 'Precondition required.');
  });

  test('428 on a listing delete fills the query precondition and retries',
      () async {
    await seedListings(
      id: 'mine-1',
      title: 'My Bread',
      updatedAt: '2026-12-23T10:00:00',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.listingDelete,
      entityId: 'mine-1',
      label: 'Delete listing',
      payload: {
        'query': const <String, dynamic>{},
      },
      idempotencyKey: 'key-delete',
    );

    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      if (request.method == 'DELETE' && routeOf(request) == '/listings/mine-1') {
        if (request.url.queryParameters['expectedUpdatedAt'] == null) {
          return errorResponse(status: 428, code: 'PRECONDITION_REQUIRED');
        }
        return http.Response('', 204);
      }
      return errorResponse(status: 404, code: 'NOT_FOUND');
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(result.synced, 1);
    expect(requests, hasLength(2));
    expect(
      requests.first.url.queryParameters.containsKey('expectedUpdatedAt'),
      isFalse,
    );
    expect(
      requests.last.url.queryParameters['expectedUpdatedAt'],
      '2026-12-23T10:00:00.000',
    );
    expect(
      requests.map((r) => r.headers['Idempotency-Key']),
      ['key-delete', 'key-delete'],
    );
    expect(await cache.getOutboxItems(), isEmpty);
    expect(await cache.getListing('mine-1'), isNull);
  });

  test('409 STALE_WRITE keeps the server entity and fails the edit for review',
      () async {
    await seedListings(title: 'Server Title');
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'listing-1',
      label: 'Update listing: My Edit',
      payload: {
        'body': {
          'title': 'My Edit',
          'expectedUpdatedAt': '2026-12-20T10:05:00',
        },
      },
      idempotencyKey: 'key-conflict',
    );

    final serverCopy = listingJson(
      id: 'listing-1',
      title: 'Server Title',
      quantityKg: 8,
      updatedAt: '2026-12-23T12:00:00',
    );
    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      return errorResponse(
        status: 409,
        code: 'STALE_WRITE',
        message: 'Listing was changed elsewhere.',
        data: serverCopy,
      );
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(requests, hasLength(1));
    expect(result.synced, 0);
    expect(result.failed, 1);
    expect(result.pending, 0);

    final stored = (await cache.getOutboxItem(item.id))!;
    expect(stored.status, OutboxStatus.failed);
    expect(stored.isConflict, isTrue);
    expect(stored.errorCode, OutboxErrorCode.staleWrite);
    expect(stored.lastError, 'Listing was changed elsewhere.');
    expect(stored.conflictPayload!['title'], 'Server Title');

    final cached = (await cache.getListing('listing-1'))!;
    expect(cached.title, 'Server Title');
    expect(cached.quantityKg, 8);
    expect(cached.updatedAt, DateTime.parse('2026-12-23T12:00:00'));
  });

  test('other 4xx responses fail permanently and the run continues', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: const [],
          myListings: const [],
          nearbyListings: const [],
          claims: const [],
          notifications: [
            notificationJson(id: 'note-1', isRead: false),
            notificationJson(id: 'note-2', isRead: false),
          ],
          unreadNotificationCount: 2,
        ),
      ),
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-1',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-2',
      label: 'Read note 2',
      payload: const {},
      idempotencyKey: 'key-2',
    );

    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      if (routeOf(request) == '/notifications/note-1/read') {
        return errorResponse(
          status: 404,
          code: 'NOTIFICATION_NOT_FOUND',
          message: 'Notification not found.',
        );
      }
      return jsonResponse(notificationJson(id: 'note-2', isRead: true));
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(requests, hasLength(2));
    expect(result.synced, 1);
    expect(result.failed, 1);
    expect(result.pending, 0);

    final remaining = await cache.getOutboxItems();
    expect(remaining, hasLength(1));
    expect(remaining.single.entityId, 'note-1');
    expect(remaining.single.status, OutboxStatus.failed);
    expect(remaining.single.errorCode, 'NOTIFICATION_NOT_FOUND');
    expect(remaining.single.lastError, 'Notification not found.');
    expect(
      (await cache.getNotifications())!
          .firstWhere((n) => n.id == 'note-2')
          .isRead,
      isTrue,
    );
  });

  test('5xx backs off, stops the run and resumes after the window', () async {
    final first = await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-1',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-2',
      label: 'Read note 2',
      payload: const {},
      idempotencyKey: 'key-2',
    );

    var failFirst = true;
    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      if (routeOf(request) == '/notifications/note-1/read' && failFirst) {
        return errorResponse(
          status: 503,
          code: 'SERVICE_UNAVAILABLE',
          message: 'Try again soon.',
        );
      }
      final id = routeOf(request).split('/')[2];
      return jsonResponse(notificationJson(id: id, isRead: true));
    });
    final coordinator = buildCoordinator(
      api,
      backoff: (_) => const Duration(seconds: 30),
    );

    final firstResult = await coordinator.sync(force: true);

    expect(firstResult.synced, 0);
    expect(firstResult.failed, 0);
    expect(firstResult.pending, 2);
    expect(requests, hasLength(1));

    final stored = (await cache.getOutboxItem(first.id))!;
    expect(stored.status, OutboxStatus.pending);
    expect(stored.attempts, 1);
    expect(stored.errorCode, OutboxErrorCode.server);
    expect(stored.lastError, 'Try again soon.');
    expect(stored.nextAttemptAt, now.add(const Duration(seconds: 30)));

    // Still inside the backoff window: nothing is sent.
    await coordinator.sync();
    expect(requests, hasLength(1));

    // After the window the run drains both rows with the same keys.
    failFirst = false;
    now = now.add(const Duration(seconds: 31));
    final secondResult = await coordinator.sync();
    expect(secondResult.synced, 2);
    expect(secondResult.pending, 0);
    expect(requests, hasLength(3));
    expect(
      requests.where((r) => r.headers['Idempotency-Key'] == 'key-1'),
      hasLength(2),
    );
    expect(await cache.getOutboxItems(), isEmpty);
  });

  test('network failures stay pending with a network error code', () async {
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-1',
    );

    var offline = true;
    final api = apiWith((request) async {
      if (offline) {
        throw const SocketException('offline');
      }
      return jsonResponse(notificationJson(id: 'note-1', isRead: true));
    });
    final coordinator = buildCoordinator(api);

    final firstResult = await coordinator.sync(force: true);
    expect(firstResult.pending, 1);
    expect(firstResult.failed, 0);

    final stored = (await cache.getOutboxItem(item.id))!;
    expect(stored.status, OutboxStatus.pending);
    expect(stored.attempts, 1);
    expect(stored.errorCode, OutboxErrorCode.network);
    expect(stored.lastError, 'Unable to connect to the server.');

    offline = false;
    final secondResult = await coordinator.sync(force: true);
    expect(secondResult.synced, 1);
    expect(await cache.getOutboxItems(), isEmpty);
  });

  test('401 leaves the item pending and stops the run', () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'access-token',
    });
    ApiService.resetRefreshState();
    final first = await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-1',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-2',
      label: 'Read note 2',
      payload: const {},
      idempotencyKey: 'key-2',
    );

    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      return errorResponse(
        status: 401,
        code: 'UNAUTHORIZED',
        message: 'Session expired.',
      );
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(requests, hasLength(1));
    expect(result.synced, 0);
    expect(result.failed, 0);
    expect(result.pending, 2);

    final stored = (await cache.getOutboxItem(first.id))!;
    expect(stored.status, OutboxStatus.pending);
    expect(stored.attempts, 1);
    expect(stored.lastError, 'Session expired.');
  });

  test('temp listing ids are remapped across queued claims and edits',
      () async {
    final queued = await outbox.queueListingCreate(
      cache: cache,
      idempotencyKey: 'key-create',
      tempId: 'local-listing-1',
      body: {
        'title': 'Offline Bread',
        'category': 'BAKERY',
        'quantityKg': 5.0,
        'expiryDate': '2026-12-30T18:00:00',
        'pickupAddress': '1 Side Street',
        'pickupWindow': '14:00 - 16:00',
      },
      title: 'Offline Bread',
      sourceImagePaths: const [],
    );
    final claim = await outbox.queueClaimCreate(
      cache: cache,
      idempotencyKey: 'key-claim',
      listingId: 'local-listing-1',
      proposedPickupTime: DateTime.utc(2026, 12, 24, 14),
    );
    await outbox.queueListingUpdate(
      cache: cache,
      idempotencyKey: 'key-update',
      listingId: 'local-listing-1',
      body: {
        'title': 'Edited Offline Bread',
        'quantityKg': 6.0,
      },
      sourceImagePaths: const [],
    );

    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      switch ('${request.method} ${routeOf(request)}') {
        case 'POST /listings':
          return jsonResponse(
            listingJson(
              id: 'server-listing-1',
              title: 'Offline Bread',
              updatedAt: '2026-12-23T12:00:00',
            ),
          );
        case 'POST /claims':
          expect(
            decodedBody(request)['listingId'],
            'server-listing-1',
          );
          return jsonResponse(
            claimJson(
              id: 'claim-server-1',
              listingId: 'server-listing-1',
              listingTitle: 'Offline Bread',
            ),
          );
        case 'PUT /listings/server-listing-1':
          expect(decodedBody(request)['title'], 'Edited Offline Bread');
          expect(
            decodedBody(request)['expectedUpdatedAt'],
            '2026-12-23T12:00:00',
          );
          return jsonResponse(
            listingJson(
              id: 'server-listing-1',
              title: 'Edited Offline Bread',
              quantityKg: 6.0,
              updatedAt: '2026-12-23T12:05:00',
            ),
          );
        default:
          return errorResponse(status: 404, code: 'NOT_FOUND');
      }
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(result.synced, 3);
    expect(result.failed, 0);
    expect(result.pending, 0);
    expect(requests.map((r) => '${r.method} ${routeOf(r)}'), [
      'POST /listings',
      'POST /claims',
      'PUT /listings/server-listing-1',
    ]);
    expect(
      requests.map((r) => r.headers['Idempotency-Key']),
      ['key-create', 'key-claim', 'key-update'],
    );
    expect(decodedBody(requests.first).containsKey('expectedUpdatedAt'), isFalse);

    expect(await cache.getOutboxItems(), isEmpty);
    expect(await cache.getListing('local-listing-1'), isNull);
    expect(await cache.getClaim(claim.id!), isNull);

    final mine = (await cache.getMyListings())!;
    expect(mine.single.id, 'server-listing-1');
    expect(mine.single.title, 'Edited Offline Bread');

    final cachedClaim = (await cache.getClaim('claim-server-1'))!;
    expect(cachedClaim.listingId, 'server-listing-1');

    // The optimistic promise/temp row for the create is gone too.
    expect(queued.listing.id, 'local-listing-1');
  });

  test('a dependent action fails when its offline create fails', () async {
    await outbox.queueListingCreate(
      cache: cache,
      idempotencyKey: 'key-create',
      tempId: 'local-listing-1',
      body: {
        'title': 'Offline Bread',
        'category': 'BAKERY',
        'quantityKg': 5.0,
        'expiryDate': '2026-12-30T18:00:00',
        'pickupAddress': '1 Side Street',
        'pickupWindow': '14:00 - 16:00',
      },
      title: 'Offline Bread',
      sourceImagePaths: const [],
    );
    await outbox.queueClaimCreate(
      cache: cache,
      idempotencyKey: 'key-claim',
      listingId: 'local-listing-1',
      proposedPickupTime: DateTime.utc(2026, 12, 24, 14),
    );

    final requests = <http.Request>[];
    final api = apiWith((request) async {
      requests.add(request);
      return errorResponse(
        status: 400,
        code: 'VALIDATION_ERROR',
        message: 'Listing could not be created.',
      );
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    // Only the create is sent; the claim never references a temp server id.
    expect(requests, hasLength(1));
    expect(routeOf(requests.single), '/listings');
    expect(result.synced, 0);
    expect(result.failed, 2);
    expect(result.pending, 0);

    final items = await cache.getOutboxItems();
    expect(items, hasLength(2));
    expect(items.first.status, OutboxStatus.failed);
    expect(items.first.errorCode, 'VALIDATION_ERROR');
    expect(items.last.status, OutboxStatus.failed);
    expect(items.last.errorCode, OutboxErrorCode.dependency);
    expect(
      items.last.lastError,
      'The item this action depends on failed to sync.',
    );
  });

  test('a dependent action fails when its create is no longer queued',
      () async {
    await outbox.queueListingCreate(
      cache: cache,
      idempotencyKey: 'key-create',
      tempId: 'local-listing-1',
      body: {
        'title': 'Offline Bread',
        'category': 'BAKERY',
        'quantityKg': 5.0,
        'expiryDate': '2026-12-30T18:00:00',
        'pickupAddress': '1 Side Street',
        'pickupWindow': '14:00 - 16:00',
      },
      title: 'Offline Bread',
      sourceImagePaths: const [],
    );
    final claim = await outbox.queueClaimCreate(
      cache: cache,
      idempotencyKey: 'key-claim',
      listingId: 'local-listing-1',
      proposedPickupTime: DateTime.utc(2026, 12, 24, 14),
    );
    final items = await cache.getOutboxItems();
    await cache.removeOutboxItem(items.first.id);

    var calls = 0;
    final api = apiWith((request) async {
      calls++;
      return jsonResponse({});
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(calls, 0);
    expect(result.failed, 1);
    final stored = (await cache.getOutboxItems()).single;
    expect(stored.entityId, claim.id);
    expect(stored.errorCode, OutboxErrorCode.dependency);
    expect(
      stored.lastError,
      'The item this action depends on is no longer queued.',
    );
  });

  test('staged photos upload first, persist keys and replay the same payload',
      () async {
    final picked = await writeFakeImage(tempDir, 'meal.jpg');
    final queued = await outbox.queueListingCreate(
      cache: cache,
      idempotencyKey: 'key-photo',
      tempId: 'local-listing-1',
      body: {
        'title': 'Photo Bread',
        'category': 'BAKERY',
        'quantityKg': 5.0,
        'expiryDate': '2026-12-30T18:00:00',
        'pickupAddress': '1 Side Street',
        'pickupWindow': '14:00 - 16:00',
      },
      title: 'Photo Bread',
      sourceImagePaths: [picked],
      imageCaptions: const ['Fresh from the oven'],
    );
    final stagedPath = queued.item.localImages.single;
    expect(File(stagedPath).existsSync(), isTrue);

    final uploads = <http.Request>[];
    final listingPosts = <http.Request>[];
    var failListingOnce = true;
    final api = apiWith((request) async {
      if (routeOf(request) == '/images/upload') {
        uploads.add(request);
        return jsonResponse({'objectKey': 'listings/meal-abc.jpg'});
      }
      if (request.method == 'POST' && routeOf(request) == '/listings') {
        listingPosts.add(request);
        if (failListingOnce) {
          failListingOnce = false;
          return errorResponse(
            status: 500,
            code: 'INTERNAL_ERROR',
            message: 'Server error.',
          );
        }
        return jsonResponse(
          listingJson(
            id: 'server-listing-1',
            title: 'Photo Bread',
            updatedAt: '2026-12-23T12:00:00',
          ),
        );
      }
      return errorResponse(status: 404, code: 'NOT_FOUND');
    });
    final coordinator = buildCoordinator(api);

    final firstResult = await coordinator.sync(force: true);
    expect(firstResult.pending, 1);
    expect(uploads, hasLength(1));
    expect(
      uploads.single.headers['Idempotency-Key'],
      'key-photo',
    );
    expect(listingPosts, hasLength(1));
    expect(decodedBody(listingPosts.single)['imageObjectKeys'],
        ['listings/meal-abc.jpg']);
    expect(decodedBody(listingPosts.single)['imageCaptions'],
        ['Fresh from the oven']);
    // The staged copy is cleaned up once its object key is persisted.
    expect(File(stagedPath).existsSync(), isFalse);

    final stored = (await cache.getOutboxItems()).single;
    expect(stored.payload['localImages'], isEmpty);
    expect(stored.body['imageObjectKeys'], ['listings/meal-abc.jpg']);
    expect(stored.status, OutboxStatus.pending);

    final secondResult = await coordinator.sync(force: true);
    expect(secondResult.synced, 1);
    expect(uploads, hasLength(1));
    expect(listingPosts, hasLength(2));
    expect(
      listingPosts.map((r) => r.headers['Idempotency-Key']),
      ['key-photo', 'key-photo'],
    );
    expect(
      decodedBody(listingPosts.first)['imageObjectKeys'],
      decodedBody(listingPosts.last)['imageObjectKeys'],
    );
    expect(await cache.getOutboxItems(), isEmpty);
    expect(await cache.getListing('local-listing-1'), isNull);
    expect((await cache.getListing('server-listing-1'))!.title,
        'Photo Bread');
  });

  test('a failed upload keeps staged media for the next attempt', () async {
    final picked = await writeFakeImage(tempDir, 'meal.jpg');
    final queued = await outbox.queueListingCreate(
      cache: cache,
      idempotencyKey: 'key-photo',
      tempId: 'local-listing-1',
      body: {
        'title': 'Photo Bread',
        'category': 'BAKERY',
        'quantityKg': 5.0,
        'expiryDate': '2026-12-30T18:00:00',
        'pickupAddress': '1 Side Street',
        'pickupWindow': '14:00 - 16:00',
      },
      title: 'Photo Bread',
      sourceImagePaths: [picked],
    );
    final stagedPath = queued.item.localImages.single;

    var uploadOffline = true;
    var listingCalls = 0;
    final api = apiWith((request) async {
      if (routeOf(request) == '/images/upload') {
        if (uploadOffline) {
          throw const SocketException('offline');
        }
        return jsonResponse({'objectKey': 'listings/meal-abc.jpg'});
      }
      if (request.method == 'POST' && routeOf(request) == '/listings') {
        listingCalls++;
        return jsonResponse(
          listingJson(
            id: 'server-listing-1',
            title: 'Photo Bread',
            updatedAt: '2026-12-23T12:00:00',
          ),
        );
      }
      return errorResponse(status: 404, code: 'NOT_FOUND');
    });
    final coordinator = buildCoordinator(api, backoff: (_) => Duration.zero);

    final firstResult = await coordinator.sync(force: true);
    expect(firstResult.pending, 1);
    expect(listingCalls, 0);
    expect(File(stagedPath).existsSync(), isTrue);
    var stored = (await cache.getOutboxItems()).single;
    expect(stored.localImages, [stagedPath]);
    expect(stored.errorCode, OutboxErrorCode.network);

    uploadOffline = false;
    final secondResult = await coordinator.sync(force: true);
    expect(secondResult.synced, 1);
    expect(listingCalls, 1);
    expect(File(stagedPath).existsSync(), isFalse);
    expect(await cache.getOutboxItems(), isEmpty);
  });

  test('recovers an interrupted syncing row before draining', () async {
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-1',
    );
    await cache.markOutboxSyncing(item.id);

    var calls = 0;
    final api = apiWith((request) async {
      calls++;
      return jsonResponse(notificationJson(id: 'note-1', isRead: true));
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(calls, 1);
    expect(result.synced, 1);
    expect(await cache.getOutboxItems(), isEmpty);
  });

  test('onSynced only fires once every queued row is gone', () async {
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-1',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-2',
      label: 'Read note 2',
      payload: const {},
      idempotencyKey: 'key-2',
    );

    var failSecond = true;
    final api = apiWith((request) async {
      final id = routeOf(request).split('/')[2];
      if (id == 'note-2' && failSecond) {
        return errorResponse(
          status: 500,
          code: 'INTERNAL_ERROR',
          message: 'Server error.',
        );
      }
      return jsonResponse(notificationJson(id: id, isRead: true));
    });
    var syncedCallbacks = 0;
    final coordinator = buildCoordinator(
      api,
      onSynced: () async {
        syncedCallbacks++;
      },
      backoff: (_) => Duration.zero,
    );

    final firstResult = await coordinator.sync(force: true);
    expect(firstResult.synced, 1);
    expect(firstResult.pending, 1);
    expect(syncedCallbacks, 0);

    failSecond = false;
    final secondResult = await coordinator.sync(force: true);
    expect(secondResult.synced, 1);
    expect(secondResult.pending, 0);
    expect(syncedCallbacks, 1);
  });

  test('start() drains the queue when connectivity is restored', () async {
    connectivity.setOnline(false);
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Read note 1',
      payload: const {},
      idempotencyKey: 'key-reconnect',
    );

    final requested = Completer<http.Request>();
    final api = apiWith((request) async {
      if (!requested.isCompleted) requested.complete(request);
      return jsonResponse(notificationJson(id: 'note-1', isRead: true));
    });
    final coordinator = buildCoordinator(api);
    coordinator.start();

    connectivity.setOnline(true);

    final request = await requested.future.timeout(const Duration(seconds: 5));
    expect(routeOf(request), '/notifications/note-1/read');
    expect(request.headers['Idempotency-Key'], 'key-reconnect');

    // Let the success path clear the row before the test tears down.
    for (var i = 0; i < 50; i++) {
      if ((await cache.getOutboxItems()).isEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(await cache.getOutboxItems(), isEmpty);
  });

  test('429 is transient and does not mark the item failed', () async {
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.ratingCreate,
      entityId: 'claim-1',
      label: 'Rate claim',
      payload: {
        'body': {'claimId': 'claim-1', 'score': 4},
      },
      idempotencyKey: 'key-rating',
    );
    final api = apiWith((request) async {
      return errorResponse(
        status: 429,
        code: 'TOO_MANY_REQUESTS',
        message: 'Slow down.',
      );
    });
    final coordinator = buildCoordinator(api);

    final result = await coordinator.sync(force: true);

    expect(result.synced, 0);
    expect(result.failed, 0);
    expect(result.pending, 1);
    final stored = (await cache.getOutboxItem(item.id))!;
    expect(stored.status, OutboxStatus.pending);
    expect(stored.attempts, 1);
    expect(stored.errorCode, OutboxErrorCode.network);
    expect(stored.lastError, 'Slow down.');
  });
}
