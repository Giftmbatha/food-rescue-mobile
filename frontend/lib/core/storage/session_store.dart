import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal identity snapshot used to keep a signed-in session usable while the
/// device is offline.
///
/// Tokens live in [TokenStorage]; this store keeps just enough user/profile
/// information to rebuild the auth state without calling `/auth/me` on a cold
/// start with no connectivity. It is written to the platform secure store so
/// it is protected by the same Keystore/Keychain backing as the tokens.
class SessionSnapshot {
  static const int currentVersion = 1;

  const SessionSnapshot({
    required this.user,
    required this.hasOrganizationProfile,
    required this.savedAt,
  });

  final Map<String, dynamic> user;
  final bool hasOrganizationProfile;
  final DateTime savedAt;

  Map<String, dynamic> toJson() {
    return {
      'version': currentVersion,
      'user': user,
      'hasOrganizationProfile': hasOrganizationProfile,
      'savedAt': savedAt.toUtc().toIso8601String(),
    };
  }

  /// Returns null when the payload is malformed or written by an incompatible
  /// app version; a stale snapshot must never block a fresh sign-in.
  static SessionSnapshot? fromJson(Map<String, dynamic> json) {
    if (json['version'] != currentVersion) {
      return null;
    }

    final rawUser = json['user'];
    if (rawUser is! Map) {
      return null;
    }

    final user = rawUser.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    final id = user['id']?.toString();
    if (id == null || id.isEmpty) {
      return null;
    }

    final hasProfile = json['hasOrganizationProfile'];
    if (hasProfile is! bool) {
      return null;
    }

    final savedAt = DateTime.tryParse(json['savedAt']?.toString() ?? '');

    return SessionSnapshot(
      user: user,
      hasOrganizationProfile: hasProfile,
      savedAt: savedAt ?? DateTime.now(),
    );
  }
}

/// Persists the offline session snapshot in the platform secure store.
class SessionStore {
  SessionStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  static final SessionStore shared = SessionStore();

  static const String _snapshotKey = 'session_snapshot';

  final FlutterSecureStorage _storage;

  Future<SessionSnapshot?> read() async {
    try {
      final raw = await _storage.read(key: _snapshotKey);
      if (raw == null || raw.isEmpty) {
        return null;
      }

      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }

      return SessionSnapshot.fromJson(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
    } catch (_) {
      return null;
    }
  }

  /// Best effort: a secure-storage failure must never block sign-in.
  Future<void> save({
    required Map<String, dynamic> user,
    required bool hasOrganizationProfile,
    DateTime? savedAt,
  }) async {
    try {
      final snapshot = SessionSnapshot(
        user: user,
        hasOrganizationProfile: hasOrganizationProfile,
        savedAt: savedAt ?? DateTime.now(),
      );

      await _storage.write(
        key: _snapshotKey,
        value: jsonEncode(snapshot.toJson()),
      );
    } catch (_) {
      // Ignore; the session still works while the app is running.
    }
  }

  Future<void> clear() async {
    try {
      await _storage.delete(key: _snapshotKey);
    } catch (_) {
      // Best effort.
    }
  }
}
