import 'package:flutter_riverpod/flutter_riverpod.dart';

enum SyncActionType {
  claim,
  listing,
  profile,
}

class SyncAction {
  final String id;
  final SyncActionType type;
  final String title;
  final String subtitle;

  const SyncAction({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
  });
}

class SyncQueueState {
  final List<SyncAction> items;
  final bool isOffline;
  final bool isSyncing;
  final String lastAttempt;

  const SyncQueueState({
    this.items = const [],
    this.isOffline = true,
    this.isSyncing = false,
    this.lastAttempt = 'JUST NOW',
  });

  int get pendingCount => items.length;

  SyncQueueState copyWith({
    List<SyncAction>? items,
    bool? isOffline,
    bool? isSyncing,
    String? lastAttempt,
  }) {
    return SyncQueueState(
      items: items ?? this.items,
      isOffline: isOffline ?? this.isOffline,
      isSyncing: isSyncing ?? this.isSyncing,
      lastAttempt: lastAttempt ?? this.lastAttempt,
    );
  }
}

const _ngoSeedActions = [
  SyncAction(
    id: 'claim-artisan-bread',
    type: SyncActionType.claim,
    title: 'Claim: Fresh Artisan Bread',
    subtitle: '10 min ago · Local Bakery',
  ),
  SyncAction(
    id: 'listing-apples',
    type: SyncActionType.listing,
    title: 'List: 10kg Apples',
    subtitle: '22 min ago · Warehouse A',
  ),
  SyncAction(
    id: 'profile-update',
    type: SyncActionType.profile,
    title: 'Profile Update',
    subtitle: '1 hour ago · User Settings',
  ),
];

const _donorSeedActions = [
  SyncAction(
    id: 'donor-list-apples',
    type: SyncActionType.listing,
    title: 'List: 10kg Apples',
    subtitle: '22 min ago · Warehouse A',
  ),
  SyncAction(
    id: 'donor-edit-bread',
    type: SyncActionType.listing,
    title: 'Update: Fresh Artisan Bread',
    subtitle: '45 min ago · Listing details',
  ),
  SyncAction(
    id: 'donor-profile-update',
    type: SyncActionType.profile,
    title: 'Profile Update',
    subtitle: '1 hour ago · Contact details',
  ),
];

/// Prototype queue for the offline sync screen.
///
/// The rows below mirror the design so the screen can be reviewed before
/// offline persistence and the backend sync endpoint exist. Once those land,
/// failed actions should be written to this notifier instead of the seeded
/// list.
class SyncQueueNotifier extends Notifier<SyncQueueState> {
  SyncQueueNotifier({
    List<SyncAction> seed = _ngoSeedActions,
  }) : _seed = seed;

  final List<SyncAction> _seed;

  @override
  SyncQueueState build() {
    return SyncQueueState(items: _seed);
  }

  void clear() {
    state = state.copyWith(items: const []);
  }

  void remove(String id) {
    state = state.copyWith(
      items: state.items
          .where((item) => item.id != id)
          .toList(),
    );
  }

  /// Local-only reconnect used by the prototype screen.
  Future<void> retryConnection() async {
    if (state.isSyncing) return;

    state = state.copyWith(isSyncing: true);

    await Future<void>.delayed(
      const Duration(milliseconds: 600),
    );

    state = state.copyWith(
      isSyncing: false,
      isOffline: false,
      lastAttempt: 'JUST NOW',
    );
  }

  /// Local-only sync so the success state can be reviewed. This will call the
  /// backend queue endpoint once offline support is implemented.
  Future<bool> syncAll() async {
    if (state.isOffline ||
        state.isSyncing ||
        state.items.isEmpty) {
      return false;
    }

    state = state.copyWith(isSyncing: true);

    await Future<void>.delayed(
      const Duration(milliseconds: 800),
    );

    state = state.copyWith(
      items: const [],
      isSyncing: false,
      lastAttempt: 'JUST NOW',
    );

    return true;
  }
}

final syncQueueProvider =
    NotifierProvider<SyncQueueNotifier, SyncQueueState>(
  () => SyncQueueNotifier(),
);

/// Donor queue with donation-focused prototype actions.
final donorSyncQueueProvider =
    NotifierProvider<SyncQueueNotifier, SyncQueueState>(
  () => SyncQueueNotifier(seed: _donorSeedActions),
);
