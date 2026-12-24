import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/errors/app_exception.dart';
import '../core/utils/id_generator.dart';
import '../data/cache/local_cache.dart';
import '../models/claim_model.dart';
import '../models/donor_model.dart';
import '../models/listing_model.dart';
import '../models/ngo_model.dart';
import '../models/outbox_model.dart';
import 'connectivity_service.dart';
import 'outbox_events.dart';

/// Owns queueing offline writes: copies local media into app-private storage,
/// writes optimistic cache updates and records the durable outbox row with a
/// stable idempotency key.
class OutboxService {
  OutboxService({
    required CacheLookup cache,
    ConnectivityService? connectivity,
    Future<Directory> Function()? outboxDirectory,
  })  : _cache = cache,
        _connectivity = connectivity,
        _outboxDirectory =
            outboxDirectory ?? getApplicationSupportDirectory;

  final CacheLookup _cache;
  final ConnectivityService? _connectivity;
  final Future<Directory> Function() _outboxDirectory;

  Future<LocalCache?> getCache() => resolveCache(_cache);

  Future<bool> isOfflineNow() async {
    final connectivity = _connectivity;
    if (connectivity == null) return false;

    try {
      return !(await connectivity.hasConnection());
    } catch (_) {
      return false;
    }
  }

  bool isQueueableError(Object error) => isOfflineFailure(error);

  // ---------------------------------------------------------------------
  // Media staging
  // ---------------------------------------------------------------------

  /// Copy picked images into a private outbox image folder so the queue never
  /// depends on temporary camera/gallery files that the OS may evict.
  Future<List<String>> copyImagesToOutbox(List<String> sourcePaths) async {
    if (sourcePaths.isEmpty) return const [];

    final directory = await _mediaDirectory();
    await directory.create(recursive: true);

    final copied = <String>[];
    for (final sourcePath in sourcePaths) {
      final extension = p.extension(sourcePath);
      final destination = p.join(
        directory.path,
        '${generateLocalId('img')}$extension',
      );
      await File(sourcePath).copy(destination);
      copied.add(destination);
    }
    return copied;
  }

  Future<void> cleanupFiles(Iterable<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        // Cleaning staged media is best effort.
      }
    }
  }

  /// Delete staged images that no queued outbox action references.
  ///
  /// Called when another account's cache was purged so media left behind by
  /// that account cannot linger on the device. The active user's queued
  /// images are kept.
  Future<void> cleanupOrphanedMedia() async {
    final cache = await getCache();
    if (cache == null) {
      // Without the queue we cannot tell which files are still needed.
      return;
    }

    final keep = <String>{};
    try {
      for (final item in await cache.getOutboxItems()) {
        for (final path in item.localImages) {
          keep.add(_pathKey(path));
        }
      }
    } catch (_) {
      return;
    }

    try {
      final directory = await _mediaDirectory();
      if (!await directory.exists()) {
        return;
      }

      await for (final entity in directory.list()) {
        if (entity is! File) continue;
        if (keep.contains(_pathKey(entity.path))) continue;

        try {
          await entity.delete();
        } catch (_) {
          // Best effort.
        }
      }
    } catch (_) {
      // Media cleanup must never block sign-in.
    }
  }

  /// Delete the entire staged media folder (explicit logout).
  Future<void> wipeStagedMedia() async {
    try {
      final directory = await _mediaDirectory();
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } catch (_) {
      // Best effort.
    }
  }

  Future<Directory> _mediaDirectory() async {
    final support = await _outboxDirectory();
    return Directory(p.join(support.path, 'outbox_images'));
  }

  static String _pathKey(String path) {
    final normalized = p.normalize(p.absolute(path));
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  // ---------------------------------------------------------------------
  // Listings
  // ---------------------------------------------------------------------

  Future<({OutboxItem item, ListingModel listing})> queueListingCreate({
    required LocalCache cache,
    required String idempotencyKey,
    required String tempId,
    required Map<String, dynamic> body,
    required String title,
    required List<String> sourceImagePaths,
    List<String> imageCaptions = const [],
  }) async {
    final copied = await copyImagesToOutbox(sourceImagePaths);
    final payloadBody = Map<String, dynamic>.from(body)
      ..remove('expectedUpdatedAt');
    final now = DateTime.now().toUtc().toIso8601String();

    final donor = await cache.getDonorProfile();
    final user = await cache.getUser();
    final cachedListing = <String, dynamic>{
      'id': tempId,
      'donorOrgName': donor?.orgName ?? user?.fullName ?? '',
      'donorOrgType': donor?.orgType ?? '',
      if ((donor?.contactPerson ?? '').isNotEmpty)
        'donorContactPerson': donor!.contactPerson,
      if ((donor?.phone ?? '').isNotEmpty) 'donorPhone': donor!.phone,
      ...payloadBody,
      'title': title,
      'status': 'AVAILABLE',
      'imageUrls': const <String>[],
      'claimCount': 0,
      'createdAt': now,
      'updatedAt': now,
    };

    final label = 'Publish listing: $title';
    final item = await cache.enqueueOutbox(
      operation: OutboxOperation.listingCreate,
      entityId: tempId,
      tempId: tempId,
      label: label,
      payload: {
        'body': payloadBody,
        'localImages': copied,
        'imageCaptions': imageCaptions,
        'title': title,
      },
      idempotencyKey: idempotencyKey,
    );

    await cache.upsertMineListing(cachedListing);
    OutboxEvents.notifyChanged();

    return (
      item: item,
      listing: ListingModel.fromJson(cachedListing),
    );
  }

  Future<void> queueListingUpdate({
    required LocalCache cache,
    required String idempotencyKey,
    required String listingId,
    required Map<String, dynamic> body,
    required List<String> sourceImagePaths,
    List<String> imageCaptions = const [],
  }) async {
    final copied = await copyImagesToOutbox(sourceImagePaths);
    final payloadBody = Map<String, dynamic>.from(body);
    final patch = Map<String, dynamic>.from(body)
      ..remove('expectedUpdatedAt');

    final cached = await cache.getListing(listingId);
    final title = patch['title']?.toString() ?? cached?.title ?? 'Listing';

    await cache.enqueueOutbox(
      operation: OutboxOperation.listingUpdate,
      entityId: listingId,
      label: 'Update listing: $title',
      payload: {
        'body': payloadBody,
        'localImages': copied,
        'imageCaptions': imageCaptions,
        'title': title,
      },
      idempotencyKey: idempotencyKey,
    );

    await cache.patchListing(listingId, patch);
    OutboxEvents.notifyChanged();
  }

  Future<void> queueListingDelete({
    required LocalCache cache,
    required String idempotencyKey,
    required String listingId,
    required String title,
    String? expectedUpdatedAt,
  }) async {
    final query = <String, dynamic>{
      if (expectedUpdatedAt != null && expectedUpdatedAt.isNotEmpty)
        'expectedUpdatedAt': expectedUpdatedAt,
    };

    await cache.enqueueOutbox(
      operation: OutboxOperation.listingDelete,
      entityId: listingId,
      label: 'Delete listing: $title',
      payload: {'query': query},
      idempotencyKey: idempotencyKey,
    );

    await cache.removeListing(listingId);
    OutboxEvents.notifyChanged();
  }

  // ---------------------------------------------------------------------
  // Claims and ratings
  // ---------------------------------------------------------------------

  Future<ClaimModel> queueClaimCreate({
    required LocalCache cache,
    required String idempotencyKey,
    required String listingId,
    required DateTime proposedPickupTime,
    String? message,
  }) async {
    final tempId = generateLocalId('local-claim');
    final listing = await cache.getListing(listingId);
    final ngo = await cache.getNgoProfile();
    final now = DateTime.now().toUtc().toIso8601String();
    final trimmedMessage =
        message != null && message.trim().isNotEmpty ? message.trim() : null;

    final body = <String, dynamic>{
      'listingId': listingId,
      'proposedPickupTime': proposedPickupTime.toIso8601String(),
      if (trimmedMessage != null) 'message': trimmedMessage,
    };

    final title = listing?.title ?? '';
    final raw = <String, dynamic>{
      'id': tempId,
      'listingId': listingId,
      'listingTitle': title,
      if (ngo?.id != null) 'ngoId': ngo!.id,
      'ngoOrgName': ngo?.orgName ?? '',
      'status': 'PENDING',
      'proposedPickupTime': body['proposedPickupTime'],
      if (trimmedMessage != null) 'message': trimmedMessage,
      'createdAt': now,
      'updatedAt': now,
      if (listing != null) ...{
        'category': listing.category,
        'quantityKg': listing.quantityKg,
        'expiryDate': listing.expiryDate.toIso8601String(),
        'pickupAddress': listing.pickupAddress,
        'pickupLatitude': listing.pickupLatitude,
        'pickupLongitude': listing.pickupLongitude,
        'pickupWindow': listing.pickupWindow,
        'pickupNotes': listing.pickupNotes,
        'allowPartialClaims': listing.allowPartialClaims,
      },
      'canRate': false,
    };

    await cache.enqueueOutbox(
      operation: OutboxOperation.claimCreate,
      entityId: tempId,
      tempId: tempId,
      label: title.isEmpty ? 'Claim food' : 'Claim: $title',
      payload: {'body': body, 'title': title},
      idempotencyKey: idempotencyKey,
    );

    await cache.upsertClaim(raw);
    OutboxEvents.notifyChanged();

    return ClaimModel.fromJson(raw);
  }

  Future<ClaimModel> queueClaimStatus({
    required LocalCache cache,
    required String idempotencyKey,
    required String operation,
    required String claimId,
    required String status,
    String? donorResponse,
  }) async {
    final trimmedResponse = donorResponse != null &&
            donorResponse.trim().isNotEmpty
        ? donorResponse.trim()
        : null;
    final body = <String, dynamic>{
      if (trimmedResponse != null) 'donorResponse': trimmedResponse,
    };
    final label = switch (operation) {
      OutboxOperation.claimCancel => 'Cancel claim',
      OutboxOperation.claimApprove => 'Approve claim',
      OutboxOperation.claimReject => 'Reject claim',
      OutboxOperation.claimComplete => 'Complete claim',
      _ => 'Update claim',
    };

    await cache.enqueueOutbox(
      operation: operation,
      entityId: claimId,
      label: label,
      payload: {'body': body},
      idempotencyKey: idempotencyKey,
    );

    final patch = <String, dynamic>{
      'status': status,
      if (trimmedResponse != null) 'donorResponse': trimmedResponse,
      if (operation == OutboxOperation.claimComplete)
        'completedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await cache.patchClaim(claimId, patch);
    OutboxEvents.notifyChanged();

    final cached = await cache.getClaim(claimId);
    return cached ??
        ClaimModel(
          id: claimId,
          status: status,
          donorResponse: trimmedResponse,
        );
  }

  Future<void> queueRating({
    required LocalCache cache,
    required String idempotencyKey,
    required String claimId,
    required int score,
    String? comment,
  }) async {
    final trimmedComment =
        comment != null && comment.trim().isNotEmpty ? comment.trim() : null;

    await cache.enqueueOutbox(
      operation: OutboxOperation.ratingCreate,
      entityId: claimId,
      label: 'Rate handover',
      payload: {
        'body': {
          'claimId': claimId,
          'score': score,
          if (trimmedComment != null) 'comment': trimmedComment,
        },
      },
      idempotencyKey: idempotencyKey,
    );

    await cache.patchClaim(claimId, {
      'canRate': false,
      'myRatingScore': score,
      if (trimmedComment != null) 'myRatingComment': trimmedComment,
    });
    OutboxEvents.notifyChanged();
  }

  // ---------------------------------------------------------------------
  // Profiles
  // ---------------------------------------------------------------------

  Future<DonorModel> queueDonorProfileUpdate({
    required LocalCache cache,
    required String idempotencyKey,
    required String id,
    required Map<String, dynamic> body,
  }) async {
    await cache.enqueueOutbox(
      operation: OutboxOperation.donorProfileUpdate,
      entityId: id,
      label: 'Update donor profile',
      payload: {'body': body},
      idempotencyKey: idempotencyKey,
    );

    await cache.patchCachedProfile(LocalCache.donorProfileKind, {
      ...body,
      'id': id,
    });
    OutboxEvents.notifyChanged();

    return (await cache.getDonorProfile()) ??
        DonorModel.fromJson({...body, 'id': id});
  }

  Future<NgoModel> queueNgoProfileUpdate({
    required LocalCache cache,
    required String idempotencyKey,
    required String id,
    required Map<String, dynamic> body,
  }) async {
    await cache.enqueueOutbox(
      operation: OutboxOperation.ngoProfileUpdate,
      entityId: id,
      label: 'Update organisation profile',
      payload: {'body': body},
      idempotencyKey: idempotencyKey,
    );

    await cache.patchCachedProfile(LocalCache.ngoProfileKind, {
      ...body,
      'id': id,
    });
    OutboxEvents.notifyChanged();

    return (await cache.getNgoProfile()) ??
        NgoModel.fromJson({...body, 'id': id});
  }

  // ---------------------------------------------------------------------
  // Notifications
  // ---------------------------------------------------------------------

  Future<void> queueNotificationRead({
    required LocalCache cache,
    required String idempotencyKey,
    required String id,
  }) async {
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationRead,
      entityId: id,
      label: 'Mark notification read',
      payload: const {},
      idempotencyKey: idempotencyKey,
    );
    await cache.markNotificationRead(id);
    OutboxEvents.notifyChanged();
  }

  Future<void> queueNotificationReadAll({
    required LocalCache cache,
    required String idempotencyKey,
  }) async {
    await cache.enqueueOutbox(
      operation: OutboxOperation.notificationReadAll,
      label: 'Mark all notifications read',
      payload: const {},
      idempotencyKey: idempotencyKey,
    );
    await cache.markAllNotificationsRead();
    OutboxEvents.notifyChanged();
  }
}
