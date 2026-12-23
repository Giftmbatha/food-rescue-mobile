import 'dart:async';

import '../core/errors/app_exception.dart';
import '../core/utils/id_generator.dart';
import '../data/cache/local_cache.dart';
import '../models/outbox_model.dart';
import 'api_service.dart';
import 'connectivity_service.dart';
import 'outbox_events.dart';
import 'outbox_service.dart';

/// Summary of one outbox drain pass.
class SyncRunResult {
  final int synced;
  final int failed;
  final int pending;

  const SyncRunResult({
    this.synced = 0,
    this.failed = 0,
    this.pending = 0,
  });

  bool get madeProgress => synced > 0;

  bool get isComplete => pending == 0 && failed == 0;
}

/// Drains the durable outbox in FIFO order with single-flight execution.
///
/// Concurrency rules:
/// * listing updates/deletes carry `expectedUpdatedAt`; a 428 fills it from the
///   cached/server listing and retries once, a 409 STALE_WRITE keeps the
///   server entity and marks the item failed for review.
/// * other 4xx responses are permanent failures.
/// * 5xx/network/timeout leave the item pending with backoff and stop the run.
/// * 401 is left to [ApiService]'s refresh/session flow: the item stays pending
///   and the run stops.
class SyncCoordinator {
  SyncCoordinator({
    required ApiService api,
    required CacheLookup cacheLookup,
    required OutboxService outbox,
    ConnectivityService? connectivity,
    Future<void> Function()? onSynced,
    DateTime Function()? clock,
    Duration Function(int attempts)? backoff,
  })  : _api = api,
        _cacheLookup = cacheLookup,
        _outbox = outbox,
        _connectivity = connectivity,
        _onSynced = onSynced,
        _clock = clock ?? DateTime.now,
        _backoff = backoff;

  final ApiService _api;
  final CacheLookup _cacheLookup;
  final OutboxService _outbox;
  final ConnectivityService? _connectivity;
  final Future<void> Function()? _onSynced;
  final DateTime Function() _clock;
  final Duration Function(int attempts)? _backoff;

  Future<SyncRunResult>? _inFlight;
  StreamSubscription<bool>? _connectivitySubscription;
  bool _started = false;

  /// Subscribe to connectivity changes so reconnecting drains the queue.
  void start() {
    if (_started) return;
    _started = true;

    final connectivity = _connectivity;
    if (connectivity == null) return;

    try {
      _connectivitySubscription = connectivity.onConnectivityChanged.listen(
        (online) {
          if (online) {
            unawaited(sync(force: true));
          }
        },
        onError: (_) {},
      );
    } catch (_) {
      // Connectivity notifications unavailable; triggers still work.
    }
  }

  void dispose() {
    unawaited(_connectivitySubscription?.cancel());
    _connectivitySubscription = null;
    _started = false;
  }

  /// Run the queue. Concurrent calls share the in-flight run.
  ///
  /// [force] ignores pending backoff windows (used by manual retry and
  /// reconnect/sign-in triggers).
  Future<SyncRunResult> sync({bool force = false}) {
    final current = _inFlight;
    if (current != null) {
      return current;
    }

    final future = _run(force: force);
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
  }

  Future<SyncRunResult> _run({required bool force}) async {
    final cache = await resolveCache(_cacheLookup);
    if (cache == null) {
      return const SyncRunResult();
    }

    if (!force && _connectivity != null) {
      try {
        if (!await _connectivity.hasConnection()) {
          return _summary(await cache.getOutboxItems());
        }
      } catch (_) {
        // Assume online and let the request decide.
      }
    }

    try {
      await cache.resetSyncingOutboxToPending();
    } catch (_) {
      return const SyncRunResult();
    }

    OutboxEvents.notifyChanged();

    var synced = 0;
    var failed = 0;

    try {
      final items = await cache.getOutboxItems();

      for (final queued in items) {
        // Reload each row: an earlier success in this pass may have remapped
        // temp ids or injected the latest expectedUpdatedAt into it.
        final original = await cache.getOutboxItem(queued.id);
        if (original == null || !original.isPending) {
          continue;
        }

        final nextAttempt = original.nextAttemptAt;
        if (!force &&
            nextAttempt != null &&
            nextAttempt.isAfter(_clock().toUtc())) {
          break;
        }

        final dependencyFailure = await _checkDependency(cache, original);
        if (dependencyFailure != null) {
          await cache.markOutboxFailed(
            original.id,
            error: dependencyFailure,
            errorCode: OutboxErrorCode.dependency,
            at: _clock(),
          );
          failed++;
          OutboxEvents.notifyChanged();
          continue;
        }

        final item =
            await cache.markOutboxSyncing(original.id, at: _clock()) ??
                original;
        OutboxEvents.notifyChanged();

        final outcome = await _executeWithPreconditionRetry(cache, item);

        switch (outcome.kind) {
          case _OutcomeKind.success:
            try {
              await _applySuccess(cache, outcome.item, outcome.response);
              await cache.removeOutboxItem(outcome.item.id);
              await _outbox.cleanupFiles(outcome.item.localImages);
              synced++;
            } catch (error) {
              await cache.markOutboxFailed(
                outcome.item.id,
                error: _messageFor(error),
                errorCode: OutboxErrorCode.unknown,
                at: _clock(),
              );
              failed++;
            }
            OutboxEvents.notifyChanged();

          case _OutcomeKind.staleConflict:
            await _handleStaleConflict(cache, outcome.item, outcome.error!);
            failed++;
            OutboxEvents.notifyChanged();

          case _OutcomeKind.permanentFailure:
            await cache.markOutboxFailed(
              outcome.item.id,
              error: _messageFor(outcome.error!),
              errorCode: outcome.errorCode ?? OutboxErrorCode.unknown,
              at: _clock(),
            );
            failed++;
            OutboxEvents.notifyChanged();

          case _OutcomeKind.transientFailure:
            await cache.markOutboxPending(
              outcome.item.id,
              error: _messageFor(outcome.error!),
              errorCode: _transientCode(outcome.error!),
              nextAttemptAt:
                  _clock().toUtc().add(_backoffFor(outcome.item.attempts)),
              at: _clock(),
            );
            OutboxEvents.notifyChanged();
            final remaining = await cache.getOutboxItems();
            final summary = _summary(remaining);
            return SyncRunResult(
              synced: synced,
              failed: summary.failed,
              pending: summary.pending,
            );

          case _OutcomeKind.unauthorized:
            await cache.markOutboxPending(
              outcome.item.id,
              error: _messageFor(outcome.error!),
              nextAttemptAt:
                  _clock().toUtc().add(_backoffFor(outcome.item.attempts)),
              at: _clock(),
            );
            OutboxEvents.notifyChanged();
            final remaining = await cache.getOutboxItems();
            final summary = _summary(remaining);
            return SyncRunResult(
              synced: synced,
              failed: summary.failed,
              pending: summary.pending,
            );
        }
      }

      final remaining = await cache.getOutboxItems();
      final summary = _summary(remaining);

      // Only refresh the snapshot once nothing queued remains: replacing the
      // read cache while optimistic rows are still pending would hide them.
      if (synced > 0 && remaining.isEmpty) {
        try {
          await _onSynced?.call();
        } catch (_) {
          // Snapshot refresh is best effort.
        }
      }

      return SyncRunResult(
        synced: synced,
        failed: summary.failed,
        pending: summary.pending,
      );
    } catch (_) {
      final remaining = await cache.getOutboxItems().catchError(
            (_) => const <OutboxItem>[],
          );
      return SyncRunResult(
        synced: synced,
        failed: failed,
        pending: _summary(remaining).pending,
      );
    }
  }

  SyncRunResult _summary(List<OutboxItem> items) {
    return SyncRunResult(
      failed: items.where((item) => item.isFailed).length,
      pending: items
          .where((item) => item.isPending || item.isSyncing)
          .length,
    );
  }

  Duration _backoffFor(int attempts) {
    final index = (attempts - 1).clamp(0, 5);
    final defaultBackoff = Duration(seconds: 5 * (1 << index));
    final configured = _backoff?.call(attempts) ?? defaultBackoff;

    // Never hammer the server or wait longer than ten minutes.
    if (configured < const Duration(seconds: 1)) {
      return const Duration(seconds: 1);
    }
    if (configured > const Duration(minutes: 10)) {
      return const Duration(minutes: 10);
    }
    return configured;
  }

  String _transientCode(Object error) {
    if (error is ApiException) {
      final code = error.statusCode;
      if (code != null && code >= 500) {
        return OutboxErrorCode.server;
      }
    }
    return OutboxErrorCode.network;
  }

  _Outcome _classifyError(OutboxItem item, Object error) {
    if (error is ApiException) {
      final code = error.statusCode;

      // 401 is handled by ApiService's refresh flow; keep the item queued so a
      // later sign-in/resume can retry it.
      if (code == 401) {
        return _Outcome(_OutcomeKind.unauthorized, item, error);
      }

      if (code == 403) {
        return _Outcome(
          _OutcomeKind.permanentFailure,
          item,
          error,
          errorCode: _serverErrorCode(error) ?? OutboxErrorCode.unknown,
        );
      }

      if (code != null && code >= 500) {
        return _Outcome(_OutcomeKind.transientFailure, item, error);
      }

      if (code == 408 || code == 429 || code == null) {
        return _Outcome(_OutcomeKind.transientFailure, item, error);
      }

      return _Outcome(
        _OutcomeKind.permanentFailure,
        item,
        error,
        errorCode: _serverErrorCode(error) ?? OutboxErrorCode.unknown,
      );
    }

    if (isOfflineFailure(error)) {
      return _Outcome(_OutcomeKind.transientFailure, item, error);
    }

    return _Outcome(
      _OutcomeKind.permanentFailure,
      item,
      error,
      errorCode: OutboxErrorCode.unknown,
    );
  }

  Future<String?> _checkDependency(
    LocalCache cache,
    OutboxItem item,
  ) async {
    final ownTempId = item.tempId;
    final isCreate = item.operation == OutboxOperation.listingCreate ||
        item.operation == OutboxOperation.claimCreate;

    final localIds = <String>{};
    if (item.entityId != null && isLocalId(item.entityId)) {
      localIds.add(item.entityId!);
    }
    for (final value in _collectLocalIds(item.payload)) {
      localIds.add(value);
    }
    if (isCreate && ownTempId != null) {
      localIds.remove(ownTempId);
    }

    if (localIds.isEmpty) return null;

    final rows = await cache.getOutboxItems();
    for (final localId in localIds) {
      final matching = rows
          .where((row) => row.id != item.id)
          .where(
            (row) => row.entityId == localId || row.tempId == localId,
          )
          .toList();

      if (matching.isEmpty) {
        // The create that owned this temp id is gone (discarded), so this
        // action can never succeed.
        return 'The item this action depends on is no longer queued.';
      }

      if (matching.any((row) => row.isFailed)) {
        return 'The item this action depends on failed to sync.';
      }

      if (matching.any((row) => row.isPending || row.isSyncing)) {
        return 'The item this action depends on has not synced yet.';
      }
    }

    return null;
  }

  Iterable<String> _collectLocalIds(dynamic value) sync* {
    if (value is String) {
      if (isLocalId(value)) {
        yield value;
      }
      return;
    }
    if (value is Map) {
      for (final entry in value.values) {
        yield* _collectLocalIds(entry);
      }
      return;
    }
    if (value is List) {
      for (final entry in value) {
        yield* _collectLocalIds(entry);
      }
    }
  }

  Future<_Outcome> _executeWithPreconditionRetry(
    LocalCache cache,
    OutboxItem item,
  ) async {
    var current = item;

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _execute(cache, current);
        return _Outcome(
          _OutcomeKind.success,
          current,
          null,
          response: response,
        );
      } catch (error) {
        if (error is ApiException && error.statusCode == 428) {
          if (!_supportsPrecondition(current.operation) ||
              current.preconditionRetried) {
            return _Outcome(
              _OutcomeKind.permanentFailure,
              current,
              error,
              errorCode: OutboxErrorCode.preconditionRequired,
            );
          }

          final expectedUpdatedAt =
              await _resolveExpectedUpdatedAt(cache, current);
          if (expectedUpdatedAt == null || expectedUpdatedAt.isEmpty) {
            return _Outcome(
              _OutcomeKind.permanentFailure,
              current,
              error,
              errorCode: OutboxErrorCode.preconditionRequired,
            );
          }

          // Uploads performed during the failed attempt were persisted to the
          // outbox payload, so build the retry from the latest stored row.
          current = await cache.getOutboxItem(current.id) ?? current;

          final payload = _withExpectedUpdatedAt(
            current,
            expectedUpdatedAt,
          );
          await cache.updateOutboxPayload(
            current.id,
            payload,
            updatedAt: _clock(),
          );
          current = current.copyWith(payload: payload);
          OutboxEvents.notifyChanged();
          continue;
        }

        if (error is ApiException && error.statusCode == 409) {
          final code = _serverErrorCode(error);
          final currentEntity = _extractEntityData(error);
          if (code == OutboxErrorCode.staleWrite ||
              (currentEntity != null && currentEntity.isNotEmpty)) {
            return _Outcome(
              _OutcomeKind.staleConflict,
              current,
              error,
              errorCode: OutboxErrorCode.staleWrite,
              conflictPayload: currentEntity,
            );
          }
        }

        return _classifyError(current, error);
      }
    }

    return _Outcome(
      _OutcomeKind.permanentFailure,
      current,
      const ApiException('Could not satisfy server preconditions.'),
      errorCode: OutboxErrorCode.preconditionRequired,
    );
  }

  bool _supportsPrecondition(String operation) {
    return operation == OutboxOperation.listingUpdate ||
        operation == OutboxOperation.listingDelete;
  }

  Future<String?> _resolveExpectedUpdatedAt(
    LocalCache cache,
    OutboxItem item,
  ) async {
    final id = item.entityId;
    if (id == null || id.isEmpty) return null;

    final cached = await cache.getListing(id);
    if (cached?.updatedAt != null) {
      return cached!.updatedAt!.toIso8601String();
    }

    try {
      final response = await _api.get('/listings/$id');
      final raw = _unwrapMap(response);
      final updatedAt = raw['updatedAt']?.toString();
      if (raw.isNotEmpty) {
        await cache.updateListing(raw);
      }
      if (updatedAt != null && updatedAt.isNotEmpty) {
        return updatedAt;
      }
    } catch (_) {
      // Fall through to the permanent failure path.
    }

    return null;
  }

  Map<String, dynamic> _withExpectedUpdatedAt(
    OutboxItem item,
    String expectedUpdatedAt,
  ) {
    final payload = _deepCopyMap(item.payload);
    payload['preconditionRetried'] = true;

    if (item.operation == OutboxOperation.listingUpdate) {
      final body = _deepCopyMap(_asMap(payload['body']));
      body['expectedUpdatedAt'] = expectedUpdatedAt;
      payload['body'] = body;
    } else if (item.operation == OutboxOperation.listingDelete) {
      final query = _deepCopyMap(_asMap(payload['query']));
      query['expectedUpdatedAt'] = expectedUpdatedAt;
      payload['query'] = query;
    }

    return payload;
  }

  Future<dynamic> _execute(LocalCache cache, OutboxItem item) async {
    switch (item.operation) {
      case OutboxOperation.listingCreate:
        final body = await _bodyWithUploadedImages(
          cache,
          item,
          isCreate: true,
        );
        return _api.post(
          '/listings',
          body: body,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.listingUpdate:
        final id = item.entityId;
        if (id == null || id.isEmpty) {
          throw const ApiException('Missing listing id.');
        }
        final body = await _bodyWithUploadedImages(
          cache,
          item,
          isCreate: false,
        );
        return _api.put(
          '/listings/$id',
          body: body,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.listingDelete:
        final id = item.entityId;
        if (id == null || id.isEmpty) {
          throw const ApiException('Missing listing id.');
        }
        final query = item.query;
        return _api.delete(
          '/listings/$id',
          queryParameters: query.isEmpty ? null : query,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.claimCreate:
        return _api.post(
          '/claims',
          body: item.body,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.claimCancel:
        return _api.post(
          '/claims/${_requireEntityId(item)}/cancel',
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.claimApprove:
        return _api.put(
          '/claims/${_requireEntityId(item)}/approve',
          body: item.body,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.claimReject:
        return _api.put(
          '/claims/${_requireEntityId(item)}/reject',
          body: item.body,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.claimComplete:
        return _api.put(
          '/claims/${_requireEntityId(item)}/complete',
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.ratingCreate:
        return _api.post(
          '/ratings',
          body: item.body,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.donorProfileUpdate:
        return _api.put(
          '/donors/${_requireEntityId(item)}',
          body: item.body,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.ngoProfileUpdate:
        return _api.put(
          '/ngos/${_requireEntityId(item)}',
          body: item.body,
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.notificationRead:
        return _api.put(
          '/notifications/${_requireEntityId(item)}/read',
          idempotencyKey: item.idempotencyKey,
        );

      case OutboxOperation.notificationReadAll:
        return _api.put(
          '/notifications/read-all',
          idempotencyKey: item.idempotencyKey,
        );

      default:
        throw ApiException('Unsupported outbox operation: ${item.operation}');
    }
  }

  String _requireEntityId(OutboxItem item) {
    final id = item.entityId;
    if (id == null || id.isEmpty) {
      throw const ApiException('Queued action is missing its target id.');
    }
    return id;
  }

  Future<Map<String, dynamic>> _bodyWithUploadedImages(
    LocalCache cache,
    OutboxItem item, {
    required bool isCreate,
  }) async {
    final body = _deepCopyMap(item.body);
    final localImages = item.localImages;
    if (localImages.isEmpty) {
      return body;
    }

    final existingKeys = <String>[];
    final currentKeys = body['imageObjectKeys'];
    if (currentKeys is List) {
      existingKeys.addAll(
        currentKeys.map((key) => key.toString()).where((key) => key.isNotEmpty),
      );
    }

    Map<String, dynamic> mergedBody(List<String> uploadedKeys) {
      final next = _deepCopyMap(body);
      final mergedKeys = <String>[...existingKeys, ...uploadedKeys];
      if (mergedKeys.isNotEmpty || isCreate) {
        next['imageObjectKeys'] = mergedKeys;
      }

      final captions = item.imageCaptions;
      if (captions.isNotEmpty) {
        next['imageCaptions'] = captions;
      }
      return next;
    }

    // Persist every uploaded key into the outbox row before sending the
    // listing request. A retry then replays an identical payload under the
    // same Idempotency-Key (required for the server's replay fingerprint).
    Future<void> persist(
      List<String> uploadedKeys,
      List<String> remaining,
    ) async {
      final payload = _deepCopyMap(item.payload);
      payload['body'] = mergedBody(uploadedKeys);
      payload['localImages'] = remaining;
      await cache.updateOutboxPayload(
        item.id,
        payload,
        updatedAt: _clock(),
      );
    }

    final uploadedKeys = <String>[];
    for (var i = 0; i < localImages.length; i++) {
      final path = localImages[i];
      try {
        final response = await _api.uploadFile(
          '/images/upload',
          path,
          extraFields: const {'folder': 'listings'},
          idempotencyKey: item.idempotencyKey,
        );
        final map = _unwrapMap(response);
        final key = map['objectKey']?.toString() ?? map['url']?.toString();
        if (key != null && key.trim().isNotEmpty) {
          uploadedKeys.add(key);
        }
      } catch (_) {
        await persist(uploadedKeys, localImages.sublist(i));
        rethrow;
      }

      await persist(uploadedKeys, localImages.sublist(i + 1));
      await _outbox.cleanupFiles([path]);
    }

    return mergedBody(uploadedKeys);
  }

  Future<void> _applySuccess(
    LocalCache cache,
    OutboxItem item,
    dynamic response,
  ) async {
    final raw = _unwrapMap(response);

    switch (item.operation) {
      case OutboxOperation.listingCreate:
        final serverId = raw['id']?.toString();
        if (serverId == null || serverId.isEmpty) {
          throw const ApiException('Server did not return the new listing id.');
        }
        final tempId = item.tempId ?? item.entityId;
        if (tempId != null && tempId != serverId) {
          await cache.remapOutboxReferences(tempId, serverId);
          await cache.remapCachedListingReferences(tempId, serverId);
          await cache.removeListing(tempId);
        }
        await cache.upsertMineListing(raw);
        final updatedAt = raw['updatedAt']?.toString();
        if (updatedAt != null && updatedAt.isNotEmpty) {
          await cache.setListingExpectedUpdatedAtForPending(
            serverId,
            updatedAt,
          );
        }

      case OutboxOperation.listingUpdate:
        if (raw.isNotEmpty) {
          await cache.updateListing(raw);
          final updatedAt = raw['updatedAt']?.toString();
          final listingId = item.entityId ?? raw['id']?.toString();
          if (listingId != null &&
              listingId.isNotEmpty &&
              updatedAt != null &&
              updatedAt.isNotEmpty) {
            await cache.setListingExpectedUpdatedAtForPending(
              listingId,
              updatedAt,
            );
          }
        }

      case OutboxOperation.listingDelete:
        final id = item.entityId;
        if (id != null && id.isNotEmpty) {
          await cache.removeListing(id);
        }

      case OutboxOperation.claimCreate:
        final serverId = raw['id']?.toString();
        if (serverId == null || serverId.isEmpty) {
          throw const ApiException('Server did not return the new claim id.');
        }
        final tempId = item.tempId ?? item.entityId;
        if (tempId != null && tempId != serverId) {
          await cache.remapOutboxReferences(tempId, serverId);
          await cache.removeClaim(tempId);
        }
        await cache.upsertClaim(raw);

      case OutboxOperation.claimCancel:
      case OutboxOperation.claimApprove:
      case OutboxOperation.claimReject:
      case OutboxOperation.claimComplete:
        if (raw.isNotEmpty) {
          await cache.upsertClaim(raw);
        }

      case OutboxOperation.ratingCreate:
        break;

      case OutboxOperation.donorProfileUpdate:
        if (raw.isNotEmpty) {
          await cache.cacheDonorProfile(raw);
        }

      case OutboxOperation.ngoProfileUpdate:
        if (raw.isNotEmpty) {
          await cache.cacheNgoProfile(raw);
        }

      case OutboxOperation.notificationRead:
        if (raw.isNotEmpty && raw['id'] != null) {
          await cache.upsertNotification(raw);
        } else {
          final id = item.entityId;
          if (id != null) {
            await cache.markNotificationRead(id);
          }
        }

      case OutboxOperation.notificationReadAll:
        await cache.markAllNotificationsRead();
    }
  }

  Future<void> _handleStaleConflict(
    LocalCache cache,
    OutboxItem item,
    Object error,
  ) async {
    final conflictPayload =
        error is ApiException ? _extractEntityData(error) : null;
    if (conflictPayload != null && conflictPayload.isNotEmpty) {
      // The donor owns the listing being edited/deleted. Put the server copy
      // back everywhere, including the "My donations" bucket if the failed
      // action was a delete that had optimistically removed it.
      await cache.upsertMineListing(conflictPayload);
    }

    await cache.markOutboxFailed(
      item.id,
      error: _messageFor(error),
      errorCode: OutboxErrorCode.staleWrite,
      conflictPayload: conflictPayload,
      at: _clock(),
    );
  }

  String? _serverErrorCode(ApiException error) {
    final details = error.details;
    if (details is Map) {
      final errorNode = details['error'];
      if (errorNode is Map) {
        final code = errorNode['code'];
        if (code != null) return code.toString();
      }
      final code = details['code'];
      if (code != null) return code.toString();
    }
    return null;
  }

  Map<String, dynamic>? _extractEntityData(ApiException error) {
    final details = error.details;
    if (details is Map) {
      final data = details['data'];
      if (data is Map) {
        return _deepCopyMap(data);
      }
    }
    return null;
  }

  Map<String, dynamic> _unwrapMap(dynamic response) {
    if (response is Map) {
      final data = response['data'];
      if (data is Map) {
        return _deepCopyMap(data);
      }
      return _deepCopyMap(response);
    }
    return <String, dynamic>{};
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) {
      return _deepCopyMap(value);
    }
    return <String, dynamic>{};
  }

  Map<String, dynamic> _deepCopyMap(Map value) {
    return value.map(
      (key, item) => MapEntry(key.toString(), _deepCopyValue(item)),
    );
  }

  dynamic _deepCopyValue(dynamic value) {
    if (value is Map) return _deepCopyMap(value);
    if (value is List) return value.map(_deepCopyValue).toList();
    return value;
  }

  String _messageFor(Object error) {
    if (error is AppException) {
      return error.message;
    }
    return error.toString().replaceFirst('Exception: ', '');
  }
}

enum _OutcomeKind {
  success,
  staleConflict,
  permanentFailure,
  transientFailure,
  unauthorized,
}

class _Outcome {
  final _OutcomeKind kind;
  final OutboxItem item;
  final Object? error;
  final dynamic response;
  final String? errorCode;
  final Map<String, dynamic>? conflictPayload;

  const _Outcome(
    this.kind,
    this.item,
    this.error, {
    this.response,
    this.errorCode,
    this.conflictPayload,
  });
}
