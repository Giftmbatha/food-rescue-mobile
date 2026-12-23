import 'package:connectivity_plus/connectivity_plus.dart';

/// Lightweight connectivity check used to decide when to show offline
/// fallbacks (cached list, offline map banner).
abstract class ConnectivityService {
  Future<bool> hasConnection();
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
}
