import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/core/theme/app_theme.dart';
import 'package:food_rescue_mobile/data/cache/app_database.dart';
import 'package:food_rescue_mobile/data/cache/local_cache.dart';
import 'package:food_rescue_mobile/models/outbox_model.dart';
import 'package:food_rescue_mobile/providers/cache_provider.dart';
import 'package:food_rescue_mobile/providers/connectivity_provider.dart';
import 'package:food_rescue_mobile/providers/outbox_provider.dart';
import 'package:food_rescue_mobile/providers/sync_repository_provider.dart';
import 'package:food_rescue_mobile/repositories/sync_repository.dart';
import 'package:food_rescue_mobile/screens/donor/sync_queue_screen.dart';
import 'package:food_rescue_mobile/services/api_service.dart';
import 'package:food_rescue_mobile/services/outbox_service.dart';
import 'package:food_rescue_mobile/services/sync_coordinator.dart';

import 'support/outbox_test_utils.dart';

void main() {
  late AppDatabase database;
  late LocalCache cache;
  late Directory tempDir;
  late FakeConnectivityService connectivity;
  late OutboxService outbox;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    cache = LocalCache(database);
    tempDir = await Directory.systemTemp.createTemp('food_rescue_sync_ui');
    connectivity = FakeConnectivityService(online: false);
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
          SyncRepository(failingApi, cache: () async => cache),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const DonorSyncQueueScreen(),
      ),
    );
  }

  testWidgets('donor offline queue shows real outbox changes and offline state',
      (tester) async {
    await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'listing-1',
      label: 'Update listing: Fresh Artisan Bread',
      payload: {
        'body': {'title': 'Fresh Artisan Bread'},
      },
      idempotencyKey: 'key-1',
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.listingCreate,
      entityId: 'local-listing-1',
      tempId: 'local-listing-1',
      label: 'Publish listing: 10kg Apples',
      payload: {
        'body': {'title': '10kg Apples'},
        'localImages': const [],
      },
      idempotencyKey: 'key-2',
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Offline & Sync'), findsOneWidget);
    expect(find.text('Update listing: Fresh Artisan Bread'), findsOneWidget);
    expect(find.text('Publish listing: 10kg Apples'), findsOneWidget);
    expect(find.text("You're offline"), findsOneWidget);
    expect(find.text('2 actions pending sync.'), findsOneWidget);
    expect(find.text('Retry Connection'), findsOneWidget);
    expect(find.text('Sync All'), findsOneWidget);
  });

  testWidgets('empty donor queue shows the caught-up state', (tester) async {
    connectivity.setOnline(true);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text('Everything is synced.'), findsOneWidget);
    expect(find.text('Nothing to sync'), findsOneWidget);
  });

  testWidgets('a fresh pending item is rendered from the encrypted cache',
      (tester) async {
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Mark notification read',
      payload: const {},
      idempotencyKey: 'key-note',
    );
    await cache.markOutboxSyncing(item.id);

    await tester.pumpWidget(buildApp());
    // The syncing state shows a progress spinner, so pump fixed frames instead
    // of waiting for animations to settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // A row left in syncing (for example after a force-quit) is shown, and
    // the next coordinator run resets it to pending.
    expect(find.text('Mark notification read'), findsOneWidget);
    expect(find.text('Syncing now...'), findsOneWidget);
  });

  testWidgets('failed item displays its error and discard action',
      (tester) async {
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.claimCreate,
      entityId: 'local-claim-1',
      tempId: 'local-claim-1',
      label: 'Claim: Fresh Bread',
      payload: {
        'body': {'listingId': 'listing-1'},
      },
      idempotencyKey: 'key-claim',
    );
    await cache.markOutboxFailed(
      item.id,
      error: 'Listing is no longer available.',
      errorCode: OutboxErrorCode.unknown,
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('Claim: Fresh Bread'), findsOneWidget);
    expect(find.text('Listing is no longer available.'), findsOneWidget);
    expect(find.text('Discard'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text("You're offline"), findsOneWidget);
    expect(
      find.text('1 failed action needs review.'),
      findsOneWidget,
    );
  });
}
