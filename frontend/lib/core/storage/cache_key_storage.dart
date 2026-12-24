import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the per-user encryption key for the offline cache database.
///
/// Keys are 256-bit random values encoded as 64 lowercase hex characters so
/// they can be passed to SQLCipher as a raw key (`PRAGMA key = "x'...'"`).
/// They live only in the platform secure store (Android Keystore backed /
/// iOS Keychain), never in SharedPreferences or the database file.
class CacheKeyStorage {
  CacheKeyStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  static final CacheKeyStorage shared = CacheKeyStorage();

  static const String _keyPrefix = 'cache_db_key_';

  static final RegExp _hexKeyPattern = RegExp(r'^[0-9a-f]{64}$');

  final FlutterSecureStorage _storage;

  /// Returns the existing key for [userId], generating and persisting a new
  /// one on first use.
  Future<String> keyForUser(String userId) async {
    final storageKey = '$_keyPrefix$userId';
    final existing = await _storage.read(key: storageKey);

    if (existing != null && isValidKey(existing)) {
      return existing;
    }

    final generated = generateKey();
    await _storage.write(key: storageKey, value: generated);
    return generated;
  }

  Future<void> deleteKeyForUser(String userId) {
    return _storage.delete(key: '$_keyPrefix$userId');
  }

  /// Removes every cached database key (used when wiping local data on logout).
  Future<void> deleteAll() async {
    final all = await _storage.readAll();
    final cacheKeys =
        all.keys.where((key) => key.startsWith(_keyPrefix)).toList();

    for (final key in cacheKeys) {
      await _storage.delete(key: key);
    }
  }

  /// Removes every cached database key except [keepUserId]'s.
  ///
  /// Used when a different account signs in on this device: the previous
  /// account's encrypted cache is deleted with its key so it can never be
  /// reopened.
  Future<int> deleteKeysExcept(String keepUserId) async {
    final keepKey = '$_keyPrefix$keepUserId';
    final all = await _storage.readAll();
    final staleKeys = all.keys
        .where((key) => key.startsWith(_keyPrefix) && key != keepKey)
        .toList();

    for (final key in staleKeys) {
      await _storage.delete(key: key);
    }

    return staleKeys.length;
  }

  static String generateKey() {
    final random = Random.secure();
    final buffer = StringBuffer();

    for (var i = 0; i < 32; i++) {
      buffer.write(
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      );
    }

    return buffer.toString();
  }

  static bool isValidKey(String value) => _hexKeyPattern.hasMatch(value);
}
