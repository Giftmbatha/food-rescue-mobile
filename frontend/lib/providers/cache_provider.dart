import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cache/local_cache.dart';
import '../services/local_cache_service.dart';

/// Owns the encrypted per-user offline cache database for the app session.
final localCacheServiceProvider = Provider<LocalCacheService>((ref) {
  final service = LocalCacheService();
  ref.onDispose(() {
    unawaited(service.close());
  });
  return service;
});

/// Resolves the active user's cache for repositories.
///
/// Returns null when signed out or while the database is still opening, so
/// reads always fall back to the network.
final cacheLookupProvider = Provider<CacheLookup>((ref) {
  final service = ref.watch(localCacheServiceProvider);
  return () => service.current;
});
