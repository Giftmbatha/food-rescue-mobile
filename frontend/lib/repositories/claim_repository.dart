import '../core/errors/app_exception.dart';
import '../data/cache/local_cache.dart';
import '../models/claim_model.dart';
import '../services/api_service.dart';

class ClaimRepository {
  final ApiService _api;
  final CacheLookup? _cache;

  ClaimRepository(this._api, {CacheLookup? cache}) : _cache = cache;

  Future<ClaimModel> createClaim({
    required String listingId,
    required DateTime proposedPickupTime,
    String? message,
  }) async {
    final response = await _api.post(
      '/claims',
      body: {
        'listingId': listingId,
        'proposedPickupTime':
        proposedPickupTime.toIso8601String(),
        if (message != null &&
            message.trim().isNotEmpty)
          'message': message.trim(),
      },
    );

    final raw = _unwrapMap(response);
    await _cacheClaim(raw);

    return ClaimModel.fromJson(raw);
  }

  Future<ClaimModel> getClaim(
      String claimId,
      ) async {
    final cache = await resolveCache(_cache);

    try {
      final response = await _api.get(
        '/claims/$claimId',
      );

      final raw = _unwrapMap(response);
      await cache?.upsertClaim(raw);

      return ClaimModel.fromJson(raw);
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getClaim(claimId);

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  Future<List<ClaimModel>> getMyClaims({
    int page = 0,
    int size = 20,
  }) async {
    final cache = await resolveCache(_cache);

    try {
      final response = await _api.get(
        '/claims?page=$page&size=$size',
      );

      if (response is! Map<String, dynamic>) {
        return [];
      }

      final content = response['content'];

      if (content is! List) {
        return [];
      }

      final raw = content
          .whereType<Map<String, dynamic>>()
          .toList();

      if (page == 0) {
        await cache?.replaceClaims(raw);
      }

      return raw.map(ClaimModel.fromJson).toList();
    } catch (error) {
      if (isOfflineFailure(error) && page == 0) {
        final cached = await cache?.getClaims();

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  Future<ClaimModel> cancelClaim(
      String claimId,
      ) async {
    final response = await _api.post(
      '/claims/$claimId/cancel',
    );

    final raw = _unwrapMap(response);
    await _cacheClaim(raw);

    return ClaimModel.fromJson(raw);
  }

  Future<ClaimModel> completeClaim(
      String claimId,
      ) async {
    final response = await _api.put(
      '/claims/$claimId/complete',
    );

    final raw = _unwrapMap(response);
    await _cacheClaim(raw);

    return ClaimModel.fromJson(raw);
  }

  Future<void> submitRating({
    required String claimId,
    required int score,
    String? comment,
  }) async {
    await _api.post(
      '/ratings',
      body: {
        'claimId': claimId,
        'score': score,
        if (comment != null &&
            comment.trim().isNotEmpty)
          'comment': comment.trim(),
      },
    );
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

  Future<void> _cacheClaim(
      Map<String, dynamic> raw,
      ) async {
    final cache = await resolveCache(_cache);
    await cache?.upsertClaim(raw);
  }

  Future<ClaimModel> approveClaim({
    required String claimId,
    String? donorResponse,
  }) async {
    final response = await _api.put(
      '/claims/$claimId/approve',
      body: {
        if (donorResponse != null &&
            donorResponse.trim().isNotEmpty)
          'donorResponse': donorResponse.trim(),
      },
    );

    final raw = _unwrapMap(response);
    await _cacheClaim(raw);

    return ClaimModel.fromJson(raw);
  }

  Future<ClaimModel> rejectClaim({
    required String claimId,
    String? donorResponse,
  }) async {
    final response = await _api.put(
      '/claims/$claimId/reject',
      body: {
        if (donorResponse != null &&
            donorResponse.trim().isNotEmpty)
          'donorResponse': donorResponse.trim(),
      },
    );

    final raw = _unwrapMap(response);
    await _cacheClaim(raw);

    return ClaimModel.fromJson(raw);
  }
}
