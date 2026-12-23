import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Lightweight connectivity check used to decide when to show offline
/// fallbacks (cached list, offline map banner) and to trigger outbox sync
/// when the connection returns.
abstract class ConnectivityService {
  Future<bool> hasConnection();

  /// Emits whenever the device gains or loses connectivity. Services that do
  /// not support change notifications may keep the default empty stream.
  Stream<bool> get onConnectivityChanged => const Stream<bool>.empty();
}

class PlatformConnectivityService implements ConnectivityService {
  PlatformConnectivityService({Connectivity? connectivity})
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<bool> hasConnection() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return results.any((result) => result != ConnectivityResult.none);
    } catch (_) {
      // Platform channel unavailable (for example in tests): assume online
      // and let the actual request decide.
      return true;
    }
  }

  @override
  Stream<bool> get onConnectivityChanged {
    try {
      return _connectivity.onConnectivityChanged
          .map(
            (results) =>
                results.any((result) => result != ConnectivityResult.none),
          )
          .distinct();
    } catch (_) {
      return const Stream<bool>.empty();
    }
  }
}
