import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/core/theme/app_colors.dart';
import 'package:food_rescue_mobile/models/notification_model.dart';
import 'package:food_rescue_mobile/providers/notification_provider.dart';
import 'package:food_rescue_mobile/repositories/notification_repository.dart';
import 'package:food_rescue_mobile/screens/notifications/notification_center_screen.dart';

class _FakeNotificationRepository
    implements NotificationRepository {
  _FakeNotificationRepository(
    this.notifications, {
    this.throwOnLoad = false,
  });

  final List<NotificationModel> notifications;
  final bool throwOnLoad;

  final List<String> markedRead = [];
  int markAllCalls = 0;

  @override
  Future<List<NotificationModel>> getNotifications() async {
    if (throwOnLoad) {
      throw Exception('network down');
    }

    return List.of(notifications);
  }

  @override
  Future<int> getUnreadCount() async {
    return notifications.where((n) => !n.isRead).length;
  }

  @override
  Future<void> markAsRead(String id) async {
    markedRead.add(id);
  }

  @override
  Future<void> markAllAsRead() async {
    markAllCalls++;
  }

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  }) async {}

  @override
  Future<void> unregisterDeviceToken(String token) async {}
}

Widget _app(_FakeNotificationRepository repository) {
  return ProviderScope(
    overrides: [
      notificationRepositoryProvider.overrideWithValue(
        repository,
      ),
    ],
    child: const MaterialApp(
      home: NotificationCenterScreen(),
    ),
  );
}

void main() {
  testWidgets(
    'shows notifications and marks one as read on tap',
    (tester) async {
      final repository = _FakeNotificationRepository([
        NotificationModel(
          id: 'n1',
          type: 'CLAIM_APPROVED',
          title: 'Claim approved!',
          body: 'The donor approved your pickup.',
          isRead: false,
          createdAt: DateTime.now(),
        ),
        NotificationModel(
          id: 'n2',
          type: 'SYSTEM_MESSAGE',
          title: 'Welcome to Food Rescue',
          body: 'Updates will appear here.',
          isRead: true,
          createdAt: DateTime.now(),
        ),
      ]);

      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      expect(find.text('Claim approved!'), findsOneWidget);
      expect(
        find.text('The donor approved your pickup.'),
        findsOneWidget,
      );
      expect(find.text('Just now'), findsNWidgets(2));

      await tester.tap(find.text('Claim approved!'));
      await tester.pumpAndSettle();

      expect(repository.markedRead, ['n1']);
    },
  );

  testWidgets(
    'renders timestamps with a readable colour',
    (tester) async {
      final repository = _FakeNotificationRepository([
        NotificationModel(
          id: 'n1',
          type: 'CLAIM_APPROVED',
          title: 'Claim approved!',
          body: 'The donor approved your pickup.',
          isRead: false,
          createdAt: DateTime.now(),
        ),
      ]);

      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      final timestamp = tester.widget<Text>(
        find.text('Just now'),
      );

      expect(timestamp.style?.color, AppColors.muted);
      expect(timestamp.style?.fontWeight, FontWeight.w500);
    },
  );

  testWidgets(
    'marks all notifications as read after confirmation',
    (tester) async {
      final repository = _FakeNotificationRepository([
        NotificationModel(
          id: 'n1',
          type: 'CLAIM_RECEIVED',
          title: 'New claim',
          body: 'An NGO wants your bread.',
          isRead: false,
          createdAt: DateTime.now(),
        ),
      ]);

      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byTooltip('Mark all as read'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Mark all as read?'),
        findsOneWidget,
      );

      await tester.tap(
        find.widgetWithText(
          FilledButton,
          'Mark all',
        ),
      );
      await tester.pumpAndSettle();

      expect(repository.markAllCalls, 1);
      expect(
        find.text(
          'All notifications marked as read.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'shows an empty state when there are no notifications',
    (tester) async {
      final repository =
          _FakeNotificationRepository([]);

      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      expect(
        find.text('No notifications yet'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'shows an error state with a retry action',
    (tester) async {
      final repository = _FakeNotificationRepository(
        [],
        throwOnLoad: true,
      );

      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      expect(
        find.text('Could not load notifications'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(
          FilledButton,
          'Try again',
        ),
        findsOneWidget,
      );
    },
  );
}
