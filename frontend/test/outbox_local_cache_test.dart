import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/data/cache/app_database.dart';
import 'package:food_rescue_mobile/data/cache/local_cache.dart';
import 'package:food_rescue_mobile/models/outbox_model.dart';
import 'package:food_rescue_mobile/models/sync_snapshot_model.dart';

import 'support/cache_test_data.dart';

void main() {
  late AppDatabase database;
  late LocalCache cache;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    cache = LocalCache(database);
  });

  tearDown(() async {
    await database.close();
  });

  test('enqueued outbox items are returned in FIFO order', () async {
    final first = await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'listing-1',
      label: 'First',
      payload: const {},
      idempotencyKey: 'key-1',
      enqueuedAt: DateTime.utc(2026, 12, 23, 8),
    );
    final second = await cache.enqueueOutbox(
      operation: OutboxOperation.claimCreate,
      entityId: 'local-claim-1',
      tempId: 'local-claim-1',
      label: 'Second',
      payload: const {},
      idempotencyKey: 'key-2',
      enqueuedAt: DateTime.utc(2026, 12, 23, 8, 1),
    );
    final third = await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Third',
      payload: const {},
      idempotencyKey: 'key-3',
      enqueuedAt: DateTime.utc(2026, 12, 23, 8, 2),
    );

    final items = await cache.getOutboxItems();
    expect(items.map((item) => item.id), [first.id, second.id, third.id]);
    expect(items.first.status, OutboxStatus.pending);
    expect(items.first.attempts, 0);
    expect(items.first.idempotencyKey, 'key-1');
    expect(items.first.createdAt, DateTime.utc(2026, 12, 23, 8));
    expect(items[1].tempId, 'local-claim-1');
    expect(items[1].payload, isEmpty);
  });

  test('lifecycle transitions track attempts, errors and backoff', () async {
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.ratingCreate,
      entityId: 'claim-1',
      label: 'Rate handover',
      payload: {
        'body': {'claimId': 'claim-1', 'score': 5},
      },
      idempotencyKey: 'key-rating',
    );

    final syncing = await cache.markOutboxSyncing(
      item.id,
      at: DateTime.utc(2026, 12, 23, 9),
    );
    expect(syncing!.status, OutboxStatus.syncing);
    expect(syncing.attempts, 1);
    expect(syncing.attemptedAt, DateTime.utc(2026, 12, 23, 9));

    final nextAttempt = DateTime.utc(2026, 12, 23, 9, 5);
    await cache.markOutboxPending(
      item.id,
      error: 'Server unavailable',
      errorCode: OutboxErrorCode.server,
      nextAttemptAt: nextAttempt,
      at: DateTime.utc(2026, 12, 23, 9, 1),
    );

    var stored = (await cache.getOutboxItem(item.id))!;
    expect(stored.status, OutboxStatus.pending);
    expect(stored.attempts, 1);
    expect(stored.lastError, 'Server unavailable');
    expect(stored.errorCode, OutboxErrorCode.server);
    expect(stored.nextAttemptAt, nextAttempt);

    final conflict = listingJson(id: 'listing-1', title: 'Server Copy');
    await cache.markOutboxFailed(
      item.id,
      error: 'Changed elsewhere',
      errorCode: OutboxErrorCode.staleWrite,
      conflictPayload: conflict,
      at: DateTime.utc(2026, 12, 23, 9, 2),
    );

    stored = (await cache.getOutboxItem(item.id))!;
    expect(stored.status, OutboxStatus.failed);
    expect(stored.isConflict, isTrue);
    expect(stored.conflictPayload, conflict);
    expect(stored.nextAttemptAt, isNull);

    await cache.retryOutboxItem(item.id, at: DateTime.utc(2026, 12, 23, 9, 3));
    stored = (await cache.getOutboxItem(item.id))!;
    expect(stored.status, OutboxStatus.pending);
    expect(stored.attempts, 0);
    expect(stored.lastError, isNull);
    expect(stored.errorCode, isNull);
    expect(stored.conflictPayload, isNull);
    expect(stored.nextAttemptAt, isNull);
  });

  test('retrying a precondition failure strips the stale timestamp', () async {
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'listing-1',
      label: 'Update listing',
      payload: {
        'body': {
          'title': 'Edited',
          'expectedUpdatedAt': '2026-12-20T10:05:00',
        },
        'preconditionRetried': true,
      },
      idempotencyKey: 'key-update',
    );
    await cache.markOutboxFailed(
      item.id,
      error: 'Precondition required',
      errorCode: OutboxErrorCode.preconditionRequired,
    );

    await cache.retryOutboxItem(item.id);

    final stored = (await cache.getOutboxItem(item.id))!;
    expect(stored.preconditionRetried, isFalse);
    expect(stored.body.containsKey('expectedUpdatedAt'), isFalse);
    expect(stored.body['title'], 'Edited');
  });

  test('resetSyncingOutboxToPending recovers interrupted attempts', () async {
    final first = await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: 'note-1',
      label: 'Mark read',
      payload: const {},
      idempotencyKey: 'key-1',
    );
    final second = await cache.enqueueOutbox(
      operation: OutboxOperation.notificationReadAll,
      label: 'Mark all read',
      payload: const {},
      idempotencyKey: 'key-2',
    );
    await cache.markOutboxSyncing(first.id);
    await cache.markOutboxFailed(
      second.id,
      error: 'Nope',
      errorCode: OutboxErrorCode.unknown,
    );

    await cache.resetSyncingOutboxToPending();

    final items = await cache.getOutboxItems();
    expect(items[0].status, OutboxStatus.pending);
    expect(items[0].attempts, 1);
    // Failed rows are never touched by crash recovery.
    expect(items[1].status, OutboxStatus.failed);
  });

  test('remapOutboxReferences replaces temp ids in rows and payloads',
      () async {
    final create = await cache.enqueueOutbox(
      operation: OutboxOperation.listingCreate,
      entityId: 'local-listing-1',
      tempId: 'local-listing-1',
      label: 'Publish listing',
      payload: {
        'body': {'title': 'Bread'},
      },
      idempotencyKey: 'key-create',
    );
    final update = await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'local-listing-1',
      label: 'Update listing',
      payload: {
        'body': {'title': 'More Bread'},
      },
      idempotencyKey: 'key-update',
    );
    final claim = await cache.enqueueOutbox(
      operation: OutboxOperation.claimCreate,
      entityId: 'local-claim-1',
      tempId: 'local-claim-1',
      label: 'Claim listing',
      payload: {
        'body': {
          'listingId': 'local-listing-1',
          'message': 'local-listing-1 is not the right field',
          'nested': ['local-listing-1', 'other'],
        },
      },
      idempotencyKey: 'key-claim',
    );
    await cache.markOutboxFailed(
      update.id,
      error: 'Conflict',
      errorCode: OutboxErrorCode.staleWrite,
    );

    await cache.remapOutboxReferences('local-listing-1', 'server-listing-1');

    final createRow = (await cache.getOutboxItem(create.id))!;
    expect(createRow.entityId, 'server-listing-1');
    expect(createRow.tempId, 'server-listing-1');

    final updateRow = (await cache.getOutboxItem(update.id))!;
    expect(updateRow.entityId, 'server-listing-1');
    // Failed rows stay failed, only the references are updated.
    expect(updateRow.status, OutboxStatus.failed);

    final claimRow = (await cache.getOutboxItem(claim.id))!;
    expect(claimRow.entityId, 'local-claim-1');
    expect(claimRow.tempId, 'local-claim-1');
    expect(claimRow.body['listingId'], 'server-listing-1');
    // Only exact id values are remapped; free text is left untouched.
    expect(
      claimRow.body['message'],
      'local-listing-1 is not the right field',
    );
    expect(claimRow.body['nested'], ['server-listing-1', 'other']);
  });

  test('remapCachedListingReferences updates cached claims', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: const [],
          myListings: const [],
          nearbyListings: const [],
          claims: [
            claimJson(id: 'local-claim-1', listingId: 'local-listing-1'),
          ],
          notifications: const [],
          unreadNotificationCount: 0,
          includeProfiles: false,
        ),
      ),
    );

    await cache.remapCachedListingReferences(
      'local-listing-1',
      'server-listing-1',
    );

    final claim = await cache.getClaim('local-claim-1');
    expect(claim, isNotNull);
    expect(claim!.listingId, 'server-listing-1');
  });

  test('setListingExpectedUpdatedAtForPending updates pending listing actions',
      () async {
    final update = await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'server-listing-1',
      label: 'Update listing',
      payload: {
        'body': {'title': 'Edited'},
        'preconditionRetried': true,
      },
      idempotencyKey: 'key-update',
    );
    final delete = await cache.enqueueOutbox(
      operation: OutboxOperation.listingDelete,
      entityId: 'server-listing-1',
      label: 'Delete listing',
      payload: {
        'query': const <String, dynamic>{},
      },
      idempotencyKey: 'key-delete',
    );
    final failedUpdate = await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'server-listing-1',
      label: 'Failed update',
      payload: {
        'body': {'title': 'Failed'},
      },
      idempotencyKey: 'key-failed',
    );
    await cache.markOutboxFailed(
      failedUpdate.id,
      error: 'Conflict',
      errorCode: OutboxErrorCode.staleWrite,
    );
    final claim = await cache.enqueueOutbox(
      operation: OutboxOperation.claimCreate,
      entityId: 'local-claim-1',
      tempId: 'local-claim-1',
      label: 'Claim listing',
      payload: {
        'body': {'listingId': 'server-listing-1'},
      },
      idempotencyKey: 'key-claim',
    );

    await cache.setListingExpectedUpdatedAtForPending(
      'server-listing-1',
      '2026-12-23T12:00:00',
    );

    final updated = (await cache.getOutboxItem(update.id))!;
    expect(updated.body['expectedUpdatedAt'], '2026-12-23T12:00:00');
    expect(updated.preconditionRetried, isFalse);

    final deleted = (await cache.getOutboxItem(delete.id))!;
    expect(deleted.query['expectedUpdatedAt'], '2026-12-23T12:00:00');

    final failed = (await cache.getOutboxItem(failedUpdate.id))!;
    expect(failed.body.containsKey('expectedUpdatedAt'), isFalse);
    expect(failed.status, OutboxStatus.failed);

    final claimRow = (await cache.getOutboxItem(claim.id))!;
    expect(claimRow.body, {'listingId': 'server-listing-1'});
  });

  test('clearOutbox removes only queued actions and clear wipes everything',
      () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [listingJson(id: 'l-1')],
          myListings: const [],
          nearbyListings: const [],
          claims: const [],
          notifications: const [],
          unreadNotificationCount: 0,
          includeProfiles: false,
        ),
      ),
    );
    await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'l-1',
      label: 'Update',
      payload: const {},
      idempotencyKey: 'key-1',
    );

    await cache.clearOutbox();
    expect(await cache.getOutboxItems(), isEmpty);
    // Cached reads survive clearing the queue.
    expect(await cache.getAvailableListings(), isNotNull);

    await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: 'l-1',
      label: 'Update',
      payload: const {},
      idempotencyKey: 'key-2',
    );
    await cache.clear();
    expect(await cache.getOutboxItems(), isEmpty);
    expect(await cache.getAvailableListings(), isNull);
  });
}
