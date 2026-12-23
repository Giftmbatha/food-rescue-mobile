import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/data/cache/app_database.dart';
import 'package:food_rescue_mobile/data/cache/local_cache.dart';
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

  test('applySnapshot caches every dataset and metadata', () async {
    final snapshot = SyncSnapshotModel.fromJson(
      snapshotJson(
        availableListings: [
          listingJson(id: 'l-1', title: 'Fresh Bread'),
          listingJson(
            id: 'l-2',
            title: 'Ripe Bananas',
            category: 'PRODUCE',
            pickupLatitude: -26.2050,
            pickupLongitude: 28.0500,
          ),
        ],
        myListings: [
          listingJson(id: 'm-1', title: 'My Bread', status: 'PAUSED'),
        ],
        nearbyListings: [
          listingJson(id: 'l-1', title: 'Fresh Bread'),
        ],
        claims: [
          claimJson(id: 'c-1'),
          claimJson(id: 'c-2', status: 'APPROVED'),
        ],
        notifications: [
          notificationJson(id: 'n-1', isRead: false),
          notificationJson(id: 'n-2', isRead: true),
        ],
        unreadNotificationCount: 1,
      ),
    );

    final appliedAt = DateTime.utc(2026, 12, 23, 8, 1);
    await cache.applySnapshot(
      snapshot,
      nearby: const NearbyQuery(latitude: -26.2041, longitude: 28.0473),
      appliedAt: appliedAt,
    );

    final available = await cache.getAvailableListings();
    expect(available, isNotNull);
    expect(available!.map((l) => l.id), containsAll(['l-1', 'l-2']));
    expect(
      available.firstWhere((l) => l.id == 'l-1').updatedAt,
      DateTime.parse('2026-12-20T10:05:00'),
    );

    final bakeryOnly =
        await cache.getAvailableListings(category: 'bakery');
    expect(bakeryOnly!.map((l) => l.id), ['l-1']);

    final produce =
        await cache.getAvailableListings(category: 'PRODUCE');
    expect(produce!.map((l) => l.id), ['l-2']);

    final availableStatus =
        await cache.getAvailableListings(status: 'available');
    expect(availableStatus, hasLength(2));

    final myListings = await cache.getMyListings();
    expect(myListings!.single.id, 'm-1');
    expect(myListings.single.status, 'PAUSED');

    final claims = await cache.getClaims();
    expect(claims!.map((c) => c.id), containsAll(['c-1', 'c-2']));
    expect(
      claims.firstWhere((c) => c.id == 'c-1').updatedAt,
      DateTime.parse('2026-12-21T09:05:00'),
    );

    final notifications = await cache.getNotifications();
    expect(notifications, hasLength(2));
    expect(
      notifications!.firstWhere((n) => n.id == 'n-1').isRead,
      isFalse,
    );
    expect(await cache.getUnreadCount(), 1);

    final donor = await cache.getDonorProfile();
    expect(donor?.orgName, 'Local Bakery');
    expect(donor?.updatedAt, DateTime.parse('2026-12-20T10:05:00'));

    final donorStats = await cache.getDonorStats();
    expect(donorStats?.totalListings, 12);
    expect(donorStats?.totalKgDonated, 120.5);

    final ngo = await cache.getNgoProfile();
    expect(ngo?.orgName, 'Hope Kitchen');
    expect(ngo?.updatedAt, DateTime.parse('2026-12-20T11:05:00'));

    final ngoStats = await cache.getNgoStats();
    expect(ngoStats?.totalClaims, 9);

    final user = await cache.getUser();
    expect(user?.email, 'donor@example.com');
    expect(user?.updatedAt, DateTime.parse('2026-12-20T10:05:00'));

    final metadata = await cache.getMetadata();
    final generatedAt = DateTime.parse('2026-12-23T08:00:00').toUtc();
    expect(metadata.lastSyncedAt?.toUtc(), generatedAt);
    expect(metadata.snapshotGeneratedAt?.toUtc(), generatedAt);
    expect(metadata.snapshotVersion, 1);
    expect(metadata.availableListingsCachedAt, isNotNull);
    expect(metadata.myListingsCachedAt, isNotNull);
    expect(metadata.nearbyListingsCachedAt, isNotNull);
    expect(metadata.claimsCachedAt, isNotNull);
    expect(metadata.notificationsCachedAt, isNotNull);
    expect(metadata.donorProfileCachedAt, isNotNull);
    expect(metadata.ngoProfileCachedAt, isNotNull);
    expect(metadata.userCachedAt, isNotNull);
    expect(metadata.nearbyLatitude, -26.2041);
    expect(metadata.nearbyLongitude, 28.0473);
    expect(metadata.nearbyDistanceMeters, 5000);
    expect(metadata.unreadNotificationCount, 1);
    expect(
      (await cache.getLastSyncedAt())?.toUtc(),
      generatedAt,
    );
  });

  test('applySnapshot replaces datasets and prunes removed rows', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [
            listingJson(id: 'l-1'),
            listingJson(id: 'l-2'),
          ],
          myListings: [
            listingJson(id: 'm-1'),
            listingJson(id: 'm-2'),
          ],
          claims: [claimJson(id: 'c-1'), claimJson(id: 'c-2')],
          notifications: [
            notificationJson(id: 'n-1'),
            notificationJson(id: 'n-2'),
          ],
          unreadNotificationCount: 2,
        ),
      ),
    );

    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [listingJson(id: 'l-1', title: 'Updated')],
          myListings: [listingJson(id: 'm-1')],
          claims: [claimJson(id: 'c-1')],
          notifications: [notificationJson(id: 'n-1', isRead: true)],
          unreadNotificationCount: 0,
          includeNearby: false,
          includeProfiles: false,
        ),
      ),
    );

    final available = await cache.getAvailableListings();
    expect(available!.map((l) => l.id), ['l-1']);
    expect(available.single.title, 'Updated');

    expect((await cache.getMyListings())!.map((l) => l.id), ['m-1']);
    expect((await cache.getClaims())!.map((c) => c.id), ['c-1']);
    expect(
      (await cache.getNotifications())!.map((n) => n.id),
      ['n-1'],
    );
    expect(await cache.getUnreadCount(), 0);

    expect(await cache.getListing('l-2'), isNull);
    expect(await cache.getClaim('c-2'), isNull);

    // Profile payloads absent from the new snapshot are cleared.
    expect(await cache.getDonorProfile(), isNull);
    expect(await cache.getNgoProfile(), isNull);
    expect(await cache.getDonorStats(), isNull);
    expect(await cache.getNgoStats(), isNull);
  });

  test('snapshot without coordinates removes the stale nearby cache',
      () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [listingJson(id: 'l-1')],
          nearbyListings: [
            listingJson(
              id: 'near-1',
              pickupLatitude: -26.2100,
              pickupLongitude: 28.0473,
            ),
          ],
        ),
      ),
      nearby: const NearbyQuery(latitude: -26.2041, longitude: 28.0473),
    );

    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [listingJson(id: 'l-2')],
          includeNearby: false,
        ),
      ),
    );

    // The location-scoped nearby bucket must not survive a snapshot that did
    // not include nearby results for the current coordinates.
    final metadata = await cache.getMetadata();
    expect(metadata.nearbyLatitude, isNull);
    expect(metadata.nearbyLongitude, isNull);
    expect(metadata.nearbyListingsCachedAt, isNull);

    final nearby = await cache.getNearbyListings(
      latitude: -26.2041,
      longitude: 28.0473,
      distanceMeters: 5000,
    );

    // Falls back to the fresh available bucket only; stale near-1 is gone.
    expect(nearby, isNotNull);
    expect(nearby!.map((l) => l.id), ['l-2']);
  });

  test('nearby query filters by radius and sorts closest first', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          includeNearby: false,
          availableListings: [
            listingJson(
              id: 'near-1',
              pickupLatitude: -26.2041,
              pickupLongitude: 28.0473,
            ),
            listingJson(
              id: 'near-2',
              pickupLatitude: -26.2100,
              pickupLongitude: 28.0473,
            ),
            listingJson(
              id: 'far-1',
              pickupLatitude: -26.9000,
              pickupLongitude: 28.0473,
            ),
            listingJson(
              id: 'no-coords',
              pickupLatitude: null,
              pickupLongitude: null,
            ),
          ],
        ),
      ),
    );

    final near = await cache.getNearbyListings(
      latitude: -26.2041,
      longitude: 28.0473,
      distanceMeters: 5000,
    );

    expect(near, isNotNull);
    expect(near!.map((l) => l.id), ['near-1', 'near-2']);

    final wider = await cache.getNearbyListings(
      latitude: -26.2041,
      longitude: 28.0473,
      distanceMeters: 100000,
    );
    expect(wider!.map((l) => l.id), ['near-1', 'near-2', 'far-1']);
  });

  test('listing upserts update every cached bucket and removal deletes',
      () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          availableListings: [listingJson(id: 'l-1', title: 'Old Title')],
          myListings: [listingJson(id: 'l-1', title: 'Old Title')],
          nearbyListings: [listingJson(id: 'l-1', title: 'Old Title')],
        ),
      ),
      nearby: const NearbyQuery(latitude: -26.2041, longitude: 28.0473),
    );

    await cache.upsertMineListing(
      listingJson(id: 'l-1', title: 'New Title'),
    );

    expect((await cache.getListing('l-1'))!.title, 'New Title');
    expect((await cache.getMyListings())!.single.title, 'New Title');
    expect((await cache.getAvailableListings())!.single.title, 'New Title');

    await cache.upsertAvailableListing(
      listingJson(id: 'l-3', title: 'Brand New'),
    );
    expect((await cache.getListing('l-3'))!.title, 'Brand New');

    await cache.removeListing('l-1');
    expect(await cache.getListing('l-1'), isNull);
    expect((await cache.getMyListings())!, isEmpty);
    expect(
      (await cache.getAvailableListings())!.map((l) => l.id),
      ['l-3'],
    );
  });

  test('marking notifications read updates payload and unread counts',
      () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(
        snapshotJson(
          notifications: [
            notificationJson(id: 'n-1', isRead: false),
            notificationJson(id: 'n-2', isRead: false),
          ],
          unreadNotificationCount: 2,
        ),
      ),
    );

    expect(await cache.getUnreadCount(), 2);

    await cache.markNotificationRead(
      'n-1',
      readAt: DateTime.utc(2026, 12, 23, 9),
    );

    var notifications = await cache.getNotifications();
    final first = notifications!.firstWhere((n) => n.id == 'n-1');
    expect(first.isRead, isTrue);
    expect(first.updatedAt, isNotNull);
    expect(await cache.getUnreadCount(), 1);

    await cache.markAllNotificationsRead(
      readAt: DateTime.utc(2026, 12, 23, 9, 5),
    );

    notifications = await cache.getNotifications();
    expect(notifications!.every((n) => n.isRead), isTrue);
    expect(await cache.getUnreadCount(), 0);
  });

  test('individual cache writes warm reads before a full snapshot', () async {
    // Nothing is cached yet.
    expect(await cache.getAvailableListings(), isNull);
    expect(await cache.getMyListings(), isNull);
    expect(await cache.getClaims(), isNull);
    expect(await cache.getNotifications(), isNull);
    expect(await cache.getUnreadCount(), isNull);
    expect(
      await cache.getNearbyListings(
        latitude: -26.2041,
        longitude: 28.0473,
        distanceMeters: 5000,
      ),
      isNull,
    );

    await cache.replaceAvailableListings([listingJson(id: 'l-1')]);
    await cache.replaceMyListings([listingJson(id: 'm-1')]);
    await cache.replaceClaims([claimJson(id: 'c-1')]);
    await cache.replaceNotifications(
      [notificationJson(id: 'n-1', isRead: false)],
    );
    await cache.cacheDonorProfile(donorProfileJson());
    await cache.cacheDonorStats(donorStatsJson());
    await cache.cacheNgoProfile(ngoProfileJson());
    await cache.cacheNgoStats(ngoStatsJson());
    await cache.cacheUser(userJson());

    expect((await cache.getAvailableListings())!.single.id, 'l-1');
    expect((await cache.getMyListings())!.single.id, 'm-1');
    expect((await cache.getClaims())!.single.id, 'c-1');
    expect((await cache.getNotifications())!.single.id, 'n-1');
    expect(await cache.getUnreadCount(), 1);
    expect((await cache.getDonorProfile())!.orgName, 'Local Bakery');
    expect((await cache.getDonorStats())!.totalListings, 12);
    expect((await cache.getNgoProfile())!.orgName, 'Hope Kitchen');
    expect((await cache.getNgoStats())!.totalClaims, 9);
    expect((await cache.getUser())!.fullName, 'Thandi Mokoena');

    await cache.upsertClaim(claimJson(id: 'c-2', status: 'APPROVED'));
    expect((await cache.getClaim('c-2'))!.status, 'APPROVED');

    await cache.upsertNotification(
      notificationJson(id: 'n-2', isRead: true),
    );
    expect(await cache.getUnreadCount(), 1);

    // Nearby falls back to the available bucket when no nearby query ran.
    final nearby = await cache.getNearbyListings(
      latitude: -26.2041,
      longitude: 28.0473,
      distanceMeters: 5000,
    );
    expect(nearby!.single.id, 'l-1');
  });

  test('clear removes cached data and metadata', () async {
    await cache.applySnapshot(
      SyncSnapshotModel.fromJson(snapshotJson()),
      nearby: const NearbyQuery(latitude: -26.2041, longitude: 28.0473),
    );

    await cache.clear();

    expect(await cache.getAvailableListings(), isNull);
    expect(await cache.getMyListings(), isNull);
    expect(await cache.getClaims(), isNull);
    expect(await cache.getNotifications(), isNull);
    expect(await cache.getUnreadCount(), isNull);
    expect(await cache.getListing('listing-1'), isNull);
    expect(await cache.getDonorProfile(), isNull);
    expect(await cache.getUser(), isNull);
    expect(await cache.getLastSyncedAt(), isNull);

    final metadata = await cache.getMetadata();
    expect(metadata.snapshotVersion, isNull);
    expect(metadata.availableListingsCachedAt, isNull);
  });
}
