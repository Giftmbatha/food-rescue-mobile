import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the session tokens in the platform secure store (Android Keystore
/// backed encryption / iOS Keychain) and migrates any tokens left behind in
/// the old plain-text SharedPreferences store.
class TokenStorage {
  TokenStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  /// Shared instance used by default across the app so every [ApiService]
  /// sees the same tokens and session-expired events.
  static final TokenStorage shared = TokenStorage();

  static const _accessTokenKey = 'access_token';
  static const _refreshTokenKey = 'refresh_token';

  final FlutterSecureStorage _storage;
  final StreamController<void> _sessionExpired =
      StreamController<void>.broadcast();

  Future<void>? _migration;

  /// Emits when the server rejects the refresh token and the stored session
  /// has been discarded. Listeners (the auth notifier) should move the app to
  /// the signed-out state.
  Stream<void> get sessionExpired => _sessionExpired.stream;

  Future<String?> get accessToken async {
    await _ensureMigrated();
    return _storage.read(key: _accessTokenKey);
  }

  Future<String?> get refreshToken async {
    await _ensureMigrated();
    return _storage.read(key: _refreshTokenKey);
  }

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _ensureMigrated();
    await _storage.write(key: _accessTokenKey, value: accessToken);
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
  }

  Future<void> clear() async {
    await _ensureMigrated();
    await _storage.delete(key: _accessTokenKey);
    await _storage.delete(key: _refreshTokenKey);
  }

  /// Discard the session and tell listeners it expired. Used when the server
  /// rejects the refresh token, so no further request is attempted with it.
  Future<void> expireSession() async {
    await clear();
    if (!_sessionExpired.isClosed) {
      _sessionExpired.add(null);
    }
  }

  Future<void> _ensureMigrated() {
    return _migration ??= _migrateFromSharedPreferences();
  }

  /// One-time move of tokens written by older builds into secure storage.
  Future<void> _migrateFromSharedPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyAccess = prefs.getString(_accessTokenKey);
      final legacyRefresh = prefs.getString(_refreshTokenKey);

      if (legacyAccess == null && legacyRefresh == null) {
        return;
      }

      if (legacyAccess != null &&
          await _storage.read(key: _accessTokenKey) == null) {
        await _storage.write(key: _accessTokenKey, value: legacyAccess);
      }

      if (legacyRefresh != null &&
          await _storage.read(key: _refreshTokenKey) == null) {
        await _storage.write(key: _refreshTokenKey, value: legacyRefresh);
      }

      await prefs.remove(_accessTokenKey);
      await prefs.remove(_refreshTokenKey);
    } catch (_) {
      // Legacy prefs are best-effort; a failure must never block auth.
    }
  }
}
