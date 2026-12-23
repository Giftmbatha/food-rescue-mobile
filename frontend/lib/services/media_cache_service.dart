import 'dart:async';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:file/file.dart' as f;
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Shared disk cache for listing photos (and other remote media).
///
/// Bounded by both count ([maxCacheObjects]) and age ([stalePeriod]); the
/// cache manager evicts the least-recently used files whenever either limit is
/// exceeded.
class MediaCache {
  MediaCache._();

  static const String cacheKey = 'foodRescueMediaCache';
  static const Duration stalePeriod = Duration(days: 14);
  static const int maxCacheObjects = 200;

  /// Lazily created so the cache directory is resolved once, off the build
  /// path, and failures degrade to the image error placeholder.
  static final BaseCacheManager instance = _LazyCacheManager(_create);

  static Future<BaseCacheManager> _create() async {
    final baseDir = await _resolveBaseDirectory();
    final directory = io.Directory(p.join(baseDir.path, cacheKey));
    await directory.create(recursive: true);

    final infoFile = io.File(p.join(baseDir.path, '$cacheKey.json'));

    return CacheManager(
      Config(
        cacheKey,
        stalePeriod: stalePeriod,
        maxNrOfCacheObjects: maxCacheObjects,
        repo: JsonCacheInfoRepository(path: infoFile.path),
        fileSystem: _MediaFileSystem(directory),
      ),
    );
  }

  static Future<io.Directory> _resolveBaseDirectory() async {
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      // Platform channel unavailable (for example in widget tests). The
      // cache still works against the system temp directory.
      return io.Directory.systemTemp;
    }
  }

  /// Removes every cached media file (used by tests and the local data wipe).
  static Future<void> clear() => instance.emptyCache();
}

class _MediaFileSystem implements FileSystem {
  _MediaFileSystem(this._directory);

  final io.Directory _directory;
  static const LocalFileSystem _local = LocalFileSystem();

  @override
  Future<f.File> createFile(String name) async {
    if (!await _directory.exists()) {
      await _directory.create(recursive: true);
    }

    return _local.file(p.join(_directory.path, name));
  }
}

/// Defers constructing the real cache manager until the first operation.
class _LazyCacheManager implements BaseCacheManager {
  _LazyCacheManager(this._loader);

  final Future<BaseCacheManager> Function() _loader;

  late final Future<BaseCacheManager> _manager = _loader();

  Future<T> _with<T>(Future<T> Function(BaseCacheManager manager) action) {
    return _manager.then(action);
  }

  @override
  Future<f.File> getSingleFile(
    String url, {
    String key = '',
    Map<String, String> headers = const {},
  }) {
    return _with(
      (manager) => manager.getSingleFile(url, key: key, headers: headers),
    );
  }

  @override
  @Deprecated('Prefer to use the new getFileStream method')
  Stream<FileInfo> getFile(
    String url, {
    String key = '',
    Map<String, String> headers = const {},
  }) {
    return Stream.fromFuture(_manager)
        .asyncExpand((manager) => manager.getFile(url, key: key, headers: headers));
  }

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    return Stream.fromFuture(_manager).asyncExpand(
      (manager) => manager.getFileStream(
        url,
        key: key,
        headers: headers,
        withProgress: withProgress,
      ),
    );
  }

  @override
  Future<FileInfo> downloadFile(
    String url, {
    String? key,
    Map<String, String>? authHeaders,
    bool force = false,
  }) {
    return _with(
      (manager) => manager.downloadFile(
        url,
        key: key,
        authHeaders: authHeaders,
        force: force,
      ),
    );
  }

  @override
  Future<FileInfo?> getFileFromCache(String key, {bool ignoreMemCache = false}) {
    return _with(
      (manager) => manager.getFileFromCache(
        key,
        ignoreMemCache: ignoreMemCache,
      ),
    );
  }

  @override
  Future<FileInfo?> getFileFromMemory(String key) {
    return _with((manager) => manager.getFileFromMemory(key));
  }

  @override
  Future<f.File> putFile(
    String url,
    Uint8List fileBytes, {
    String? key,
    String? eTag,
    Duration maxAge = const Duration(days: 30),
    String fileExtension = 'file',
  }) {
    return _with(
      (manager) => manager.putFile(
        url,
        fileBytes,
        key: key,
        eTag: eTag,
        maxAge: maxAge,
        fileExtension: fileExtension,
      ),
    );
  }

  @override
  Future<f.File> putFileStream(
    String url,
    Stream<List<int>> source, {
    String? key,
    String? eTag,
    Duration maxAge = const Duration(days: 30),
    String fileExtension = 'file',
  }) {
    return _with(
      (manager) => manager.putFileStream(
        url,
        source,
        key: key,
        eTag: eTag,
        maxAge: maxAge,
        fileExtension: fileExtension,
      ),
    );
  }

  @override
  Future<void> removeFile(String key) {
    return _with((manager) => manager.removeFile(key));
  }

  @override
  Future<void> emptyCache() {
    return _with((manager) => manager.emptyCache());
  }

  @override
  Future<void> dispose() {
    return _with((manager) => manager.dispose());
  }
}
