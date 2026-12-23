import '../core/errors/app_exception.dart';
import '../core/utils/id_generator.dart';
import '../data/cache/local_cache.dart';
import '../models/donor_model.dart';
import '../models/donor_stats_model.dart';
import '../models/ngo_model.dart';
import '../services/api_service.dart';
import '../services/outbox_service.dart';

class ProfileRepository {
  final ApiService _api;
  final CacheLookup? _cache;
  final OutboxService? _outbox;

  ProfileRepository(
    this._api, {
    CacheLookup? cache,
    OutboxService? outbox,
  })  : _cache = cache,
        _outbox = outbox;

  Future<DonorModel?> getMyDonorProfile() async {
    final cache = await resolveCache(_cache);

    try {
      final response =
      await _api.get('/donors/me');

      final raw = _unwrapMap(response);
      await cache?.cacheDonorProfile(raw.isEmpty ? null : raw);

      return DonorModel.fromJson(raw);
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getDonorProfile();

        if (cached != null) {
          return cached;
        }
      }

      return null;
    }
  }

  Future<DonorStatsModel> getMyDonorStats() async {
    final cache = await resolveCache(_cache);

    try {
      final response =
      await _api.get('/donors/me/stats');

      final raw = _unwrapMap(response);
      await cache?.cacheDonorStats(raw.isEmpty ? null : raw);

      return DonorStatsModel.fromJson(raw);
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getDonorStats();

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  Future<DonorModel> updateDonorProfile({
    required String id,
    required String orgName,
    required String orgType,
    required String address,
    required String contactPerson,
    String? phone,
    double? latitude,
    double? longitude,
  }) async {
    final idempotencyKey = generateUuidV4();
    final body = <String, dynamic>{
      'orgName': orgName,
      'orgType': orgType,
      'address': address,
      'contactPerson': contactPerson,
      'phone': phone,
      'latitude': latitude,
      'longitude': longitude,
    };

    try {
      final response = await _api.put(
        '/donors/$id',
        body: body,
        idempotencyKey: idempotencyKey,
      );

      final raw = _unwrapMap(response);
      final cache = await resolveCache(_cache);
      await cache?.cacheDonorProfile(raw.isEmpty ? null : raw);

      return DonorModel.fromJson(raw);
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }

      final cache = await resolveCache(_cache);
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        rethrow;
      }

      return outbox.queueDonorProfileUpdate(
        cache: cache,
        idempotencyKey: idempotencyKey,
        id: id,
        body: body,
      );
    }
  }

  Future<NgoModel?> getMyNgoProfile() async {
    final cache = await resolveCache(_cache);

    try {
      final response =
      await _api.get('/ngos/me');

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

  Future<DonorModel> createDonorProfile({
    required String orgName,
    required String orgType,
    required String address,
    required String contactPerson,
    String? phone,
    double? latitude,
    double? longitude,
  }) async {
    final response = await _api.post(
      '/donors',
      body: {
        'orgName': orgName,
        'orgType': orgType,
        'address': address,
        'contactPerson': contactPerson,
        'phone': phone,
        if (latitude != null)
          'latitude': latitude,
        if (longitude != null)
          'longitude': longitude,
      },
    );

    final raw = _unwrapMap(response);
    final cache = await resolveCache(_cache);
    await cache?.cacheDonorProfile(raw.isEmpty ? null : raw);

    return DonorModel.fromJson(raw);
  }

  Future<NgoModel> createNgoProfile({
    required String orgName,
    required String registrationNumber,
    required String address,
    required String contactPerson,
    required String serviceArea,
    double? latitude,
    double? longitude,
  }) async {
    final response = await _api.post(
      '/ngos',
      body: {
        'orgName': orgName,
        'regNumber': registrationNumber,
        'address': address,
        'contactPerson': contactPerson,
        'serviceArea': serviceArea,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
      },
    );

    final raw = _unwrapMap(response);
    final cache = await resolveCache(_cache);
    await cache?.cacheNgoProfile(raw.isEmpty ? null : raw);

    return NgoModel.fromJson(raw);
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
