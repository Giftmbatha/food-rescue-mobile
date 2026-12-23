import 'package:image_picker/image_picker.dart';

import '../core/errors/app_exception.dart';
import '../core/utils/id_generator.dart';
import '../data/cache/local_cache.dart';
import '../models/listing_model.dart';
import '../services/api_service.dart';
import '../services/outbox_service.dart';

class ListingRepository {
  final ApiService _api;
  final CacheLookup? _cache;
  final OutboxService? _outbox;

  ListingRepository(
    this._api, {
    CacheLookup? cache,
    OutboxService? outbox,
  })  : _cache = cache,
        _outbox = outbox;

  Future<LocalCache?> _openCache() => resolveCache(_cache);

  Future<List<ListingModel>> getListings({
    Map<String, String>? filters,
  }) async {
    final cache = await _openCache();

    try {
      final response = await _api.get(
        '/listings',
        queryParameters: filters,
      );

      final raw = _extractList(response);

      if (filters == null || filters.isEmpty) {
        await cache?.replaceAvailableListings(raw);
      }

      return raw.map(ListingModel.fromJson).toList();
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getAvailableListings(
          category: filters?['category'],
          status: filters?['status'],
        );

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  /// Listings that belong to the signed-in donor, across every status.
  Future<List<ListingModel>> getMyListings({
    int page = 0,
    int size = 50,
  }) async {
    final cache = await _openCache();

    try {
      final response = await _api.get(
        '/listings/mine',
        queryParameters: {
          'page': page.toString(),
          'size': size.toString(),
        },
      );

      final raw = _extractList(response);

      if (page == 0) {
        await cache?.replaceMyListings(raw);
      }

      return raw.map(ListingModel.fromJson).toList();
    } catch (error) {
      if (isOfflineFailure(error) && page == 0) {
        final cached = await cache?.getMyListings();

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  Future<List<ListingModel>> getNearbyListings({
    required double latitude,
    required double longitude,
    double distanceMeters = 5000,
  }) async {
    final cache = await _openCache();

    try {
      final response = await _api.get(
        '/listings/nearby',
        queryParameters: {
          'lat': latitude.toString(),
          'lng': longitude.toString(),
          'distance': distanceMeters.toString(),
          'page': '0',
          'size': '20',
        },
      );

      final raw = _extractList(response);

      await cache?.replaceNearbyListings(
        raw,
        query: NearbyQuery(
          latitude: latitude,
          longitude: longitude,
          distanceMeters: distanceMeters,
        ),
      );

      return raw.map(ListingModel.fromJson).toList();
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getNearbyListings(
          latitude: latitude,
          longitude: longitude,
          distanceMeters: distanceMeters,
        );

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  Future<ListingModel> getListing(String id) async {
    final cache = await _openCache();

    try {
      final response = await _api.get('/listings/$id');
      final raw = _extractOptionalMap(response);

      if (raw != null) {
        await cache?.updateListing(raw);
      }

      return ListingModel.fromJson(raw ?? {});
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getListing(id);

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  Future<ListingModel> createListing({
    required String title,
    String? description,
    required String category,
    required double quantityKg,
    required DateTime expiryDate,
    required String pickupAddress,
    double? pickupLatitude,
    double? pickupLongitude,
    required String pickupWindow,
    String? pickupNotes,
    bool allowPartialClaims = false,
    List<String> imageObjectKeys = const [],
    List<String> imageCaptions = const [],
    List<String> localImagePaths = const [],
  }) async {
    final idempotencyKey = generateUuidV4();
    final uploadedKeys = <String>[...imageObjectKeys];
    var remainingLocal = <String>[];

    Map<String, dynamic> buildBody() {
      return {
        'title': title,
        'description': description,
        'category': category,
        'quantityKg': quantityKg,
        'expiryDate': expiryDate.toIso8601String(),
        'pickupAddress': pickupAddress,
        'pickupLatitude': pickupLatitude,
        'pickupLongitude': pickupLongitude,
        'pickupWindow': pickupWindow,
        'pickupNotes': pickupNotes,
        'allowPartialClaims': allowPartialClaims,
        'imageObjectKeys': uploadedKeys,
        'imageCaptions': imageCaptions,
      };
    }

    try {
      for (var i = 0; i < localImagePaths.length; i++) {
        try {
          final key = await _uploadLocalImage(localImagePaths[i]);
          if (key != null && key.trim().isNotEmpty) {
            uploadedKeys.add(key);
          }
        } catch (error) {
          if (isOfflineFailure(error)) {
            remainingLocal = localImagePaths.sublist(i);
          }
          rethrow;
        }
      }

      final response = await _api.post(
        '/listings',
        body: buildBody(),
        idempotencyKey: idempotencyKey,
      );

      final raw = _extractOptionalMap(response);

      if (raw != null) {
        final cache = await _openCache();
        await cache?.upsertMineListing(raw);
      }

      return ListingModel.fromJson(raw ?? {});
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }

      final cache = await _openCache();
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        rethrow;
      }

      final queued = await outbox.queueListingCreate(
        cache: cache,
        idempotencyKey: idempotencyKey,
        tempId: generateLocalId('local-listing'),
        body: buildBody(),
        title: title,
        sourceImagePaths: remainingLocal,
        imageCaptions: imageCaptions,
      );

      return queued.listing;
    }
  }

  /// Returns true when the edit could not reach the server and was queued in
  /// the outbox for the sync coordinator.
  Future<bool> updateListing(
    String id, {
    required Map<String, dynamic> body,
    List<String> localImagePaths = const [],
    List<String> imageCaptions = const [],
    String? expectedUpdatedAt,
  }) async {
    final idempotencyKey = generateUuidV4();
    final workingBody = _copyMap(body);
    final cache = await _openCache();

    // Optimistic concurrency: send the last server-issued updatedAt. If the
    // cache has none, the server answers 428 and we resolve it from GET.
    final resolvedExpected = _firstNonEmpty([
      expectedUpdatedAt,
      workingBody['expectedUpdatedAt']?.toString(),
      (await cache?.getListing(id))?.updatedAt?.toIso8601String(),
    ]);
    if (resolvedExpected != null) {
      workingBody['expectedUpdatedAt'] = resolvedExpected;
    }

    final uploadedKeys = <String>[];
    final existingKeys = workingBody['imageObjectKeys'];
    if (existingKeys is List) {
      uploadedKeys.addAll(
        existingKeys.map((key) => key.toString()).where((key) => key.isNotEmpty),
      );
    }
    final hadImageKeys = workingBody.containsKey('imageObjectKeys');
    var remainingLocal = <String>[];

    Map<String, dynamic> buildBody() {
      final copy = _copyMap(workingBody);
      if (uploadedKeys.isNotEmpty || hadImageKeys) {
        copy['imageObjectKeys'] = [...uploadedKeys];
      }
      if (imageCaptions.isNotEmpty) {
        copy['imageCaptions'] = [...imageCaptions];
      }
      return copy;
    }

    Future<void> queueOffline() async {
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        throw const ApiException('Unable to queue the listing update.');
      }

      await outbox.queueListingUpdate(
        cache: cache,
        idempotencyKey: idempotencyKey,
        listingId: id,
        body: buildBody(),
        sourceImagePaths: remainingLocal,
        imageCaptions: imageCaptions,
      );
    }

    try {
      for (var i = 0; i < localImagePaths.length; i++) {
        try {
          final key = await _uploadLocalImage(localImagePaths[i]);
          if (key != null && key.trim().isNotEmpty) {
            uploadedKeys.add(key);
          }
        } catch (error) {
          if (isOfflineFailure(error)) {
            remainingLocal = localImagePaths.sublist(i);
          }
          rethrow;
        }
      }
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }
      await queueOffline();
      return true;
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _api.put(
          '/listings/$id',
          body: buildBody(),
          idempotencyKey: idempotencyKey,
        );

        final raw = _extractOptionalMap(response);

        if (raw != null) {
          await cache?.updateListing(raw);
        }
        return false;
      } catch (error) {
        if (error is ApiException && error.statusCode == 428 && attempt == 0) {
          String? latest;
          try {
            latest = await _fetchLatestUpdatedAt(id, cache);
          } catch (fetchError) {
            if (isOfflineFailure(fetchError)) {
              await queueOffline();
              return true;
            }
          }

          if (latest != null && latest.isNotEmpty) {
            workingBody['expectedUpdatedAt'] = latest;
            continue;
          }
          rethrow;
        }

        if (error is ApiException && error.statusCode == 409) {
          await _cacheConflictEntity(error, cache);
          rethrow;
        }

        if (!isOfflineFailure(error)) {
          rethrow;
        }

        await queueOffline();
        return true;
      }
    }

    return false;
  }

  Future<void> deleteListing(
    String id, {
    String? expectedUpdatedAt,
  }) async {
    final idempotencyKey = generateUuidV4();
    final cache = await _openCache();
    var currentExpected = _firstNonEmpty([
      expectedUpdatedAt,
      (await cache?.getListing(id))?.updatedAt?.toIso8601String(),
    ]);

    Future<void> queueOffline() async {
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        throw const ApiException('Unable to queue the listing deletion.');
      }

      final title = (await cache.getListing(id))?.title ?? 'Listing';
      await outbox.queueListingDelete(
        cache: cache,
        idempotencyKey: idempotencyKey,
        listingId: id,
        title: title,
        expectedUpdatedAt: currentExpected,
      );
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      final query = <String, String>{
        if (currentExpected != null) 'expectedUpdatedAt': currentExpected,
      };

      try {
        await _api.delete(
          '/listings/$id',
          queryParameters: query.isEmpty ? null : query,
          idempotencyKey: idempotencyKey,
        );

        await cache?.removeListing(id);
        return;
      } catch (error) {
        if (error is ApiException && error.statusCode == 428 && attempt == 0) {
          String? latest;
          try {
            latest = await _fetchLatestUpdatedAt(id, cache);
          } catch (fetchError) {
            if (isOfflineFailure(fetchError)) {
              await queueOffline();
              return;
            }
          }

          if (latest != null && latest.isNotEmpty) {
            currentExpected = latest;
            continue;
          }
          rethrow;
        }

        if (error is ApiException && error.statusCode == 409) {
          await _cacheConflictEntity(error, cache);
          rethrow;
        }

        if (!isOfflineFailure(error)) {
          rethrow;
        }

        await queueOffline();
        return;
      }
    }
  }

  String? _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      if (value != null && value.trim().isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  Future<String?> _fetchLatestUpdatedAt(
    String id,
    LocalCache? cache,
  ) async {
    final response = await _api.get('/listings/$id');
    final raw = _extractOptionalMap(response);
    if (raw == null) return null;

    await cache?.updateListing(raw);
    final updatedAt = raw['updatedAt']?.toString();
    return updatedAt == null || updatedAt.isEmpty ? null : updatedAt;
  }

  Future<void> _cacheConflictEntity(
    ApiException error,
    LocalCache? cache,
  ) async {
    final details = error.details;
    if (details is Map) {
      final data = details['data'];
      if (data is Map && cache != null) {
        await cache.updateListing(
          Map<String, dynamic>.from(data),
        );
      }
    }
  }

  Future<String?> uploadImage(
      XFile image, {
        String folder = 'listings',
      }) async {
    return _uploadLocalImage(image.path, folder: folder);
  }

  Future<String?> _uploadLocalImage(
    String path, {
    String folder = 'listings',
  }) async {
    final response = await _api.uploadFile(
      '/images/upload',
      path,
      extraFields: {
        'folder': folder,
      },
    );

    final map = _extractMap(response);

    return map['objectKey']?.toString() ??
        map['url']?.toString();
  }

  Map<String, dynamic> _copyMap(Map<String, dynamic> source) {
    return source.map((key, value) {
      if (value is List) return MapEntry(key, List<dynamic>.from(value));
      if (value is Map) {
        return MapEntry(key, Map<String, dynamic>.from(value));
      }
      return MapEntry(key, value);
    });
  }

  List<Map<String, dynamic>> _extractList(
      dynamic response,
      ) {
    dynamic data = response;

    if (data is Map<String, dynamic> &&
        data['data'] != null) {
      data = data['data'];
    }

    if (data is Map<String, dynamic> &&
        data['content'] is List) {
      data = data['content'];
    }

    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .toList();
    }

    return [];
  }

  Map<String, dynamic>? _extractOptionalMap(
      dynamic response,
      ) {
    final map = _extractMap(response);
    return map.isEmpty ? null : map;
  }

  Map<String, dynamic> _extractMap(
      dynamic response,
      ) {
    if (response is Map<String, dynamic>) {
      final data = response['data'];

      if (data is Map<String, dynamic>) {
        return data;
      }

      return response;
    }

    return {};
  }
}
