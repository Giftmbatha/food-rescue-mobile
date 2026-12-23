import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cache/local_cache.dart';
import '../models/outbox_model.dart';
import '../services/outbox_events.dart';
import '../services/outbox_service.dart';
import '../services/sync_coordinator.dart';
import 'cache_provider.dart';
import 'connectivity_provider.dart';
import 'outbox_provider.dart';
import 'sync_repository_provider.dart';

/// UI state for the durable offline write queue.
class SyncQueueState {
  final List<OutboxItem> items;
  final bool isOffline;
  final bool isSyncing;
  final DateTime? lastAttemptAt;

  const SyncQueueState({
    this.items = const [],
    this.isOffline = false,
    this.isSyncing = false,
    this.lastAttemptAt,
  });

  /// Actions still waiting for a successful sync (including backoff waits).
  int get pendingCount =>
      items.where((item) => item.isPending || item.isSyncing).length;

  /// Permanently failed actions that need the user's attention.
  int get failedCount => items.where((item) => item.isFailed).length;

  int get conflictCount => items.where((item) => item.isConflict).length;

  int get totalCount => items.length;

  bool get hasItems => items.isNotEmpty;

  DateTime? get latestAttemptAt {
    DateTime? latest = lastAttemptAt;
    for (final item in items) {
      final at = item.attemptedAt;
      if (at != null && (latest == null || at.isAfter(latest))) {
        latest = at;
      }
    }
    return latest;
  }

  SyncQueueState copyWith({
    List<OutboxItem>? items,
    bool? isOffline,
    bool? isSyncing,
    DateTime? lastAttemptAt,
  }) {
    return SyncQueueState(
      items: items ?? this.items,
      isOffline: isOffline ?? this.isOffline,
      isSyncing: isSyncing ?? this.isSyncing,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
    );
  }
}

/// Relative label for the "last attempt" footer, e.g. `JUST NOW`.
String formatSyncAttempt(DateTime? at) {
  if (at == null) return 'NEVER';

  final diff = DateTime.now().toUtc().difference(at.toUtc());

  if (diff.isNegative || diff.inSeconds < 45) return 'JUST NOW';
  if (diff.inMinutes < 1) return '${diff.inSeconds} SEC AGO';
  if (diff.inMinutes < 60) return '${diff.inMinutes} MIN AGO';
  if (diff.inHours < 24) return '${diff.inHours} HR AGO';

  return '${diff.inDays} DAYS AGO';
}

/// Reads the encrypted outbox and drives the [SyncCoordinator].
class SyncQueueNotifier extends Notifier<SyncQueueState> {
  StreamSubscription<void>? _outboxSubscription;
  StreamSubscription<bool>? _connectivitySubscription;
  bool _syncInFlight = false;
  DateTime? _lastAttemptAt;
  int _refreshGeneration = 0;

  OutboxService get _outbox => ref.read(outboxServiceProvider);

  SyncCoordinator get _coordinator => ref.read(syncCoordinatorProvider);

  @override
  SyncQueueState build() {
    // Watch so the notifier rebuilds if the cache/connectivity services are
    // swapped (for example in tests).
    ref.watch(outboxServiceProvider);
    ref.watch(syncCoordinatorProvider);
    final connectivity = ref.watch(connectivityServiceProvider);

    unawaited(_outboxSubscription?.cancel());
    _outboxSubscription =
        OutboxEvents.changes.listen((_) => unawaited(refresh()));

    unawaited(_connectivitySubscription?.cancel());
    _connectivitySubscription = null;
    try {
      _connectivitySubscription =
          connectivity.onConnectivityChanged.listen((online) {
        if (!ref.mounted) return;
        state = state.copyWith(isOffline: !online);
        unawaited(refresh());
      });
    } catch (_) {
      // Connectivity events unavailable; manual refresh still works.
    }

    ref.onDispose(() {
      unawaited(_outboxSubscription?.cancel());
      unawaited(_connectivitySubscription?.cancel());
    });

    unawaited(refresh());
    return const SyncQueueState();
  }

  /// Reload the queue and connectivity state.
  Future<void> refresh() async {
    // Outbox events and connectivity changes can overlap several refreshes;
    // only the newest read may publish state, otherwise an older read could
    // overwrite the settled queue with a stale "syncing" snapshot.
    final generation = ++_refreshGeneration;

    try {
      final cache = await resolveCache(ref.read(cacheLookupProvider));
      final items = cache == null
          ? const <OutboxItem>[]
          : await cache.getOutboxItems();
      final offline = await _outbox.isOfflineNow();
      final lastSynced = cache == null ? null : await cache.getLastSyncedAt();

      if (!ref.mounted || generation != _refreshGeneration) return;

      DateTime? lastAttempt = _lastAttemptAt ?? lastSynced;
      for (final item in items) {
        final at = item.attemptedAt;
        if (at != null &&
            (lastAttempt == null || at.isAfter(lastAttempt))) {
          lastAttempt = at;
        }
      }
      if (lastAttempt != null) {
        _lastAttemptAt = lastAttempt;
      }

      state = SyncQueueState(
        items: items,
        isOffline: offline,
        isSyncing:
            _syncInFlight || items.any((item) => item.isSyncing),
        lastAttemptAt: _lastAttemptAt,
      );
    } catch (_) {
      // Keep the last known state when the cache cannot be read.
    }
  }

  /// Retry a failed item (or force a pending item to try now).
  Future<void> retryItem(String id) async {
    final cache = await resolveCache(ref.read(cacheLookupProvider));
    if (cache == null) return;

    await cache.retryOutboxItem(id);
    OutboxEvents.notifyChanged();
    await runSync();
  }

  /// Discard a queued action. Keeps the server version for conflicts.
  Future<void> discardItem(String id) async {
    final cache = await resolveCache(ref.read(cacheLookupProvider));
    if (cache == null) return;

    final item = await cache.getOutboxItem(id);
    if (item == null) return;

    await cache.removeOutboxItem(id);
    await _outbox.cleanupFiles(item.localImages);

    // Remove optimistic rows for an offline-created entity that never made it
    // to the server.
    if (item.operation == OutboxOperation.listingCreate &&
        item.tempId != null) {
      await cache.removeListing(item.tempId!);
    } else if (item.operation == OutboxOperation.claimCreate &&
        item.tempId != null) {
      await cache.removeClaim(item.tempId!);
    }

    OutboxEvents.notifyChanged();
    unawaited(ref.read(syncRepositoryProvider).refreshCache());
    await refresh();
  }

  /// Discard every queued action (used by the queue menu).
  Future<void> clear() async {
    final cache = await resolveCache(ref.read(cacheLookupProvider));
    if (cache == null) return;

    final items = await cache.getOutboxItems();
    for (final item in items) {
      await _outbox.cleanupFiles(item.localImages);
    }
    await cache.clearOutbox();

    OutboxEvents.notifyChanged();
    unawaited(ref.read(syncRepositoryProvider).refreshCache());
    await refresh();
  }

  /// Re-check connectivity after the user taps "Retry Connection".
  Future<bool> recheckConnection() async {
    await refresh();
    if (!state.isOffline) {
      unawaited(syncAll());
      return true;
    }
    return false;
  }

  /// Drain every pending action now.
  Future<SyncRunResult> runSync() async {
    if (_syncInFlight) {
      return _coordinator.sync(force: true);
    }
    _syncInFlight = true;
    _lastAttemptAt = DateTime.now().toUtc();
    state = state.copyWith(
      isSyncing: true,
      lastAttemptAt: _lastAttemptAt,
    );

    try {
      return await _coordinator.sync(force: true);
    } finally {
      _syncInFlight = false;
      await refresh();
    }
  }

  Future<bool> syncAll() async {
    final result = await runSync();
    return result.synced > 0 && result.pending == 0 && result.failed == 0;
  }
}

final syncQueueProvider =
    NotifierProvider<SyncQueueNotifier, SyncQueueState>(
  () => SyncQueueNotifier(),
);

/// Donor-facing view of the same durable queue.
final donorSyncQueueProvider =
    NotifierProvider<SyncQueueNotifier, SyncQueueState>(
  () => SyncQueueNotifier(),
);
