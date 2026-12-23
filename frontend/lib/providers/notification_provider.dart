import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/notification_model.dart';
import '../repositories/notification_repository.dart';
import '../services/api_service.dart';
import 'cache_provider.dart';
import 'outbox_provider.dart';

final notificationRepositoryProvider =
    Provider<NotificationRepository>((ref) {
  return NotificationRepository(
    ApiService(),
    cache: ref.watch(cacheLookupProvider),
    outbox: ref.watch(outboxServiceProvider),
  );
});

/// Notification history with optimistic read state.
class NotificationsNotifier
    extends AsyncNotifier<List<NotificationModel>> {
  @override
  Future<List<NotificationModel>> build() {
    return ref
        .read(notificationRepositoryProvider)
        .getNotifications();
  }

  Future<void> refresh() async {
    final next = await AsyncValue.guard(
      () => ref
          .read(notificationRepositoryProvider)
          .getNotifications(),
    );

    state = next;
  }

  Future<void> markAsRead(String? id) async {
    if (id == null) {
      return;
    }

    final current = state.value;

    if (current == null) {
      return;
    }

    NotificationModel? target;

    for (final notification in current) {
      if (notification.id == id) {
        target = notification;
        break;
      }
    }

    if (target == null || target.isRead) {
      return;
    }

    state = AsyncData([
      for (final notification in current)
        notification.id == id
            ? notification.copyWith(isRead: true)
            : notification,
    ]);

    try {
      await ref
          .read(notificationRepositoryProvider)
          .markAsRead(id);

      ref.invalidate(
        unreadNotificationCountProvider,
      );
    } catch (_) {
      ref.invalidateSelf();
      rethrow;
    }
  }

  Future<void> markAllAsRead() async {
    final current = state.value;

    if (current == null ||
        !current.any((n) => !n.isRead)) {
      return;
    }

    state = AsyncData([
      for (final notification in current)
        notification.isRead
            ? notification
            : notification.copyWith(isRead: true),
    ]);

    try {
      await ref
          .read(notificationRepositoryProvider)
          .markAllAsRead();

      ref.invalidate(
        unreadNotificationCountProvider,
      );
    } catch (_) {
      ref.invalidateSelf();
      rethrow;
    }
  }
}

final notificationsProvider =
    AsyncNotifierProvider<
        NotificationsNotifier,
        List<NotificationModel>>(
  NotificationsNotifier.new,
);

final unreadNotificationCountProvider =
    FutureProvider<int>((ref) {
  return ref
      .read(notificationRepositoryProvider)
      .getUnreadCount();
});
