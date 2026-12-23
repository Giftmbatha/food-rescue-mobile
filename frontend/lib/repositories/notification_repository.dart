import '../core/errors/app_exception.dart';
import '../data/cache/local_cache.dart';
import '../models/notification_model.dart';
import '../services/api_service.dart';

class NotificationRepository {
  final ApiService _api;
  final CacheLookup? _cache;

  NotificationRepository(this._api, {CacheLookup? cache}) : _cache = cache;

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
    await _api.put(
      '/notifications/$id/read',
    );

    final cache = await resolveCache(_cache);
    await cache?.markNotificationRead(id);
  }

  Future<void> markAllAsRead() async {
    await _api.put(
      '/notifications/read-all',
    );

    final cache = await resolveCache(_cache);
    await cache?.markAllNotificationsRead();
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
