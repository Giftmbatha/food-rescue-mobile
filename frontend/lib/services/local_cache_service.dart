import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/storage/cache_key_storage.dart';
import '../data/cache/app_database.dart';
import '../data/cache/local_cache.dart';

/// Opens and owns the encrypted per-user cache database.
///
/// Each signed-in user gets a separate SQLCipher file encrypted with a random
/// 256-bit key stored in [CacheKeyStorage]. Switching users (or signing out)
/// closes the previous database before opening the next one.
class LocalCacheService {
  LocalCacheService({
    CacheKeyStorage? keyStorage,
    Future<Directory> Function()? supportDirectory,
    AppDatabase Function(QueryExecutor executor)? databaseFactory,
  })  : _keyStorage = keyStorage ?? CacheKeyStorage.shared,
        _supportDirectory = supportDirectory ?? getApplicationSupportDirectory,
        _databaseFactory = databaseFactory ?? AppDatabase.new;

  final CacheKeyStorage _keyStorage;
  final Future<Directory> Function() _supportDirectory;
  final AppDatabase Function(QueryExecutor executor) _databaseFactory;

  static final RegExp _cacheFilePattern = RegExp(
    r'^food_rescue_cache_(.+)\.sqlite(?:-(?:wal|shm|journal))?$',
  );

  String? _userId;
  Future<LocalCache?>? _opening;
  LocalCache? _cache;
  AppDatabase? _database;

  /// The open cache for the active user, if one has finished opening.
  LocalCache? get cache => _cache;

  String? get activeUserId => _userId;

  /// The cache for the active user, waiting for an in-flight open to finish.
  Future<LocalCache?> get current async {
    final opening = _opening;

    if (opening != null) {
      try {
        return await opening;
      } catch (_) {
        return null;
      }
    }

    return _cache;
  }

  /// Switch the active cache user. Passing null closes the database.
  Future<void> setActiveUser(String? userId) async {
    final normalized =
        (userId == null || userId.isEmpty) ? null : userId;

    if (normalized == _userId) {
      final opening = _opening;
      if (opening != null) {
        try {
          await opening;
        } catch (_) {
          // Opening failures are surfaced through [current] returning null.
        }
      }
      return;
    }

    _userId = normalized;

    final previousOpening = _opening;
    _opening = null;
    final previousDatabase = _database;
    _database = null;
    _cache = null;

    if (previousOpening != null) {
      try {
        await previousOpening;
      } catch (_) {
        // Ignore stale open failures while switching users.
      }
    }

    if (previousDatabase != null) {
      try {
        await previousDatabase.close();
      } catch (_) {
        // Best effort close; a new user's database has a different file.
      }
    }

    if (normalized == null) {
      return;
    }

    final opening = _open(normalized);
    _opening = opening;

    try {
      final opened = await opening;

      if (_userId == normalized) {
        _cache = opened;
      } else {
        // The active user changed while this database was opening.
        await opened.close();
      }
    } catch (_) {
      if (_userId == normalized) {
        _opening = null;
        _cache = null;
        _database = null;
        _userId = null;
      }
      rethrow;
    }
  }

  /// Delete every other user's encrypted cache file and key, leaving
  /// [userId]'s cache untouched.
  ///
  /// Called when a different account signs in so a shared device never keeps
  /// another account's offline data. Returns true when something was removed.
  Future<bool> purgeOtherUsers(String userId) async {
    final activeSafeId = _safeUserId(userId);
    var purged = false;

    try {
      final directory = await _supportDirectory();

      if (await directory.exists()) {
        await for (final entity in directory.list()) {
          if (entity is! File) continue;

          final name = p.basename(entity.path);
          final match = _cacheFilePattern.firstMatch(name);
          if (match == null || match.group(1) == activeSafeId) {
            continue;
          }

          try {
            await entity.delete();
            purged = true;
          } catch (_) {
            // A locked file is retried on the next sign-in.
          }
        }
      }
    } catch (_) {
      // Directory access failures must not block sign-in.
    }

    try {
      final removedKeys = await _keyStorage.deleteKeysExcept(userId);
      purged = purged || removedKeys > 0;
    } catch (_) {
      // Key cleanup is best effort.
    }

    return purged;
  }

  /// Wipe every local cache database and key on this device.
  ///
  /// Used for an explicit logout: the signed-in user asked to leave, so any
  /// queued offline writes and cached personal data are discarded.
  Future<void> wipeAllUsers() async {
    await close();

    try {
      final directory = await _supportDirectory();

      if (await directory.exists()) {
        await for (final entity in directory.list()) {
          if (entity is! File) continue;
          if (!_cacheFilePattern.hasMatch(p.basename(entity.path))) {
            continue;
          }

          try {
            await entity.delete();
          } catch (_) {
            // Best effort; a leftover file is still encrypted.
          }
        }
      }
    } catch (_) {
      // Directory access failures must not block logout.
    }

    try {
      await _keyStorage.deleteAll();
    } catch (_) {
      // Key cleanup is best effort.
    }
  }

  Future<void> close() async {
    _userId = null;
    final opening = _opening;
    _opening = null;
    _cache = null;
    final database = _database;
    _database = null;

    if (opening != null) {
      try {
        await opening;
      } catch (_) {
        // Already failed to open; nothing to close.
      }
    }

    if (database != null) {
      try {
        await database.close();
      } catch (_) {
        // Closing is best effort on shutdown.
      }
    }
  }

  Future<LocalCache> _open(String userId) async {
    final directory = await _supportDirectory();
    final file = File(
      p.join(
        directory.path,
        'food_rescue_cache_${_safeUserId(userId)}.sqlite',
      ),
    );

    // A secure-storage read failure is not cache corruption; surface it
    // without discarding data.
    final key = await _keyStorage.keyForUser(userId);

    try {
      return await _openFile(file, key);
    } catch (error) {
      // A missing SQLCipher build cannot be fixed by deleting the cache.
      if (error is StateError &&
          error.message.contains('SQLCipher is not available')) {
        rethrow;
      }

      // The file may be corrupt, truncated, or encrypted with a key that was
      // lost when secure storage was reset. The cache is rebuildable, so drop
      // it and try once more with a fresh key.
      await _discard(file, userId);
      final freshKey = await _keyStorage.keyForUser(userId);
      return _openFile(file, freshKey);
    }
  }

  Future<LocalCache> _openFile(
    File file,
    String key,
  ) async {
    if (!CacheKeyStorage.isValidKey(key)) {
      throw StateError('Invalid cache encryption key.');
    }

    final database = _databaseFactory(
      NativeDatabase.createInBackground(
        file,
        setup: (raw) {
          // Refuse to store data unencrypted if the SQLCipher build is missing.
          final cipher = raw.select('PRAGMA cipher_version;');
          if (cipher.isEmpty) {
            throw StateError('SQLCipher is not available in this build.');
          }
          raw.execute("PRAGMA key = \"x'$key'\";");
        },
      ),
    );

    _database = database;

    try {
      // Force the lazy Drift connection to open, which runs migrations and
      // verifies that the key can decrypt the existing database file.
      await database.customSelect('SELECT 1').get();
    } catch (_) {
      if (identical(_database, database)) {
        _database = null;
      }
      try {
        await database.close();
      } catch (_) {
        // Ignore close failures while reporting the open error.
      }
      rethrow;
    }

    return LocalCache(database);
  }

  Future<void> _discard(File file, String userId) async {
    for (final path in [
      file.path,
      '${file.path}-wal',
      '${file.path}-shm',
      '${file.path}-journal',
    ]) {
      try {
        final candidate = File(path);
        if (await candidate.exists()) {
          await candidate.delete();
        }
      } catch (_) {
        // A file that cannot be deleted makes the retry fail, which surfaces
        // through [current] as an unavailable cache.
      }
    }

    try {
      await _keyStorage.deleteKeyForUser(userId);
    } catch (_) {
      // The key is regenerated on the retry.
    }
  }

  static String _safeUserId(String userId) {
    return userId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  }
}
