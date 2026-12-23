import '../core/errors/app_exception.dart';
import '../data/cache/local_cache.dart';
import '../models/ngo_model.dart';
import '../models/ngo_stats_model.dart';
import '../services/api_service.dart';

class NgoRepository {
  final ApiService _api;
  final CacheLookup? _cache;

  NgoRepository(this._api, {CacheLookup? cache}) : _cache = cache;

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
    final response = await _api.put(
      '/ngos/$id',
      body: {
        'orgName': orgName,
        'regNumber': regNumber,
        'address': address,
        'phone': phone,
        'contactPerson': contactPerson,
        'serviceArea': serviceArea,
        'latitude': latitude,
        'longitude': longitude,
      },
    );

    final raw = _unwrapMap(response);
    final cache = await resolveCache(_cache);
    await cache?.cacheNgoProfile(raw.isEmpty ? null : raw);

    return NgoModel.fromJson(raw);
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
