import '../core/errors/app_exception.dart';
import '../core/utils/id_generator.dart';
import '../data/cache/local_cache.dart';
import '../models/claim_model.dart';
import '../models/outbox_model.dart';
import '../services/api_service.dart';
import '../services/outbox_service.dart';

class ClaimRepository {
  final ApiService _api;
  final CacheLookup? _cache;
  final OutboxService? _outbox;

  ClaimRepository(
    this._api, {
    CacheLookup? cache,
    OutboxService? outbox,
  })  : _cache = cache,
        _outbox = outbox;

  Future<ClaimModel> createClaim({
    required String listingId,
    required DateTime proposedPickupTime,
    String? message,
  }) async {
    final idempotencyKey = generateUuidV4();
    final trimmedMessage = message != null && message.trim().isNotEmpty
        ? message.trim()
        : null;

    try {
      final response = await _api.post(
        '/claims',
        body: {
          'listingId': listingId,
          'proposedPickupTime': proposedPickupTime.toIso8601String(),
          if (trimmedMessage != null) 'message': trimmedMessage,
        },
        idempotencyKey: idempotencyKey,
      );

      final raw = _unwrapMap(response);
      await _cacheClaim(raw);

      return ClaimModel.fromJson(raw);
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }

      final cache = await resolveCache(_cache);
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        rethrow;
      }

      return outbox.queueClaimCreate(
        cache: cache,
        idempotencyKey: idempotencyKey,
        listingId: listingId,
        proposedPickupTime: proposedPickupTime,
        message: trimmedMessage,
      );
    }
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
      ) {
    return _queueableStatusUpdate(
      claimId: claimId,
      operation: OutboxOperation.claimCancel,
      status: 'CANCELLED',
      request: (key) => _api.post(
        '/claims/$claimId/cancel',
        idempotencyKey: key,
      ),
    );
  }

  Future<ClaimModel> completeClaim(
      String claimId,
      ) {
    return _queueableStatusUpdate(
      claimId: claimId,
      operation: OutboxOperation.claimComplete,
      status: 'COMPLETED',
      request: (key) => _api.put(
        '/claims/$claimId/complete',
        idempotencyKey: key,
      ),
    );
  }

  Future<ClaimModel> approveClaim({
    required String claimId,
    String? donorResponse,
  }) {
    final trimmed = donorResponse != null && donorResponse.trim().isNotEmpty
        ? donorResponse.trim()
        : null;
    return _queueableStatusUpdate(
      claimId: claimId,
      operation: OutboxOperation.claimApprove,
      status: 'APPROVED',
      donorResponse: trimmed,
      request: (key) => _api.put(
        '/claims/$claimId/approve',
        body: {
          if (trimmed != null) 'donorResponse': trimmed,
        },
        idempotencyKey: key,
      ),
    );
  }

  Future<ClaimModel> rejectClaim({
    required String claimId,
    String? donorResponse,
  }) {
    final trimmed = donorResponse != null && donorResponse.trim().isNotEmpty
        ? donorResponse.trim()
        : null;
    return _queueableStatusUpdate(
      claimId: claimId,
      operation: OutboxOperation.claimReject,
      status: 'REJECTED',
      donorResponse: trimmed,
      request: (key) => _api.put(
        '/claims/$claimId/reject',
        body: {
          if (trimmed != null) 'donorResponse': trimmed,
        },
        idempotencyKey: key,
      ),
    );
  }

  Future<ClaimModel> _queueableStatusUpdate({
    required String claimId,
    required String operation,
    required String status,
    required Future<dynamic> Function(String idempotencyKey) request,
    String? donorResponse,
  }) async {
    final idempotencyKey = generateUuidV4();

    try {
      final response = await request(idempotencyKey);
      final raw = _unwrapMap(response);
      await _cacheClaim(raw);

      return ClaimModel.fromJson(raw);
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }

      final cache = await resolveCache(_cache);
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        rethrow;
      }

      return outbox.queueClaimStatus(
        cache: cache,
        idempotencyKey: idempotencyKey,
        operation: operation,
        claimId: claimId,
        status: status,
        donorResponse: donorResponse,
      );
    }
  }

  Future<void> submitRating({
    required String claimId,
    required int score,
    String? comment,
  }) async {
    final idempotencyKey = generateUuidV4();
    final trimmedComment =
        comment != null && comment.trim().isNotEmpty ? comment.trim() : null;

    try {
      await _api.post(
        '/ratings',
        body: {
          'claimId': claimId,
          'score': score,
          if (trimmedComment != null) 'comment': trimmedComment,
        },
        idempotencyKey: idempotencyKey,
      );
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }

      final cache = await resolveCache(_cache);
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        rethrow;
      }

      await outbox.queueRating(
        cache: cache,
        idempotencyKey: idempotencyKey,
        claimId: claimId,
        score: score,
        comment: trimmedComment,
      );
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

  Future<void> _cacheClaim(
      Map<String, dynamic> raw,
      ) async {
    final cache = await resolveCache(_cache);
    await cache?.upsertClaim(raw);
  }
}
