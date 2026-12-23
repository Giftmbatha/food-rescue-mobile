import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_service.dart';
import '../services/outbox_service.dart';
import '../services/sync_coordinator.dart';
import 'cache_provider.dart';
import 'connectivity_provider.dart';
import 'sync_repository_provider.dart';

/// Queues offline writes using the active user's encrypted cache and app-local
/// media storage.
final outboxServiceProvider = Provider<OutboxService>((ref) {
  return OutboxService(
    cache: ref.watch(cacheLookupProvider),
    connectivity: ref.watch(connectivityServiceProvider),
  );
});

/// Single-flight FIFO outbox drainer wired to the app's sync triggers.
final syncCoordinatorProvider = Provider<SyncCoordinator>((ref) {
  final syncRepository = ref.read(syncRepositoryProvider);
  final coordinator = SyncCoordinator(
    api: ApiService(),
    cacheLookup: ref.watch(cacheLookupProvider),
    outbox: ref.watch(outboxServiceProvider),
    connectivity: ref.watch(connectivityServiceProvider),
    onSynced: () => syncRepository.refreshCache(),
  );

  coordinator.start();

  ref.onDispose(coordinator.dispose);
  return coordinator;
});
