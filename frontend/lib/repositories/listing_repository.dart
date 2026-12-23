import 'package:image_picker/image_picker.dart';

import '../core/errors/app_exception.dart';
import '../data/cache/local_cache.dart';
import '../models/listing_model.dart';
import '../services/api_service.dart';

class ListingRepository {
  final ApiService _api;
  final CacheLookup? _cache;

  ListingRepository(this._api, {CacheLookup? cache}) : _cache = cache;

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
  }) async {
    final response = await _api.post(
      '/listings',
      body: {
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
        'imageObjectKeys': imageObjectKeys,
        'imageCaptions': imageCaptions,
      },
    );

    final raw = _extractOptionalMap(response);

    if (raw != null) {
      final cache = await _openCache();
      await cache?.upsertMineListing(raw);
    }

    return ListingModel.fromJson(raw ?? {});
  }

  Future<void> updateListing(
      String id, {
        required Map<String, dynamic> body,
      }) async {
    final response = await _api.put(
      '/listings/$id',
      body: body,
    );

    final raw = _extractOptionalMap(response);

    if (raw != null) {
      final cache = await _openCache();
      await cache?.updateListing(raw);
    }
  }

  Future<void> deleteListing(String id) async {
    await _api.delete('/listings/$id');

    final cache = await _openCache();
    await cache?.removeListing(id);
  }

  Future<String?> uploadImage(
      XFile image, {
        String folder = 'listings',
      }) async {
    final response = await _api.uploadFile(
      '/images/upload',
      image.path,
      mimeType: image.mimeType,
      extraFields: {
        'folder': folder,
      },
    );

    final map = _extractMap(response);

    return map['objectKey']?.toString() ??
        map['url']?.toString();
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
