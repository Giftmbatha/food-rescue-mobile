import '../data/cache/local_cache.dart';
import '../models/sync_snapshot_model.dart';
import '../services/api_service.dart';

/// Pulls the full offline snapshot (`GET /api/v1/sync/snapshot`) and replaces
/// the local read cache atomically.
class SyncRepository {
  /// Snapshot contract version this client understands.
  static const int supportedVersion = 1;

  static const double defaultNearbyDistanceMeters = 5000;

  final ApiService _api;
  final CacheLookup? _cacheLookup;

  SyncRepository(this._api, {CacheLookup? cache}) : _cacheLookup = cache;

  Future<SyncSnapshotModel> fetchSnapshot({
    double? latitude,
    double? longitude,
    double? distanceMeters,
  }) async {
    final hasLocation = latitude != null && longitude != null;
    final query = <String, String>{
      if (latitude != null) 'latitude': latitude.toString(),
      if (longitude != null) 'longitude': longitude.toString(),
      if (distanceMeters != null) 'distanceMeters': distanceMeters.toString(),
    };

    final response = await _api.get(
      '/sync/snapshot',
      queryParameters: query.isEmpty ? null : query,
    );

    final snapshot = SyncSnapshotModel.fromJson(_unwrapMap(response));

    // A newer server contract may shape data differently; keep using cached
    // data and typed fields we understand instead of poisoning the cache.
    if (snapshot.version != supportedVersion) {
      return snapshot;
    }

    final cache = await resolveCache(_cacheLookup);

    if (cache != null) {
      // A snapshot replaces every dataset. While offline writes are still
      // queued, applying it would erase optimistic rows that have not reached
      // the server yet; the coordinator refreshes once the queue drains.
      final queued = await cache.getOutboxItems();
      if (queued.isEmpty) {
        await cache.applySnapshot(
          snapshot,
          nearby: hasLocation
              ? NearbyQuery(
                  latitude: latitude,
                  longitude: longitude,
                  distanceMeters:
                      distanceMeters ?? defaultNearbyDistanceMeters,
                )
              : null,
        );
      }
    }

    return snapshot;
  }

  /// Background refresh used on sign-in and app resume. Never throws; returns
  /// whether the snapshot was fetched and applied.
  Future<bool> refreshCache({
    double? latitude,
    double? longitude,
    double? distanceMeters,
  }) async {
    try {
      final snapshot = await fetchSnapshot(
        latitude: latitude,
        longitude: longitude,
        distanceMeters: distanceMeters,
      );
      return snapshot.version == supportedVersion;
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> _unwrapMap(dynamic response) {
    if (response is! Map<String, dynamic>) {
      return const {};
    }

    final data = response['data'];

    if (data is Map<String, dynamic> && _looksLikeSnapshot(data)) {
      return data;
    }

    return response;
  }

  bool _looksLikeSnapshot(Map<String, dynamic> map) {
    return map.containsKey('version') ||
        map.containsKey('availableListings') ||
        map.containsKey('generatedAt');
  }
}
