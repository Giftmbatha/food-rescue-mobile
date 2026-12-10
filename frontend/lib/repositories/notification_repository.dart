import '../models/notification_model.dart';
import '../services/api_service.dart';

class NotificationRepository {
  final ApiService _api;

  NotificationRepository(this._api);

  Future<List<NotificationModel>>
      getNotifications() async {
    final response =
        await _api.get('/notifications');

    final data = _unwrap(response);

    final entries = data is List
        ? data
        : data is Map<String, dynamic> &&
                data['content'] is List
            ? data['content'] as List
            : const [];

    return entries
        .whereType<Map<String, dynamic>>()
        .map(NotificationModel.fromJson)
        .toList();
  }

  Future<int> getUnreadCount() async {
    final response = await _api.get(
      '/notifications/unread-count',
    );

    final data = _unwrap(response);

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
  }

  Future<void> markAllAsRead() async {
    await _api.put(
      '/notifications/read-all',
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
