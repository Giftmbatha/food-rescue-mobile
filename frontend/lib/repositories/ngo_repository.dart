import '../core/errors/app_exception.dart';
import '../core/utils/id_generator.dart';
import '../data/cache/local_cache.dart';
import '../models/ngo_model.dart';
import '../models/ngo_stats_model.dart';
import '../services/api_service.dart';
import '../services/outbox_service.dart';

class NgoRepository {
  final ApiService _api;
  final CacheLookup? _cache;
  final OutboxService? _outbox;

  NgoRepository(
    this._api, {
    CacheLookup? cache,
    OutboxService? outbox,
  })  : _cache = cache,
        _outbox = outbox;

  Future<NgoModel?> getMyProfile() async {
    final cache = await resolveCache(_cache);

    try {
      final response = await _api.get(
        '/ngos/me',
      );

      final raw = _unwrapMap(response);
      await cache?.cacheNgoProfile(raw.isEmpty ? null : raw);

      return NgoModel.fromJson(raw);
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getNgoProfile();

        if (cached != null) {
          return cached;
        }
      }

      return null;
    }
  }

  Future<NgoModel> updateProfile({
    required String id,
    required String orgName,
    required String regNumber,
    required String address,
    String? phone,
    String? contactPerson,
    String? serviceArea,
    double? latitude,
    double? longitude,
  }) async {
    final idempotencyKey = generateUuidV4();
    final body = <String, dynamic>{
      'orgName': orgName,
      'regNumber': regNumber,
      'address': address,
      'phone': phone,
      'contactPerson': contactPerson,
      'serviceArea': serviceArea,
      'latitude': latitude,
      'longitude': longitude,
    };

    try {
      final response = await _api.put(
        '/ngos/$id',
        body: body,
        idempotencyKey: idempotencyKey,
      );

      final raw = _unwrapMap(response);
      final cache = await resolveCache(_cache);
      await cache?.cacheNgoProfile(raw.isEmpty ? null : raw);

      return NgoModel.fromJson(raw);
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }

      final cache = await resolveCache(_cache);
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        rethrow;
      }

      return outbox.queueNgoProfileUpdate(
        cache: cache,
        idempotencyKey: idempotencyKey,
        id: id,
        body: body,
      );
    }
  }

  Future<NgoStatsModel> getMyStats() async {
    final cache = await resolveCache(_cache);

    try {
      final response = await _api.get(
        '/ngos/me/stats',
      );

      final raw = _unwrapMap(response);
      await cache?.cacheNgoStats(raw.isEmpty ? null : raw);

      return NgoStatsModel.fromJson(raw);
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getNgoStats();

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  Map<String, dynamic> _unwrapMap(
      dynamic response,
      ) {
    if (response is! Map<String, dynamic>) {
      return {};
    }

    final data = response['data'];

    if (data is Map<String, dynamic>) {
      return data;
    }

    return response;
  }
}
