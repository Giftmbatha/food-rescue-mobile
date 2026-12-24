import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:food_rescue_mobile/data/cache/app_database.dart';
import 'package:food_rescue_mobile/data/cache/local_cache.dart';
import 'package:food_rescue_mobile/models/outbox_model.dart';
import 'package:food_rescue_mobile/models/sync_snapshot_model.dart';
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
    database = AppDatabase(NativeDatabase.memory());
    cache = LocalCache(database);
    tempDir = await Directory.systemTemp.createTemp('food_rescue_outbox');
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

  test('isOfflineNow reflects connectivity changes', () async {
    expect(await outbox.isOfflineNow(), isFalse);
    connectivity.setOnline(false);
    expect(await outbox.isOfflineNow(), isTrue);
    connectivity.setOnline(true);
    expect(await outbox.isOfflineNow(), isFalse);
  });

  test('copyImagesToOutbox copies files into the private staging folder',
      () async {
    final pickedA = await writeFakeImage(tempDir, 'a.jpg');
    final pickedB = await writeFakeImage(tempDir, 'b.png');

    final copied = await outbox.copyImagesToOutbox([pickedA, pickedB]);

    expect(copied, hasLength(2));
    final stagingDir = Directory(p.join(tempDir.path, 'outbox_images'));
    for (var i = 0; i < copied.length; i++) {
      final staged = File(copied[i]);
      expect(staged.existsSync(), isTrue);
      expect(staged.parent.path, stagingDir.path);
      expect(staged.path, isNot([pickedA, pickedB][i]));
      expect(File([pickedA, pickedB][i]).existsSync(), isTrue);
    }
    expect(copied[0].endsWith('.jpg'), isTrue);
    expect(copied[1].endsWith('.png'), isTrue);

    await outbox.cleanupFiles(copied);
    expect(File(copied[0]).existsSync(), isFalse);
    expect(File(copied[1]).existsSync(), isFalse);
    // Source files are never deleted.
    expect(File(pickedA).existsSync(), isTrue);
  });

  test(
      'copyImagesToOutbox returns empty for no images and skips cleanup errors',
      () async {
    expect(await outbox.copyImagesToOutbox(const []), isEmpty);
    // Missing files are ignored by cleanupFiles.
    await outbox.cleanupFiles(['${tempDir.path}/missing.jpg']);
  });

  test('queueListingCreate stages photos and adds an optimistic listing',
      () async {
    await seedCache();
    final picked = await writeFakeImage(tempDir, 'bread.jpg');

    final queued = await outbox.queueListingCreate(
      cache: cache,
      idempotencyKey: 'key-create',
      tempId: 'local-listing-1',
      body: {
        'title': 'Offline Bread',
        'category': 'BAKERY',
        'quantityKg': 4.5,
        'expiryDate': '2026-12-30T18:00:00',
        'pickupAddress': '1 Side Street',
        'expectedUpdatedAt': 'should-be-dropped',
      },
      title: 'Offline Bread',
      sourceImagePaths: [picked],
      imageCaptions: const ['Bread'],
    );

    expect(queued.item.operation, OutboxOperation.listingCreate);
    expect(queued.item.idempotencyKey, 'key-create');
    expect(queued.item.tempId, 'local-listing-1');
    expect(queued.item.entityId, 'local-listing-1');
    expect(queued.item.label, 'Publish listing: Offline Bread');
    expect(queued.item.localImages, hasLength(1));
    expect(queued.item.localImages.single, isNot(picked));
    expect(File(queued.item.localImages.single).existsSync(), isTrue);
    expect(queued.item.imageCaptions, ['Bread']);
    expect(queued.item.body.containsKey('expectedUpdatedAt'), isFalse);

    final listing = queued.listing;
    expect(listing.id, 'local-listing-1');
    expect(listing.title, 'Offline Bread');
    expect(listing.status, 'AVAILABLE');
    expect(listing.donorOrgName, 'Local Bakery');

    final mine = await cache.getMyListings();
    expect(mine!.map((l) => l.id), contains('local-listing-1'));
    final cached = await cache.getListing('local-listing-1');
    expect(cached!.title, 'Offline Bread');
    expect(cached.quantityKg, 4.5);
    expect(cached.donorOrgName, 'Local Bakery');

    final items = await cache.getOutboxItems();
    expect(items.single.id, queued.item.id);
  });

  test('queueListingUpdate patches cached listings and preserves updatedAt',
      () async {
    await seedCache();
    final picked = await writeFakeImage(tempDir, 'edit.jpg');

    await outbox.queueListingUpdate(
      cache: cache,
      idempotencyKey: 'key-update',
      listingId: 'listing-1',
      body: {
        'title': 'Edited Bread',
        'quantityKg': 7.0,
        'expectedUpdatedAt': '2026-12-20T10:05:00',
      },
      sourceImagePaths: [picked],
    );

    final items = await cache.getOutboxItems();
    expect(items, hasLength(1));
    final item = items.single;
    expect(item.operation, OutboxOperation.listingUpdate);
    expect(item.entityId, 'listing-1');
    expect(item.label, 'Update listing: Edited Bread');
    expect(item.body['expectedUpdatedAt'], '2026-12-20T10:05:00');
    expect(item.localImages, hasLength(1));
    expect(File(item.localImages.single).existsSync(), isTrue);

    final cached = await cache.getListing('listing-1');
    expect(cached!.title, 'Edited Bread');
    expect(cached.quantityKg, 7);
    // Optimistic edits must keep the last server timestamp for concurrency.
    expect(cached.updatedAt, DateTime.parse('2026-12-20T10:05:00'));
  });

  test('queueListingUpdate falls back to cached title in the label', () async {
    await seedCache();

    await outbox.queueListingUpdate(
      cache: cache,
      idempotencyKey: 'key-update',
      listingId: 'listing-1',
      body: const {'quantityKg': 3.0},
      sourceImagePaths: const [],
    );

    expect((await cache.getOutboxItems()).single.label,
        'Update listing: Fresh Bread');
  });

  test('queueListingDelete stores the precondition and removes the listing',
      () async {
    await seedCache();

    await outbox.queueListingDelete(
      cache: cache,
      idempotencyKey: 'key-delete',
      listingId: 'mine-1',
      title: 'My Bread',
      expectedUpdatedAt: '2026-12-20T10:05:00',
    );

    final item = (await cache.getOutboxItems()).single;
    expect(item.operation, OutboxOperation.listingDelete);
    expect(item.entityId, 'mine-1');
    expect(item.label, 'Delete listing: My Bread');
    expect(item.query['expectedUpdatedAt'], '2026-12-20T10:05:00');
    expect(await cache.getListing('mine-1'), isNull);
    expect(await cache.getMyListings(), isEmpty);
  });

  test('queueListingDelete omits a blank precondition', () async {
    await seedCache();

    await outbox.queueListingDelete(
      cache: cache,
      idempotencyKey: 'key-delete',
      listingId: 'mine-1',
      title: 'My Bread',
    );

    expect((await cache.getOutboxItems()).single.query, isEmpty);
  });

  test('queueClaimCreate stores a temp-id claim and optimistic cache row',
      () async {
    await seedCache();

    final claim = await outbox.queueClaimCreate(
      cache: cache,
      idempotencyKey: 'key-claim',
      listingId: 'listing-1',
      proposedPickupTime: DateTime.utc(2026, 12, 24, 14),
      message: '  Can collect at 2pm  ',
    );

    expect(claim.id, startsWith('local-claim-'));
    expect(claim.listingId, 'listing-1');
    expect(claim.listingTitle, 'Fresh Bread');
    expect(claim.status, 'PENDING');
    expect(claim.message, 'Can collect at 2pm');
    expect(claim.canRate, isFalse);

    final item = (await cache.getOutboxItems()).single;
    expect(item.operation, OutboxOperation.claimCreate);
    expect(item.entityId, claim.id);
    expect(item.tempId, claim.id);
    expect(item.label, 'Claim: Fresh Bread');
    expect(item.body['listingId'], 'listing-1');
    expect(item.body['proposedPickupTime'], '2026-12-24T14:00:00.000Z');
    expect(item.body['message'], 'Can collect at 2pm');

    final cached = await cache.getClaim(claim.id!);
    expect(cached, isNotNull);
    expect(cached!.status, 'PENDING');
    expect(cached.listingId, 'listing-1');
  });

  test('queueClaimStatus patches cached claim status for each action',
      () async {
    await seedCache();

    await outbox.queueClaimStatus(
      cache: cache,
      idempotencyKey: 'key-approve',
      operation: OutboxOperation.claimApprove,
      claimId: 'claim-1',
      status: 'APPROVED',
      donorResponse: '  Come at 3pm  ',
    );

    var cached = (await cache.getClaim('claim-1'))!;
    expect(cached.status, 'APPROVED');
    expect(cached.donorResponse, 'Come at 3pm');
    var item = (await cache.getOutboxItems()).single;
    expect(item.operation, OutboxOperation.claimApprove);
    expect(item.entityId, 'claim-1');
    expect(item.label, 'Approve claim');
    expect(item.body['donorResponse'], 'Come at 3pm');

    await outbox.queueClaimStatus(
      cache: cache,
      idempotencyKey: 'key-complete',
      operation: OutboxOperation.claimComplete,
      claimId: 'claim-1',
      status: 'COMPLETED',
    );
    cached = (await cache.getClaim('claim-1'))!;
    expect(cached.status, 'COMPLETED');
    expect(cached.completedAt, isNotNull);

    final items = await cache.getOutboxItems();
    item = items.last;
    expect(item.label, 'Complete claim');
    expect(item.body, isEmpty);
  });

  test('queueClaimStatus returns a fallback claim when nothing is cached',
      () async {
    final claim = await outbox.queueClaimStatus(
      cache: cache,
      idempotencyKey: 'key-cancel',
      operation: OutboxOperation.claimCancel,
      claimId: 'claim-missing',
      status: 'CANCELLED',
    );

    expect(claim.id, 'claim-missing');
    expect(claim.status, 'CANCELLED');
    expect((await cache.getOutboxItems()).single.label, 'Cancel claim');
  });

  test('queueRating queues the score and marks the claim as rated', () async {
    await seedCache();
    // Seed a claim that can be rated.
    await cache.upsertClaim({
      ...claimJson(id: 'claim-1'),
      'canRate': true,
    });

    await outbox.queueRating(
      cache: cache,
      idempotencyKey: 'key-rating',
      claimId: 'claim-1',
      score: 5,
      comment: '  Great handover  ',
    );

    final item = (await cache.getOutboxItems()).single;
    expect(item.operation, OutboxOperation.ratingCreate);
    expect(item.entityId, 'claim-1');
    expect(item.label, 'Rate handover');
    expect(item.body, {
      'claimId': 'claim-1',
      'score': 5,
      'comment': 'Great handover',
    });

    final cached = (await cache.getClaim('claim-1'))!;
    expect(cached.canRate, isFalse);
  });

  test('queueDonorProfileUpdate patches the cached profile', () async {
    await seedCache();

    final donor = await outbox.queueDonorProfileUpdate(
      cache: cache,
      idempotencyKey: 'key-donor',
      id: 'donor-1',
      body: {
        'orgName': 'Updated Bakery',
        'orgType': 'BAKERY',
        'address': '12 Main Road, Johannesburg',
        'contactPerson': 'Thandi',
      },
    );

    expect(donor.orgName, 'Updated Bakery');
    final cached = await cache.getDonorProfile();
    expect(cached!.orgName, 'Updated Bakery');
    expect(cached.contactPerson, 'Thandi');
    final item = (await cache.getOutboxItems()).single;
    expect(item.operation, OutboxOperation.donorProfileUpdate);
    expect(item.entityId, 'donor-1');
    expect(item.label, 'Update donor profile');
    expect(item.body['orgName'], 'Updated Bakery');
  });

  test('queueNgoProfileUpdate patches the cached profile', () async {
    await seedCache();

    final ngo = await outbox.queueNgoProfileUpdate(
      cache: cache,
      idempotencyKey: 'key-ngo',
      id: 'ngo-1',
      body: {
        'orgName': 'Updated Kitchen',
        'regNumber': 'NGO-123',
        'address': '5 Church Street, Johannesburg',
      },
    );

    expect(ngo.orgName, 'Updated Kitchen');
    final cached = await cache.getNgoProfile();
    expect(cached!.orgName, 'Updated Kitchen');
    final item = (await cache.getOutboxItems()).single;
    expect(item.operation, OutboxOperation.ngoProfileUpdate);
    expect(item.entityId, 'ngo-1');
    expect(item.label, 'Update organisation profile');
  });

  test('queueNotificationRead marks one notification read optimistically',
      () async {
    await seedCache();

    await outbox.queueNotificationRead(
      cache: cache,
      idempotencyKey: 'key-read',
      id: 'note-1',
    );

    final notifications = (await cache.getNotifications())!;
    expect(
      notifications.firstWhere((n) => n.id == 'note-1').isRead,
      isTrue,
    );
    expect(
      notifications.firstWhere((n) => n.id == 'note-2').isRead,
      isFalse,
    );
    expect(await cache.getUnreadCount(), 1);

    final item = (await cache.getOutboxItems()).single;
    expect(item.operation, OutboxOperation.notificationRead);
    expect(item.entityId, 'note-1');
    expect(item.label, 'Mark notification read');
  });

  test('queueNotificationReadAll marks every notification read optimistically',
      () async {
    await seedCache();

    await outbox.queueNotificationReadAll(
      cache: cache,
      idempotencyKey: 'key-read-all',
    );

    final notifications = (await cache.getNotifications())!;
    expect(notifications.every((n) => n.isRead), isTrue);
    expect(await cache.getUnreadCount(), 0);

    final item = (await cache.getOutboxItems()).single;
    expect(item.operation, OutboxOperation.notificationReadAll);
    expect(item.entityId, isNull);
    expect(item.label, 'Mark all notifications read');
  });

  test('cleanupOrphanedMedia deletes files no queued action references',
      () async {
    final keepSource = await writeFakeImage(tempDir, 'keep.jpg');
    final orphanSource = await writeFakeImage(tempDir, 'orphan.jpg');
    final staged = await outbox.copyImagesToOutbox([keepSource, orphanSource]);

    await cache.enqueueOutbox(
      operation: OutboxOperation.listingCreate,
      label: 'Publish listing: Keep me',
      payload: {
        'localImages': [staged.first],
      },
      idempotencyKey: 'key-keep',
    );

    await outbox.cleanupOrphanedMedia();

    expect(File(staged.first).existsSync(), isTrue);
    expect(File(staged.last).existsSync(), isFalse);
  });

  test('cleanupOrphanedMedia keeps files when the queue cannot be read',
      () async {
    final source = await writeFakeImage(tempDir, 'keep.jpg');
    final staged = await outbox.copyImagesToOutbox([source]);

    final noCacheOutbox = OutboxService(
      cache: () async => null,
      outboxDirectory: () async => tempDir,
    );

    await noCacheOutbox.cleanupOrphanedMedia();

    expect(File(staged.single).existsSync(), isTrue);
  });

  test('wipeStagedMedia removes the whole staging folder', () async {
    final source = await writeFakeImage(tempDir, 'gone.jpg');
    await outbox.copyImagesToOutbox([source]);

    final stagingDir = Directory(p.join(tempDir.path, 'outbox_images'));
    expect(stagingDir.existsSync(), isTrue);

    await outbox.wipeStagedMedia();

    expect(stagingDir.existsSync(), isFalse);
  });
}
