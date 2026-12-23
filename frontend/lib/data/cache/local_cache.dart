import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/utils/geo_utils.dart';
import '../../core/utils/id_generator.dart';
import '../../models/claim_model.dart';
import '../../models/donor_model.dart';
import '../../models/donor_stats_model.dart';
import '../../models/listing_model.dart';
import '../../models/ngo_model.dart';
import '../../models/ngo_stats_model.dart';
import '../../models/notification_model.dart';
import '../../models/outbox_model.dart';
import '../../models/sync_snapshot_model.dart';
import '../../models/user_model.dart';
import 'app_database.dart';

/// Resolves the open cache for the signed-in user, or null when signed out.
typedef CacheLookup = Future<LocalCache?> Function();

/// Best-effort cache lookup: a missing/unavailable cache must never break a
/// network request, so lookup failures degrade to no cache.
Future<LocalCache?> resolveCache(CacheLookup? lookup) async {
  if (lookup == null) {
    return null;
  }

  try {
    return await lookup();
  } catch (_) {
    return null;
  }
}

/// Location context for the cached nearby listing bucket.
class NearbyQuery {
  final double latitude;
  final double longitude;
  final double distanceMeters;

  const NearbyQuery({
    required this.latitude,
    required this.longitude,
    this.distanceMeters = 5000,
  });
}

/// Snapshot of cache metadata used by tests and the sync UI.
class CacheMetadata {
  final DateTime? lastSyncedAt;
  final DateTime? snapshotGeneratedAt;
  final int? snapshotVersion;
  final DateTime? availableListingsCachedAt;
  final DateTime? myListingsCachedAt;
  final DateTime? nearbyListingsCachedAt;
  final DateTime? claimsCachedAt;
  final DateTime? notificationsCachedAt;
  final DateTime? donorProfileCachedAt;
  final DateTime? donorStatsCachedAt;
  final DateTime? ngoProfileCachedAt;
  final DateTime? ngoStatsCachedAt;
  final DateTime? userCachedAt;
  final double? nearbyLatitude;
  final double? nearbyLongitude;
  final double? nearbyDistanceMeters;
  final int? unreadNotificationCount;

  const CacheMetadata({
    this.lastSyncedAt,
    this.snapshotGeneratedAt,
    this.snapshotVersion,
    this.availableListingsCachedAt,
    this.myListingsCachedAt,
    this.nearbyListingsCachedAt,
    this.claimsCachedAt,
    this.notificationsCachedAt,
    this.donorProfileCachedAt,
    this.donorStatsCachedAt,
    this.ngoProfileCachedAt,
    this.ngoStatsCachedAt,
    this.userCachedAt,
    this.nearbyLatitude,
    this.nearbyLongitude,
    this.nearbyDistanceMeters,
    this.unreadNotificationCount,
  });
}

/// Encrypted local read cache backed by Drift.
///
/// Full snapshot refreshes replace each dataset atomically. Individual
/// repository reads write their result here too so the cache stays warm even
/// before the first snapshot pull.
class LocalCache {
  LocalCache(this._db);

  static const String availableBucket = 'available';
  static const String mineBucket = 'mine';
  static const String nearbyBucket = 'nearby';

  static const String donorProfileKind = 'donor_profile';
  static const String donorStatsKind = 'donor_stats';
  static const String ngoProfileKind = 'ngo_profile';
  static const String ngoStatsKind = 'ngo_stats';
  static const String userKind = 'user';

  static const String _lastSyncedAtKey = 'last_synced_at';
  static const String _snapshotGeneratedAtKey = 'snapshot_generated_at';
  static const String _snapshotVersionKey = 'snapshot_version';
  static const String _availableCachedAtKey = 'available_listings_cached_at';
  static const String _mineCachedAtKey = 'my_listings_cached_at';
  static const String _nearbyCachedAtKey = 'nearby_listings_cached_at';
  static const String _claimsCachedAtKey = 'claims_cached_at';
  static const String _notificationsCachedAtKey = 'notifications_cached_at';
  static const String _donorProfileCachedAtKey = 'donor_profile_cached_at';
  static const String _donorStatsCachedAtKey = 'donor_stats_cached_at';
  static const String _ngoProfileCachedAtKey = 'ngo_profile_cached_at';
  static const String _ngoStatsCachedAtKey = 'ngo_stats_cached_at';
  static const String _userCachedAtKey = 'user_cached_at';
  static const String _nearbyLatitudeKey = 'nearby_latitude';
  static const String _nearbyLongitudeKey = 'nearby_longitude';
  static const String _nearbyDistanceKey = 'nearby_distance_meters';
  static const String _unreadCountKey = 'unread_notification_count';

  final AppDatabase _db;

  AppDatabase get database => _db;

  Future<void> close() => _db.close();

  // ---------------------------------------------------------------------
  // Snapshot refresh
  // ---------------------------------------------------------------------

  /// Replace every cached dataset with the contents of [snapshot].
  ///
  /// The whole replacement runs in one transaction so the cache never mixes
  /// two server states. When [nearby] is omitted (snapshot requests without
  /// coordinates do not carry a nearby list) any previously cached nearby
  /// bucket and its metadata are removed so stale nearby listings cannot leak
  /// into offline results.
  Future<void> applySnapshot(
    SyncSnapshotModel snapshot, {
    NearbyQuery? nearby,
    DateTime? appliedAt,
  }) async {
    final raw = snapshot.rawJson;
    final now = appliedAt ?? DateTime.now();
    final generatedAt = snapshot.generatedAt;

    await _db.transaction(() async {
      await _replaceListingsInTransaction(
        availableBucket,
        _asMapList(raw['availableListings']),
      );
      await _replaceListingsInTransaction(
        mineBucket,
        _asMapList(raw['myListings']),
      );

      if (nearby != null) {
        await _replaceListingsInTransaction(
          nearbyBucket,
          _asMapList(raw['nearbyListings']),
        );
        await _setMeta(
          _nearbyLatitudeKey,
          nearby.latitude.toString(),
        );
        await _setMeta(
          _nearbyLongitudeKey,
          nearby.longitude.toString(),
        );
        await _setMeta(
          _nearbyDistanceKey,
          nearby.distanceMeters.toString(),
        );
      } else {
        await (_db.delete(_db.cachedListings)
              ..where((t) => t.bucket.equals(nearbyBucket)))
            .go();
        await _setMeta(_nearbyLatitudeKey, null);
        await _setMeta(_nearbyLongitudeKey, null);
        await _setMeta(_nearbyDistanceKey, null);
        await _setMeta(_nearbyCachedAtKey, null);
      }

      await _replaceClaimsInTransaction(_asMapList(raw['claims']));
      await _replaceNotificationsInTransaction(
        _asMapList(raw['notifications']),
        unreadCount: snapshot.unreadNotificationCount,
      );

      await _cacheProfileInTransaction(
        donorProfileKind,
        _asMap(raw['donorProfile']),
        _donorProfileCachedAtKey,
        now,
      );
      await _cacheProfileInTransaction(
        donorStatsKind,
        _asMap(raw['donorStats']),
        _donorStatsCachedAtKey,
        now,
      );
      await _cacheProfileInTransaction(
        ngoProfileKind,
        _asMap(raw['ngoProfile']),
        _ngoProfileCachedAtKey,
        now,
      );
      await _cacheProfileInTransaction(
        ngoStatsKind,
        _asMap(raw['ngoStats']),
        _ngoStatsCachedAtKey,
        now,
      );
      await _cacheProfileInTransaction(
        userKind,
        _asMap(raw['user']),
        _userCachedAtKey,
        now,
      );

      await _setMeta(_availableCachedAtKey, now.toUtc().toIso8601String());
      await _setMeta(_mineCachedAtKey, now.toUtc().toIso8601String());
      await _setMeta(_claimsCachedAtKey, now.toUtc().toIso8601String());
      await _setMeta(
        _notificationsCachedAtKey,
        now.toUtc().toIso8601String(),
      );
      if (nearby != null) {
        await _setMeta(_nearbyCachedAtKey, now.toUtc().toIso8601String());
      }

      await _setMeta(_snapshotVersionKey, snapshot.version.toString());
      await _setMeta(
        _snapshotGeneratedAtKey,
        (generatedAt ?? now).toUtc().toIso8601String(),
      );
      await _setMeta(
        _lastSyncedAtKey,
        (generatedAt ?? now).toUtc().toIso8601String(),
      );
    });
  }

  // ---------------------------------------------------------------------
  // Listings
  // ---------------------------------------------------------------------

  Future<void> replaceAvailableListings(
    List<Map<String, dynamic>> items, {
    DateTime? cachedAt,
  }) {
    return _db.transaction(() async {
      await _replaceListingsInTransaction(availableBucket, items);
      await _setMeta(
        _availableCachedAtKey,
        (cachedAt ?? DateTime.now()).toUtc().toIso8601String(),
      );
    });
  }

  Future<void> replaceMyListings(
    List<Map<String, dynamic>> items, {
    DateTime? cachedAt,
  }) {
    return _db.transaction(() async {
      await _replaceListingsInTransaction(mineBucket, items);
      await _setMeta(
        _mineCachedAtKey,
        (cachedAt ?? DateTime.now()).toUtc().toIso8601String(),
      );
    });
  }

  Future<void> replaceNearbyListings(
    List<Map<String, dynamic>> items, {
    required NearbyQuery query,
    DateTime? cachedAt,
  }) {
    return _db.transaction(() async {
      await _replaceListingsInTransaction(nearbyBucket, items);
      final now = (cachedAt ?? DateTime.now()).toUtc().toIso8601String();
      await _setMeta(_nearbyCachedAtKey, now);
      await _setMeta(_nearbyLatitudeKey, query.latitude.toString());
      await _setMeta(_nearbyLongitudeKey, query.longitude.toString());
      await _setMeta(_nearbyDistanceKey, query.distanceMeters.toString());
    });
  }

  /// Upsert a listing into the donor's own listings bucket and refresh any
  /// existing copies in other buckets.
  Future<void> upsertMineListing(Map<String, dynamic> raw) async {
    final id = _listingId(raw);
    if (id == null) return;

    await _db.transaction(() async {
      await _upsertListingRow(mineBucket, raw);
      await _updateExistingListingRows(
        raw,
        buckets: const [availableBucket, nearbyBucket],
      );
      await _setMeta(
        _mineCachedAtKey,
        DateTime.now().toUtc().toIso8601String(),
      );
    });
  }

  /// Upsert a listing into the public available bucket.
  Future<void> upsertAvailableListing(Map<String, dynamic> raw) async {
    final id = _listingId(raw);
    if (id == null) return;

    await _db.transaction(() async {
      await _upsertListingRow(availableBucket, raw);
      await _updateExistingListingRows(
        raw,
        buckets: const [mineBucket, nearbyBucket],
      );
    });
  }

  /// Update an existing listing wherever it is cached. If it was not cached
  /// yet, store it in the available bucket when AVAILABLE, otherwise in the
  /// donor's own bucket.
  Future<void> updateListing(Map<String, dynamic> raw) async {
    final id = _listingId(raw);
    if (id == null) return;

    await _db.transaction(() async {
      final updated = await _updateExistingListingRows(raw);
      if (updated == 0) {
        final status = raw['status']?.toString().toUpperCase();
        await _upsertListingRow(
          status == 'AVAILABLE' ? availableBucket : mineBucket,
          raw,
        );
      }
    });
  }

  Future<void> removeListing(String id) async {
    await (_db.delete(_db.cachedListings)..where((t) => t.id.equals(id))).go();
  }

  Future<List<ListingModel>?> getAvailableListings({
    String? category,
    String? status,
  }) async {
    if (await _getMeta(_availableCachedAtKey) == null) {
      return null;
    }

    final rows = await (_db.select(_db.cachedListings)
          ..where((t) => t.bucket.equals(availableBucket))
          ..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    var listings = rows
        .map((row) => _listingFromRow(row))
        .whereType<ListingModel>()
        .toList();

    final normalizedCategory = category?.trim().toUpperCase();
    if (normalizedCategory != null && normalizedCategory.isNotEmpty) {
      listings = listings
          .where(
            (listing) => listing.category.toUpperCase() == normalizedCategory,
          )
          .toList();
    }

    final normalizedStatus = status?.trim().toUpperCase();
    if (normalizedStatus != null && normalizedStatus.isNotEmpty) {
      listings = listings
          .where((listing) => listing.status.toUpperCase() == normalizedStatus)
          .toList();
    }

    return listings;
  }

  Future<List<ListingModel>?> getMyListings() async {
    if (await _getMeta(_mineCachedAtKey) == null) {
      return null;
    }

    final rows = await (_db.select(_db.cachedListings)
          ..where((t) => t.bucket.equals(mineBucket))
          ..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    return rows
        .map((row) => _listingFromRow(row))
        .whereType<ListingModel>()
        .toList();
  }

  /// Offline nearby results: filter cached listings that have coordinates by
  /// the requested radius, closest first.
  Future<List<ListingModel>?> getNearbyListings({
    required double latitude,
    required double longitude,
    required double distanceMeters,
  }) async {
    final hasNearby = await _getMeta(_nearbyCachedAtKey) != null;
    final hasAvailable = await _getMeta(_availableCachedAtKey) != null;

    if (!hasNearby && !hasAvailable) {
      return null;
    }

    final rows = await (_db.select(_db.cachedListings)
          ..where(
            (t) => t.bucket.isIn([availableBucket, nearbyBucket]),
          ))
        .get();

    // Deterministic precedence: the location-specific nearby bucket wins over
    // the general available bucket when the same listing exists in both.
    final orderedRows = rows.toList()
      ..sort((a, b) {
        if (a.bucket == b.bucket) {
          return a.id.compareTo(b.id);
        }
        return a.bucket == availableBucket ? -1 : 1;
      });

    final byId = <String, ListingModel>{};

    for (final row in orderedRows) {
      final listing = _listingFromRow(row);

      if (listing == null) continue;

      final listingLatitude = listing.pickupLatitude;
      final listingLongitude = listing.pickupLongitude;

      if (listingLatitude == null || listingLongitude == null) {
        continue;
      }

      final distance = distanceInMeters(
        fromLatitude: latitude,
        fromLongitude: longitude,
        toLatitude: listingLatitude,
        toLongitude: listingLongitude,
      );

      if (distance <= distanceMeters) {
        byId[listing.id] = listing;
      }
    }

    final distanceById = <String, double>{
      for (final listing in byId.values)
        listing.id: distanceInMeters(
          fromLatitude: latitude,
          fromLongitude: longitude,
          toLatitude: listing.pickupLatitude!,
          toLongitude: listing.pickupLongitude!,
        ),
    };

    final listings = byId.values.toList()
      ..sort((a, b) {
        final byDistance = distanceById[a.id]!.compareTo(distanceById[b.id]!);
        if (byDistance != 0) {
          return byDistance;
        }
        return a.id.compareTo(b.id);
      });

    return listings.take(50).toList();
  }

  Future<ListingModel?> getListing(String id) async {
    final row = await (_db.select(_db.cachedListings)
          ..where((t) => t.id.equals(id))
          ..limit(1))
        .getSingleOrNull();

    return row == null ? null : _listingFromRow(row);
  }

  // ---------------------------------------------------------------------
  // Claims
  // ---------------------------------------------------------------------

  Future<void> replaceClaims(
    List<Map<String, dynamic>> items, {
    DateTime? cachedAt,
  }) {
    return _db.transaction(() async {
      await _replaceClaimsInTransaction(items);
      await _setMeta(
        _claimsCachedAtKey,
        (cachedAt ?? DateTime.now()).toUtc().toIso8601String(),
      );
    });
  }

  Future<void> upsertClaim(Map<String, dynamic> raw) async {
    final id = raw['id']?.toString();

    if (id == null || id.isEmpty) {
      return;
    }

    await _db.transaction(() async {
      await _db.into(_db.cachedClaims).insertOnConflictUpdate(
            _claimRow(raw),
          );

      // Warm the claim list cache even when only a single claim has been seen
      // (for example an offline claim created before the list was fetched).
      await _setMeta(
        _claimsCachedAtKey,
        DateTime.now().toUtc().toIso8601String(),
      );
    });
  }

  Future<List<ClaimModel>?> getClaims() async {
    if (await _getMeta(_claimsCachedAtKey) == null) {
      return null;
    }

    final rows = await (_db.select(_db.cachedClaims)
          ..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    return rows
        .map((row) => _claimFromPayload(row.payload))
        .whereType<ClaimModel>()
        .toList();
  }

  Future<ClaimModel?> getClaim(String id) async {
    final row = await (_db.select(_db.cachedClaims)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    return row == null ? null : _claimFromPayload(row.payload);
  }

  // ---------------------------------------------------------------------
  // Notifications
  // ---------------------------------------------------------------------

  Future<void> replaceNotifications(
    List<Map<String, dynamic>> items, {
    int? unreadCount,
    DateTime? cachedAt,
  }) {
    return _db.transaction(() async {
      await _replaceNotificationsInTransaction(
        items,
        unreadCount: unreadCount,
      );
      await _setMeta(
        _notificationsCachedAtKey,
        (cachedAt ?? DateTime.now()).toUtc().toIso8601String(),
      );
    });
  }

  Future<void> upsertNotification(Map<String, dynamic> raw) async {
    final id = raw['id']?.toString();

    if (id == null || id.isEmpty) {
      return;
    }

    await _db.transaction(() async {
      await _db.into(_db.cachedNotifications).insertOnConflictUpdate(
            _notificationRow(raw),
          );

      if (await _getMeta(_notificationsCachedAtKey) != null) {
        await _recomputeUnread();
      }
    });
  }

  Future<void> setUnreadCount(int count) async {
    await _setMeta(_unreadCountKey, count.toString());
  }

  Future<void> markNotificationRead(
    String id, {
    DateTime? readAt,
  }) async {
    final at = (readAt ?? DateTime.now()).toUtc().toIso8601String();

    await _db.transaction(() async {
      final row = await (_db.select(_db.cachedNotifications)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();

      if (row == null) {
        return;
      }

      final payload = _decodeMap(row.payload) ?? <String, dynamic>{};
      payload['isRead'] = true;
      payload['readAt'] = at;
      payload['updatedAt'] = at;

      await (_db.update(_db.cachedNotifications)
            ..where((t) => t.id.equals(id)))
          .write(
        CachedNotificationsCompanion(
          payload: Value(jsonEncode(payload)),
          isRead: const Value(true),
          updatedAt: Value(DateTime.tryParse(at)?.microsecondsSinceEpoch),
        ),
      );

      if (await _getMeta(_notificationsCachedAtKey) != null) {
        await _recomputeUnread();
      } else {
        final current = int.tryParse(await _getMeta(_unreadCountKey) ?? '');
        if (current != null && current > 0) {
          await _setMeta(_unreadCountKey, (current - 1).toString());
        }
      }
    });
  }

  Future<void> markAllNotificationsRead({DateTime? readAt}) async {
    final at = (readAt ?? DateTime.now()).toUtc().toIso8601String();

    await _db.transaction(() async {
      final rows = await (_db.select(_db.cachedNotifications)
            ..where((t) => t.isRead.equals(false)))
          .get();

      for (final row in rows) {
        final payload = _decodeMap(row.payload) ?? <String, dynamic>{};
        payload['isRead'] = true;
        payload['readAt'] = at;
        payload['updatedAt'] = at;

        await (_db.update(_db.cachedNotifications)
              ..where((t) => t.id.equals(row.id)))
            .write(
          CachedNotificationsCompanion(
            payload: Value(jsonEncode(payload)),
            isRead: const Value(true),
            updatedAt: Value(DateTime.tryParse(at)?.microsecondsSinceEpoch),
          ),
        );
      }

      await _setMeta(_unreadCountKey, '0');
    });
  }

  Future<List<NotificationModel>?> getNotifications() async {
    if (await _getMeta(_notificationsCachedAtKey) == null) {
      return null;
    }

    final rows = await (_db.select(_db.cachedNotifications)
          ..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    return rows
        .map((row) => _notificationFromPayload(row.payload))
        .whereType<NotificationModel>()
        .toList();
  }

  Future<int?> getUnreadCount() async {
    final value = await _getMeta(_unreadCountKey);
    return value == null ? null : int.tryParse(value);
  }

  // ---------------------------------------------------------------------
  // Profiles and stats
  // ---------------------------------------------------------------------

  Future<void> cacheDonorProfile(Map<String, dynamic>? raw) {
    return _cacheProfile(
      donorProfileKind,
      raw,
      _donorProfileCachedAtKey,
    );
  }

  Future<void> cacheDonorStats(Map<String, dynamic>? raw) {
    return _cacheProfile(
      donorStatsKind,
      raw,
      _donorStatsCachedAtKey,
    );
  }

  Future<void> cacheNgoProfile(Map<String, dynamic>? raw) {
    return _cacheProfile(
      ngoProfileKind,
      raw,
      _ngoProfileCachedAtKey,
    );
  }

  Future<void> cacheNgoStats(Map<String, dynamic>? raw) {
    return _cacheProfile(
      ngoStatsKind,
      raw,
      _ngoStatsCachedAtKey,
    );
  }

  Future<void> cacheUser(Map<String, dynamic>? raw) {
    return _cacheProfile(
      userKind,
      raw,
      _userCachedAtKey,
    );
  }

  Future<DonorModel?> getDonorProfile() async {
    final map = await _readProfile(donorProfileKind);
    return map == null ? null : DonorModel.fromJson(map);
  }

  Future<DonorStatsModel?> getDonorStats() async {
    final map = await _readProfile(donorStatsKind);
    return map == null ? null : DonorStatsModel.fromJson(map);
  }

  Future<NgoModel?> getNgoProfile() async {
    final map = await _readProfile(ngoProfileKind);
    return map == null ? null : NgoModel.fromJson(map);
  }

  Future<NgoStatsModel?> getNgoStats() async {
    final map = await _readProfile(ngoStatsKind);
    return map == null ? null : NgoStatsModel.fromJson(map);
  }

  Future<UserModel?> getUser() async {
    final map = await _readProfile(userKind);
    return map == null ? null : UserModel.fromJson(map);
  }

  // ---------------------------------------------------------------------
  // Optimistic patch helpers used by the offline outbox
  // ---------------------------------------------------------------------

  /// Merge [patch] into every cached copy of listing [id].
  ///
  /// The server's `updatedAt` is preserved by default so optimistic edits do
  /// not fabricate a concurrency token: a later queued edit still sends the
  /// last server-issued `expectedUpdatedAt`.
  Future<void> patchListing(
    String id,
    Map<String, dynamic> patch, {
    bool preserveUpdatedAt = true,
  }) async {
    final rows = await (_db.select(_db.cachedListings)
          ..where((t) => t.id.equals(id)))
        .get();

    if (rows.isEmpty) {
      return;
    }

    await _db.transaction(() async {
      for (final row in rows) {
        final existing = _decodeMap(row.payload) ?? <String, dynamic>{};
        final previousUpdatedAt = existing['updatedAt'];
        final merged = <String, dynamic>{
          ...existing,
          ...patch,
          'id': id,
        };
        merged.remove('expectedUpdatedAt');

        if (preserveUpdatedAt) {
          if (previousUpdatedAt == null) {
            merged.remove('updatedAt');
          } else {
            merged['updatedAt'] = previousUpdatedAt;
          }
        }

        await _upsertListingRow(row.bucket, merged);
      }

      if (rows.any((row) => row.bucket == mineBucket)) {
        await _setMeta(
          _mineCachedAtKey,
          DateTime.now().toUtc().toIso8601String(),
        );
      }
    });
  }

  /// Merge [patch] into a cached claim payload and its status column.
  Future<void> patchClaim(String id, Map<String, dynamic> patch) async {
    final row = await (_db.select(_db.cachedClaims)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (row == null) {
      return;
    }

    final existing = _decodeMap(row.payload) ?? <String, dynamic>{};
    final merged = <String, dynamic>{
      ...existing,
      ...patch,
      'id': id,
    };

    await _db.transaction(() async {
      await _db.into(_db.cachedClaims).insertOnConflictUpdate(
            _claimRow(merged),
          );
      await _setMeta(
        _claimsCachedAtKey,
        DateTime.now().toUtc().toIso8601String(),
      );
    });
  }

  Future<void> removeClaim(String id) async {
    await (_db.delete(_db.cachedClaims)..where((t) => t.id.equals(id))).go();
  }

  /// Merge [patch] into a cached profile payload, creating the row if needed.
  Future<void> patchCachedProfile(
    String kind,
    Map<String, dynamic> patch,
  ) async {
    final row = await (_db.select(_db.cachedProfiles)
          ..where((t) => t.kind.equals(kind)))
        .getSingleOrNull();

    final existing = row?.payload == null
        ? <String, dynamic>{}
        : (_decodeMap(row!.payload!) ?? <String, dynamic>{});
    final merged = <String, dynamic>{
      ...existing,
      ...patch,
    };

    final metaKey = switch (kind) {
      donorProfileKind => _donorProfileCachedAtKey,
      donorStatsKind => _donorStatsCachedAtKey,
      ngoProfileKind => _ngoProfileCachedAtKey,
      ngoStatsKind => _ngoStatsCachedAtKey,
      userKind => _userCachedAtKey,
      _ => _donorProfileCachedAtKey,
    };

    await _db.transaction(() async {
      await _db.into(_db.cachedProfiles).insertOnConflictUpdate(
            CachedProfilesCompanion(
              kind: Value(kind),
              payload: Value(jsonEncode(merged)),
              updatedAt: Value(_micros(merged['updatedAt'])),
            ),
          );
      await _setMeta(metaKey, DateTime.now().toUtc().toIso8601String());
    });
  }

  // ---------------------------------------------------------------------
  // Outbox (durable offline write queue)
  // ---------------------------------------------------------------------

  Future<OutboxItem> enqueueOutbox({
    required String operation,
    String? entityId,
    String? tempId,
    required String label,
    required Map<String, dynamic> payload,
    required String idempotencyKey,
    DateTime? enqueuedAt,
  }) async {
    final now = (enqueuedAt ?? DateTime.now()).toUtc();
    final id = generateUuidV4();

    await _db.transaction(() async {
      final last = await (_db.select(_db.outboxQueueRows)
            ..orderBy([(t) => OrderingTerm.desc(t.position)])
            ..limit(1))
          .getSingleOrNull();
      final position = (last?.position ?? 0) + 1;

      await _db.into(_db.outboxQueueRows).insert(
            OutboxQueueRowsCompanion.insert(
              id: id,
              position: position,
              operation: operation,
              entityId: Value(entityId),
              tempId: Value(tempId),
              label: label,
              payload: jsonEncode(payload),
              idempotencyKey: idempotencyKey,
              status: const Value(OutboxStatus.pending),
              attempts: const Value(0),
              createdAt: now.microsecondsSinceEpoch,
              updatedAt: now.microsecondsSinceEpoch,
            ),
          );
    });

    return OutboxItem(
      id: id,
      operation: operation,
      entityId: entityId,
      tempId: tempId,
      label: label,
      payload: payload,
      idempotencyKey: idempotencyKey,
      status: OutboxStatus.pending,
      attempts: 0,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<List<OutboxItem>> getOutboxItems() async {
    final rows = await (_db.select(_db.outboxQueueRows)
          ..orderBy([(t) => OrderingTerm.asc(t.position)]))
        .get();

    return rows.map(_outboxItemFromRow).toList();
  }

  Future<OutboxItem?> getOutboxItem(String id) async {
    final row = await (_db.select(_db.outboxQueueRows)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    return row == null ? null : _outboxItemFromRow(row);
  }

  Future<void> saveOutboxItem(OutboxItem item) async {
    await (_db.update(_db.outboxQueueRows)
          ..where((t) => t.id.equals(item.id)))
        .write(
      OutboxQueueRowsCompanion(
        operation: Value(item.operation),
        entityId: Value(item.entityId),
        tempId: Value(item.tempId),
        label: Value(item.label),
        payload: Value(jsonEncode(item.payload)),
        idempotencyKey: Value(item.idempotencyKey),
        status: Value(item.status),
        attempts: Value(item.attempts),
        lastError: Value(item.lastError),
        errorCode: Value(item.errorCode),
        conflictPayload: Value(
          item.conflictPayload == null
              ? null
              : jsonEncode(item.conflictPayload),
        ),
        updatedAt: Value(item.updatedAt.toUtc().microsecondsSinceEpoch),
        attemptedAt: Value(item.attemptedAt?.toUtc().microsecondsSinceEpoch),
        nextAttemptAt: Value(
          item.nextAttemptAt?.toUtc().microsecondsSinceEpoch,
        ),
      ),
    );
  }

  Future<void> updateOutboxPayload(
    String id,
    Map<String, dynamic> payload, {
    DateTime? updatedAt,
  }) async {
    await (_db.update(_db.outboxQueueRows)
          ..where((t) => t.id.equals(id)))
        .write(
      OutboxQueueRowsCompanion(
        payload: Value(jsonEncode(payload)),
        updatedAt: Value(
          (updatedAt ?? DateTime.now()).toUtc().microsecondsSinceEpoch,
        ),
      ),
    );
  }

  Future<OutboxItem?> markOutboxSyncing(
    String id, {
    DateTime? at,
  }) async {
    final item = await getOutboxItem(id);
    if (item == null) return null;

    final now = (at ?? DateTime.now()).toUtc();
    final updated = item.copyWith(
      status: OutboxStatus.syncing,
      attempts: item.attempts + 1,
      attemptedAt: now,
      updatedAt: now,
      clearError: true,
      clearConflict: true,
      clearNextAttemptAt: true,
    );
    await saveOutboxItem(updated);
    return updated;
  }

  Future<void> markOutboxPending(
    String id, {
    String? error,
    String? errorCode,
    DateTime? nextAttemptAt,
    DateTime? at,
  }) async {
    final item = await getOutboxItem(id);
    if (item == null) return;

    final now = (at ?? DateTime.now()).toUtc();
    final updated = item.copyWith(
      status: OutboxStatus.pending,
      lastError: error,
      errorCode: errorCode,
      clearError: error == null && errorCode == null,
      clearConflict: true,
      nextAttemptAt: nextAttemptAt?.toUtc(),
      clearNextAttemptAt: nextAttemptAt == null,
      updatedAt: now,
    );
    await saveOutboxItem(updated);
  }

  Future<void> markOutboxFailed(
    String id, {
    required String error,
    String? errorCode,
    Map<String, dynamic>? conflictPayload,
    DateTime? at,
  }) async {
    final item = await getOutboxItem(id);
    if (item == null) return;

    final now = (at ?? DateTime.now()).toUtc();
    final updated = item.copyWith(
      status: OutboxStatus.failed,
      lastError: error,
      errorCode: errorCode,
      conflictPayload: conflictPayload,
      clearConflict: conflictPayload == null,
      clearNextAttemptAt: true,
      updatedAt: now,
    );
    await saveOutboxItem(updated);
  }

  Future<void> retryOutboxItem(String id, {DateTime? at}) async {
    final item = await getOutboxItem(id);
    if (item == null) return;

    final now = (at ?? DateTime.now()).toUtc();

    // A stale-conflict or failed-precondition retry should pick up the latest
    // server timestamp instead of replaying the rejected one. Clearing it
    // makes the coordinator resolve the current value (via 428) and retry.
    var payload = item.payload;
    final resetPrecondition = item.isConflict ||
        item.errorCode == OutboxErrorCode.preconditionRequired ||
        item.preconditionRetried;
    if (resetPrecondition) {
      payload = _stripPrecondition(payload);
    }

    final updated = item.copyWith(
      status: OutboxStatus.pending,
      payload: payload,
      attempts: 0,
      clearError: true,
      clearConflict: true,
      clearNextAttemptAt: true,
      updatedAt: now,
    );
    await saveOutboxItem(updated);
  }

  Map<String, dynamic> _stripPrecondition(Map<String, dynamic> payload) {
    final copy = _decodeMap(jsonEncode(payload)) ?? <String, dynamic>{};
    copy.remove('preconditionRetried');

    final body = _asMap(copy['body']);
    if (body != null) {
      body.remove('expectedUpdatedAt');
      copy['body'] = body;
    }

    final query = _asMap(copy['query']);
    if (query != null) {
      query.remove('expectedUpdatedAt');
      copy['query'] = query;
    }

    return copy;
  }

  Future<void> removeOutboxItem(String id) async {
    await (_db.delete(_db.outboxQueueRows)..where((t) => t.id.equals(id)))
        .go();
  }

  Future<void> clearOutbox() async {
    await _db.delete(_db.outboxQueueRows).go();
  }

  /// Any row left in `syncing` was interrupted by a crash/force-quit.
  Future<void> resetSyncingOutboxToPending() async {
    final rows = await (_db.select(_db.outboxQueueRows)
          ..where((t) => t.status.equals(OutboxStatus.syncing)))
        .get();

    if (rows.isEmpty) return;

    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      for (final row in rows) {
        await (_db.update(_db.outboxQueueRows)
              ..where((t) => t.id.equals(row.id)))
            .write(
          OutboxQueueRowsCompanion(
            status: const Value(OutboxStatus.pending),
            updatedAt: Value(now.microsecondsSinceEpoch),
          ),
        );
      }
    });
  }

  /// Replace every exact occurrence of [oldId] in queued entity ids and
  /// payloads with [newId] after a local temp id has been reconciled with the
  /// server-assigned id.
  Future<void> remapOutboxReferences(String oldId, String newId) async {
    if (oldId == newId) return;

    final rows = await _db.select(_db.outboxQueueRows).get();
    if (rows.isEmpty) return;

    final now = DateTime.now().toUtc().microsecondsSinceEpoch;

    await _db.transaction(() async {
      for (final row in rows) {
        final payload = _decodeMap(row.payload) ?? <String, dynamic>{};
        final replaced = _replaceExactString(payload, oldId, newId);
        final newEntityId =
            row.entityId == oldId ? newId : row.entityId;
        final newTempId = row.tempId == oldId ? newId : row.tempId;
        final payloadChanged =
            jsonEncode(replaced) != row.payload;

        if (newEntityId == row.entityId &&
            newTempId == row.tempId &&
            !payloadChanged) {
          continue;
        }

        await (_db.update(_db.outboxQueueRows)
              ..where((t) => t.id.equals(row.id)))
            .write(
          OutboxQueueRowsCompanion(
            entityId: Value(newEntityId),
            tempId: Value(newTempId),
            payload: Value(jsonEncode(replaced)),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }

  /// After an offline-created listing gets its server id, queued edits and
  /// deletes against the temp id can immediately send the server timestamp.
  Future<void> setListingExpectedUpdatedAtForPending(
    String listingId,
    String updatedAt,
  ) async {
    final rows = await (_db.select(_db.outboxQueueRows)
          ..where(
            (t) =>
                t.entityId.equals(listingId) &
                t.status.equals(OutboxStatus.pending),
          ))
        .get();

    final now = DateTime.now().toUtc().microsecondsSinceEpoch;

    await _db.transaction(() async {
      for (final row in rows) {
        final payload = _decodeMap(row.payload) ?? <String, dynamic>{};

        if (row.operation == OutboxOperation.listingUpdate) {
          final body = _asMap(payload['body']) ?? <String, dynamic>{};
          body['expectedUpdatedAt'] = updatedAt;
          payload['body'] = body;
        } else if (row.operation == OutboxOperation.listingDelete) {
          final query = _asMap(payload['query']) ?? <String, dynamic>{};
          query['expectedUpdatedAt'] = updatedAt;
          payload['query'] = query;
        } else {
          continue;
        }

        // A fresh timestamp from a prior successful write deserves its own
        // single 428 retry if another device races us.
        payload.remove('preconditionRetried');

        await (_db.update(_db.outboxQueueRows)
              ..where((t) => t.id.equals(row.id)))
            .write(
          OutboxQueueRowsCompanion(
            payload: Value(jsonEncode(payload)),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }

  /// Update cached claims that referenced a temp listing id.
  Future<void> remapCachedListingReferences(
    String oldId,
    String newId,
  ) async {
    if (oldId == newId) return;

    final rows = await _db.select(_db.cachedClaims).get();
    await _db.transaction(() async {
      for (final row in rows) {
        if (!row.payload.contains('"$oldId"')) continue;
        final payload = _decodeMap(row.payload);
        if (payload == null) continue;
        final replaced = _replaceExactString(payload, oldId, newId);
        await _db.into(_db.cachedClaims).insertOnConflictUpdate(
              _claimRow(replaced),
            );
      }
    });
  }

  // ---------------------------------------------------------------------
  // Metadata and maintenance
  // ---------------------------------------------------------------------

  Future<CacheMetadata> getMetadata() async {
    final rows = await _db.select(_db.syncMetadataRows).get();
    final values = <String, String?>{
      for (final row in rows) row.key: row.value,
    };

    DateTime? date(String key) {
      final value = values[key];
      return value == null ? null : DateTime.tryParse(value);
    }

    double? number(String key) {
      final value = values[key];
      return value == null ? null : double.tryParse(value);
    }

    int? integer(String key) {
      final value = values[key];
      return value == null ? null : int.tryParse(value);
    }

    return CacheMetadata(
      lastSyncedAt: date(_lastSyncedAtKey),
      snapshotGeneratedAt: date(_snapshotGeneratedAtKey),
      snapshotVersion: integer(_snapshotVersionKey),
      availableListingsCachedAt: date(_availableCachedAtKey),
      myListingsCachedAt: date(_mineCachedAtKey),
      nearbyListingsCachedAt: date(_nearbyCachedAtKey),
      claimsCachedAt: date(_claimsCachedAtKey),
      notificationsCachedAt: date(_notificationsCachedAtKey),
      donorProfileCachedAt: date(_donorProfileCachedAtKey),
      donorStatsCachedAt: date(_donorStatsCachedAtKey),
      ngoProfileCachedAt: date(_ngoProfileCachedAtKey),
      ngoStatsCachedAt: date(_ngoStatsCachedAtKey),
      userCachedAt: date(_userCachedAtKey),
      nearbyLatitude: number(_nearbyLatitudeKey),
      nearbyLongitude: number(_nearbyLongitudeKey),
      nearbyDistanceMeters: number(_nearbyDistanceKey),
      unreadNotificationCount: integer(_unreadCountKey),
    );
  }

  Future<DateTime?> getLastSyncedAt() async {
    final value = await _getMeta(_lastSyncedAtKey);
    return value == null ? null : DateTime.tryParse(value);
  }

  /// Remove every cached row. Kept as a cache-level primitive for tests and
  /// the logout wipe added in the sync outbox milestone.
  Future<void> clear() async {
    await _db.transaction(() async {
      await _db.delete(_db.cachedListings).go();
      await _db.delete(_db.cachedClaims).go();
      await _db.delete(_db.cachedNotifications).go();
      await _db.delete(_db.cachedProfiles).go();
      await _db.delete(_db.syncMetadataRows).go();
      await _db.delete(_db.outboxQueueRows).go();
    });
  }

  // ---------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------

  Future<void> _replaceListingsInTransaction(
    String bucket,
    List<Map<String, dynamic>> items,
  ) async {
    await (_db.delete(_db.cachedListings)
          ..where((t) => t.bucket.equals(bucket)))
        .go();

    final rows = <CachedListingsCompanion>[];

    for (final item in items) {
      if (_listingId(item) == null) continue;
      rows.add(_listingRow(bucket, item));
    }

    if (rows.isNotEmpty) {
      await _db.batch((batch) {
        batch.insertAll(
          _db.cachedListings,
          rows,
          mode: InsertMode.insertOrReplace,
        );
      });
    }
  }

  Future<void> _upsertListingRow(
    String bucket,
    Map<String, dynamic> raw,
  ) {
    return _db.into(_db.cachedListings).insertOnConflictUpdate(
          _listingRow(bucket, raw),
        );
  }

  Future<int> _updateExistingListingRows(
    Map<String, dynamic> raw, {
    List<String>? buckets,
  }) async {
    final id = _listingId(raw);
    if (id == null) return 0;

    final query = _db.select(_db.cachedListings)
      ..where((t) => t.id.equals(id));

    if (buckets != null) {
      query.where((t) => t.bucket.isIn(buckets));
    }

    final existing = await query.get();
    if (existing.isEmpty) return 0;

    for (final row in existing) {
      await _db.into(_db.cachedListings).insertOnConflictUpdate(
            _listingRow(row.bucket, raw),
          );
    }

    return existing.length;
  }

  Future<void> _replaceClaimsInTransaction(
    List<Map<String, dynamic>> items,
  ) async {
    await _db.delete(_db.cachedClaims).go();

    final rows = <CachedClaimsCompanion>[];

    for (final item in items) {
      final id = item['id']?.toString();
      if (id == null || id.isEmpty) continue;
      rows.add(_claimRow(item));
    }

    if (rows.isNotEmpty) {
      await _db.batch((batch) {
        batch.insertAll(
          _db.cachedClaims,
          rows,
          mode: InsertMode.insertOrReplace,
        );
      });
    }
  }

  Future<void> _replaceNotificationsInTransaction(
    List<Map<String, dynamic>> items, {
    int? unreadCount,
  }) async {
    await _db.delete(_db.cachedNotifications).go();

    final rows = <CachedNotificationsCompanion>[];
    var computedUnread = 0;

    for (final item in items) {
      final id = item['id']?.toString();
      if (id == null || id.isEmpty) continue;
      if (item['isRead'] != true) {
        computedUnread++;
      }
      rows.add(_notificationRow(item));
    }

    if (rows.isNotEmpty) {
      await _db.batch((batch) {
        batch.insertAll(
          _db.cachedNotifications,
          rows,
          mode: InsertMode.insertOrReplace,
        );
      });
    }

    await _setMeta(
      _unreadCountKey,
      (unreadCount ?? computedUnread).toString(),
    );
  }

  Future<void> _recomputeUnread() async {
    final unreadRows = await (_db.select(_db.cachedNotifications)
          ..where((t) => t.isRead.equals(false)))
        .get();

    await _setMeta(_unreadCountKey, unreadRows.length.toString());
  }

  Future<void> _cacheProfile(
    String kind,
    Map<String, dynamic>? raw,
    String metaKey,
  ) {
    return _db.transaction(() async {
      await _cacheProfileInTransaction(
        kind,
        raw,
        metaKey,
        DateTime.now(),
      );
    });
  }

  Future<void> _cacheProfileInTransaction(
    String kind,
    Map<String, dynamic>? raw,
    String metaKey,
    DateTime cachedAt,
  ) async {
    await _db.into(_db.cachedProfiles).insertOnConflictUpdate(
          CachedProfilesCompanion(
            kind: Value(kind),
            payload: Value(raw == null ? null : jsonEncode(raw)),
            updatedAt: Value(_micros(raw?['updatedAt'])),
          ),
        );

    await _setMeta(metaKey, cachedAt.toUtc().toIso8601String());
  }

  Future<Map<String, dynamic>?> _readProfile(String kind) async {
    final row = await (_db.select(_db.cachedProfiles)
          ..where((t) => t.kind.equals(kind)))
        .getSingleOrNull();

    if (row == null || row.payload == null) {
      return null;
    }

    return _decodeMap(row.payload!);
  }

  Future<String?> _getMeta(String key) async {
    final row = await (_db.select(_db.syncMetadataRows)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();

    return row?.value;
  }

  Future<void> _setMeta(String key, String? value) {
    return _db.into(_db.syncMetadataRows).insertOnConflictUpdate(
          SyncMetadataRowsCompanion.insert(
            key: key,
            value: Value(value),
          ),
        );
  }

  CachedListingsCompanion _listingRow(
    String bucket,
    Map<String, dynamic> raw,
  ) {
    return CachedListingsCompanion.insert(
      bucket: bucket,
      id: _listingId(raw)!,
      payload: jsonEncode(raw),
      status: Value(raw['status']?.toString() ?? 'AVAILABLE'),
      category: Value(raw['category']?.toString() ?? ''),
      expiryAt: Value(_micros(raw['expiryDate'])),
      createdAt: Value(_micros(raw['createdAt'])),
      updatedAt: Value(_micros(raw['updatedAt'])),
      latitude: Value(_toDouble(raw['pickupLatitude'])),
      longitude: Value(_toDouble(raw['pickupLongitude'])),
    );
  }

  CachedClaimsCompanion _claimRow(Map<String, dynamic> raw) {
    return CachedClaimsCompanion.insert(
      id: raw['id'].toString(),
      payload: jsonEncode(raw),
      status: Value(raw['status']?.toString() ?? 'PENDING'),
      createdAt: Value(_micros(raw['createdAt'])),
      updatedAt: Value(_micros(raw['updatedAt'])),
    );
  }

  CachedNotificationsCompanion _notificationRow(
    Map<String, dynamic> raw,
  ) {
    return CachedNotificationsCompanion.insert(
      id: raw['id'].toString(),
      payload: jsonEncode(raw),
      isRead: Value(raw['isRead'] == true),
      createdAt: Value(_micros(raw['createdAt'])),
      updatedAt: Value(_micros(raw['updatedAt'])),
    );
  }

  OutboxItem _outboxItemFromRow(OutboxQueueRow row) {
    return OutboxItem(
      id: row.id,
      operation: row.operation,
      entityId: row.entityId,
      tempId: row.tempId,
      label: row.label,
      payload: _decodeMap(row.payload) ?? <String, dynamic>{},
      idempotencyKey: row.idempotencyKey,
      status: row.status,
      attempts: row.attempts,
      lastError: row.lastError,
      errorCode: row.errorCode,
      conflictPayload: row.conflictPayload == null
          ? null
          : _decodeMap(row.conflictPayload!),
      createdAt: DateTime.fromMicrosecondsSinceEpoch(
        row.createdAt,
        isUtc: true,
      ),
      updatedAt: DateTime.fromMicrosecondsSinceEpoch(
        row.updatedAt,
        isUtc: true,
      ),
      attemptedAt: row.attemptedAt == null
          ? null
          : DateTime.fromMicrosecondsSinceEpoch(
              row.attemptedAt!,
              isUtc: true,
            ),
      nextAttemptAt: row.nextAttemptAt == null
          ? null
          : DateTime.fromMicrosecondsSinceEpoch(
              row.nextAttemptAt!,
              isUtc: true,
            ),
    );
  }

  static dynamic _replaceExactString(
    dynamic value,
    String oldValue,
    String newValue,
  ) {
    if (value is String) {
      return value == oldValue ? newValue : value;
    }
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(
          key.toString(),
          _replaceExactString(item, oldValue, newValue),
        ),
      );
    }
    if (value is List) {
      return value
          .map((item) => _replaceExactString(item, oldValue, newValue))
          .toList();
    }
    return value;
  }

  ListingModel? _listingFromRow(CachedListing row) {
    final map = _decodeMap(row.payload);
    return map == null ? null : ListingModel.fromJson(map);
  }

  ClaimModel? _claimFromPayload(String payload) {
    final map = _decodeMap(payload);
    return map == null ? null : ClaimModel.fromJson(map);
  }

  NotificationModel? _notificationFromPayload(String payload) {
    final map = _decodeMap(payload);
    return map == null ? null : NotificationModel.fromJson(map);
  }

  static String? _listingId(Map<String, dynamic> raw) {
    final id = raw['id']?.toString();
    return id == null || id.isEmpty ? null : id;
  }

  static Map<String, dynamic>? _decodeMap(String payload) {
    try {
      final decoded = jsonDecode(payload);
      return _asMap(decoded);
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }

    return null;
  }

  static List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) {
      return const [];
    }

    final result = <Map<String, dynamic>>[];

    for (final item in value) {
      final map = _asMap(item);
      if (map != null) {
        result.add(map);
      }
    }

    return result;
  }

  static int? _micros(dynamic value) {
    if (value == null) return null;
    final parsed = DateTime.tryParse(value.toString());
    return parsed?.toUtc().microsecondsSinceEpoch;
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }
}
