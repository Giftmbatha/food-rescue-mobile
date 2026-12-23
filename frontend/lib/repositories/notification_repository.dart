import '../core/errors/app_exception.dart';
import '../core/utils/id_generator.dart';
import '../data/cache/local_cache.dart';
import '../models/notification_model.dart';
import '../services/api_service.dart';
import '../services/outbox_service.dart';

class NotificationRepository {
  final ApiService _api;
  final CacheLookup? _cache;
  final OutboxService? _outbox;

  NotificationRepository(
    this._api, {
    CacheLookup? cache,
    OutboxService? outbox,
  })  : _cache = cache,
        _outbox = outbox;

  Future<List<NotificationModel>>
      getNotifications() async {
    final cache = await resolveCache(_cache);

    try {
      final response =
          await _api.get('/notifications');

      final data = _unwrap(response);

      final entries = data is List
          ? data
          : data is Map<String, dynamic> &&
                  data['content'] is List
              ? data['content'] as List
              : const [];

      final raw = entries
          .whereType<Map<String, dynamic>>()
          .toList();

      await cache?.replaceNotifications(raw);

      return raw.map(NotificationModel.fromJson).toList();
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getNotifications();

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  Future<int> getUnreadCount() async {
    final cache = await resolveCache(_cache);

    try {
      final response = await _api.get(
        '/notifications/unread-count',
      );

      final data = _unwrap(response);
      final count = _parseCount(data);

      await cache?.setUnreadCount(count);

      return count;
    } catch (error) {
      if (isOfflineFailure(error)) {
        final cached = await cache?.getUnreadCount();

        if (cached != null) {
          return cached;
        }
      }

      rethrow;
    }
  }

  int _parseCount(dynamic data) {
    if (data is Map<String, dynamic>) {
      final count = data['count'];

      if (count is num) {
        return count.toInt();
      }

      if (count is String) {
        return int.tryParse(count) ?? 0;
      }
    }

    return 0;
  }

  Future<void> markAsRead(
    String id,
  ) async {
    final idempotencyKey = generateUuidV4();

    try {
      final response = await _api.put(
        '/notifications/$id/read',
        idempotencyKey: idempotencyKey,
      );

      final cache = await resolveCache(_cache);
      final raw = _unwrap(response);
      if (raw is Map<String, dynamic> && raw['id'] != null) {
        await cache?.upsertNotification(raw);
      } else {
        await cache?.markNotificationRead(id);
      }
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }

      final cache = await resolveCache(_cache);
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        rethrow;
      }

      await outbox.queueNotificationRead(
        cache: cache,
        idempotencyKey: idempotencyKey,
        id: id,
      );
    }
  }

  Future<void> markAllAsRead() async {
    final idempotencyKey = generateUuidV4();

    try {
      await _api.put(
        '/notifications/read-all',
        idempotencyKey: idempotencyKey,
      );

      final cache = await resolveCache(_cache);
      await cache?.markAllNotificationsRead();
    } catch (error) {
      if (!isOfflineFailure(error)) {
        rethrow;
      }

      final cache = await resolveCache(_cache);
      final outbox = _outbox;
      if (cache == null || outbox == null) {
        rethrow;
      }

      await outbox.queueNotificationReadAll(
        cache: cache,
        idempotencyKey: idempotencyKey,
      );
    }
  }

  /// Register (or refresh) this device's FCM token for the signed-in user.
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  }) async {
    await _api.post(
      '/notifications/devices',
      body: {
        'token': token,
        'platform': platform,
      },
    );
  }

  /// Remove this device's FCM token, e.g. on logout.
  Future<void> unregisterDeviceToken(
    String token,
  ) async {
    await _api.delete(
      '/notifications/devices',
      queryParameters: {'token': token},
    );
  }

  /// The API may wrap responses in `{ "data": ... }`.
  dynamic _unwrap(dynamic response) {
    dynamic data = response;

    if (data is Map<String, dynamic> &&
        data.containsKey('data')) {
      data = data['data'] ?? data;
    }

    return data;
  }
}
