import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/core/theme/app_theme.dart';
import 'package:food_rescue_mobile/data/cache/app_database.dart';
import 'package:food_rescue_mobile/data/cache/local_cache.dart';
import 'package:food_rescue_mobile/models/outbox_model.dart';
import 'package:food_rescue_mobile/models/sync_snapshot_model.dart';
import 'package:food_rescue_mobile/providers/cache_provider.dart';
import 'package:food_rescue_mobile/providers/connectivity_provider.dart';
import 'package:food_rescue_mobile/providers/outbox_provider.dart';
import 'package:food_rescue_mobile/providers/sync_repository_provider.dart';
import 'package:food_rescue_mobile/repositories/sync_repository.dart';
import 'package:food_rescue_mobile/screens/donor/sync_queue_screen.dart';
import 'package:food_rescue_mobile/services/api_service.dart';
import 'package:food_rescue_mobile/services/outbox_service.dart';
import 'package:food_rescue_mobile/services/sync_coordinator.dart';

import 'support/cache_test_data.dart';
import 'support/outbox_test_utils.dart';

/// Widget tests run inside a fake-async zone, so background snapshot pulls are
/// stubbed out instead of leaving an in-flight HTTP request behind.
class _NoopSyncRepository extends SyncRepository {
  _NoopSyncRepository(super.api, {super.cache});

  @override
  Future<bool> refreshCache({
    double? latitude,
    double? longitude,
    double? distanceMeters,
  }) async {
    return true;
  }
}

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
    tempDir = await Directory.systemTemp.createTemp('food_rescue_queue_ui');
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

  Future<void> seedListing({
    String title = 'Server Title',
    double quantityKg = 8,
    String updatedAt = '2026-12-23T10:00:00',
  }) async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: const [],
          myListings: [
            listingJson(
              id: 'listing-1',
              title: title,
              quantityKg: quantityKg,
              updatedAt: updatedAt,
            ),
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

  Widget buildApp({SyncCoordinator? coordinator}) {
    final failingApi = ApiService(
      client: MockClient((_) async => throw const SocketException('offline')),
      tokenStorage: TokenStorage(),
    );
    final resolvedCoordinator = coordinator ??
        SyncCoordinator(
          api: failingApi,
          cacheLookup: () async => cache,
          outbox: outbox,
          connectivity: connectivity,
        );

    return ProviderScope(
      overrides: [
        cacheLookupProvider.overrideWithValue(() async => cache),
        connectivityServiceProvider.overrideWithValue(connectivity),
        outboxServiceProvider.overrideWithValue(outbox),
        syncCoordinatorProvider.overrideWithValue(resolvedCoordinator),
        syncRepositoryProvider.overrideWithValue(
          _NoopSyncRepository(failingApi, cache: () async => cache),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const DonorSyncQueueScreen(),
      ),
    );
  }

  testWidgets('conflict card shows server summary and keeps server version',
      (tester) async {
    await seedListing(title: 'Server Title', quantityKg: 8);
    final serverCopy = listingJson(
      id: 'listing-1',
      title: 'Server Title',
      quantityKg: 8,
      updatedAt: '2026-12-23T10:00:00',
    );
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
    await cache.markOutboxFailed(
      item.id,
      error: 'Listing was changed elsewhere.',
      errorCode: OutboxErrorCode.staleWrite,
      conflictPayload: serverCopy,
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Update listing: My Edit'), findsOneWidget);
    expect(
      find.text('Conflict: keeping the server version'),
      findsOneWidget,
    );
    expect(find.textContaining('"Server Title"'), findsOneWidget);
    expect(find.textContaining('8 kg'), findsOneWidget);
    expect(find.text('Keep server version'), findsOneWidget);
    expect(find.text('Retry my change'), findsOneWidget);

    await tester.tap(find.text('Keep server version'));
    await tester.pumpAndSettle();

    expect(await cache.getOutboxItems(), isEmpty);
    expect(find.text('All caught up'), findsOneWidget);
    // The server copy remains cached.
    expect((await cache.getListing('listing-1'))!.title, 'Server Title');
  });

  testWidgets('retry my change re-syncs the failed edit with the same key',
      (tester) async {
    await seedListing(title: 'Server Title');
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'listing-1',
      label: 'Update listing: My Retried Title',
      payload: {
        'body': {
          'title': 'My Retried Title',
          'expectedUpdatedAt': '2026-12-20T10:05:00',
        },
      },
      idempotencyKey: 'key-retry',
    );
    await cache.markOutboxFailed(
      item.id,
      error: 'Listing was changed elsewhere.',
      errorCode: OutboxErrorCode.staleWrite,
      conflictPayload: listingJson(id: 'listing-1', title: 'Server Title'),
    );

    final requests = <http.Request>[];
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'PUT' &&
            routeOf(request) == '/listings/listing-1') {
          return jsonResponse(
            listingJson(
              id: 'listing-1',
              title: 'My Retried Title',
              updatedAt: '2026-12-23T12:00:00',
            ),
          );
        }
        return jsonResponse({'message': 'not found'}, status: 404);
      }),
      tokenStorage: TokenStorage(),
    );
    final coordinator = SyncCoordinator(
      api: api,
      cacheLookup: () async => cache,
      outbox: outbox,
      connectivity: connectivity,
    );
    addTearDown(coordinator.dispose);

    await tester.pumpWidget(buildApp(coordinator: coordinator));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Retry my change'));
    await tester.pumpAndSettle();

    expect(requests, hasLength(1));
    final request = requests.single;
    expect(request.method, 'PUT');
    expect(request.headers['Idempotency-Key'], 'key-retry');
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    expect(body['title'], 'My Retried Title');
    expect(body.containsKey('expectedUpdatedAt'), isFalse);

    expect(await cache.getOutboxItems(), isEmpty);
    expect(find.text('All caught up'), findsOneWidget);
    expect(
      (await cache.getListing('listing-1'))!.title,
      'My Retried Title',
    );
  });

  testWidgets('discarding a queued item removes it from the queue',
      (tester) async {
    await cache.enqueueOutbox(
      operation: OutboxOperation.listingCreate,
      entityId: 'local-listing-1',
      tempId: 'local-listing-1',
      label: 'Publish listing: Apples',
      payload: {
        'body': {'title': 'Apples'},
        'localImages': const [],
      },
      idempotencyKey: 'key-discard',
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('Publish listing: Apples'), findsOneWidget);
    expect(find.text('Sync All'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(await cache.getOutboxItems(), isEmpty);
    expect(find.text('All caught up'), findsOneWidget);
  });

  testWidgets('Sync All drains the pending queue and shows the result',
      (tester) async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: const [],
          myListings: const [],
          nearbyListings: const [],
          claims: const [],
          notifications: [notificationJson(id: 'note-1', isRead: false)],
          unreadNotificationCount: 1,
          includeProfiles: false,
        ),
      ),
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Mark notification read',
      payload: const {},
      idempotencyKey: 'key-note',
    );

    final requests = <http.Request>[];
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'PUT' &&
            routeOf(request) == '/notifications/note-1/read') {
          return jsonResponse(notificationJson(id: 'note-1', isRead: true));
        }
        return jsonResponse({'message': 'not found'}, status: 404);
      }),
      tokenStorage: TokenStorage(),
    );
    final coordinator = SyncCoordinator(
      api: api,
      cacheLookup: () async => cache,
      outbox: outbox,
      connectivity: connectivity,
      onSynced: () async {},
    );
    addTearDown(coordinator.dispose);

    await tester.pumpWidget(buildApp(coordinator: coordinator));
    await tester.pumpAndSettle();

    expect(find.text('Mark notification read'), findsOneWidget);

    await tester.tap(find.text('Sync All'));
    await tester.pumpAndSettle();

    expect(requests, hasLength(1));
    expect(requests.single.headers['Idempotency-Key'], 'key-note');
    expect(await cache.getOutboxItems(), isEmpty);
    expect(find.text('All caught up'), findsOneWidget);
    expect(
      find.text('All pending actions synced.'),
      findsOneWidget,
    );
  });
}
