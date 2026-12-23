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
    final key = await _keyStorage.keyForUser(userId);

    if (!CacheKeyStorage.isValidKey(key)) {
      throw StateError('Invalid cache encryption key.');
    }

    final directory = await _supportDirectory();
    final safeUserId = userId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final file = File(
      p.join(directory.path, 'food_rescue_cache_$safeUserId.sqlite'),
    );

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
}
