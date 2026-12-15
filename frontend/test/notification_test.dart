import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/models/notification_model.dart';
import 'package:food_rescue_mobile/repositories/notification_repository.dart';
import 'package:food_rescue_mobile/services/api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  NotificationRepository repositoryWith(
    List<http.Request> requests,
    dynamic body,
  ) {
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(body),
          200,
          headers: const {
            'content-type': 'application/json',
          },
        );
      }),
      tokenStorage: TokenStorage(),
    );

    return NotificationRepository(api);
  }

  group('NotificationRepository', () {
    test('unwraps the Spring Page content wrapper', () async {
      final requests = <http.Request>[];

      final repository = repositoryWith(
        requests,
        {
          'content': [
            {
              'id': '1f0e4b1a-0000-4000-8000-000000000001',
              'type': 'CLAIM_APPROVED',
              'title': 'Claim approved!',
              'body': 'The donor approved your pickup.',
              'isRead': false,
              'createdAt': '2026-12-10T15:05:00',
            },
          ],
          'pageable': {'pageNumber': 0, 'pageSize': 20},
          'totalElements': 1,
        },
      );

      final notifications = await repository.getNotifications();

      expect(notifications, hasLength(1));
      expect(
        notifications.single.type,
        'CLAIM_APPROVED',
      );
      expect(
        notifications.single.title,
        'Claim approved!',
      );
      expect(
        notifications.single.isRead,
        isFalse,
      );
      expect(
        requests.single.url.path,
        endsWith('/notifications'),
      );
    });

    test('accepts a list wrapped in data', () async {
      final requests = <http.Request>[];

      final repository = repositoryWith(
        requests,
        {
          'data': [
            {
              'id': '2',
              'title': 'Pickup completed',
              'body': 'Thank you for rescuing food!',
              'isRead': true,
            },
          ],
        },
      );

      final notifications = await repository.getNotifications();

      expect(notifications, hasLength(1));
      expect(
        notifications.single.isRead,
        isTrue,
      );
    });

    test('parses the unread count', () async {
      final requests = <http.Request>[];

      final repository = repositoryWith(
        requests,
        {'count': 3},
      );

      expect(
        await repository.getUnreadCount(),
        3,
      );
      expect(
        requests.single.url.path,
        endsWith('/notifications/unread-count'),
      );
    });

    test('parses a string unread count', () async {
      final repository = repositoryWith(
        <http.Request>[],
        {'count': '4'},
      );

      expect(
        await repository.getUnreadCount(),
        4,
      );
    });

    test('mark all as read calls the read-all endpoint', () async {
      final requests = <http.Request>[];

      final repository = repositoryWith(
        requests,
        {},
      );

      await repository.markAllAsRead();

      expect(requests, hasLength(1));
      expect(
        requests.single.method,
        'PUT',
      );
      expect(
        requests.single.url.path,
        endsWith('/notifications/read-all'),
      );
    });
  });

  group('NotificationModel', () {
    test('parses the type and falls back for the body', () {
      final model = NotificationModel.fromJson({
        'id': 'abc',
        'type': 'CLAIM_RECEIVED',
        'title': 'New claim',
        'message': 'An NGO wants your bread',
        'isRead': false,
        'createdAt': '2026-12-10T15:05:00',
      });

      expect(model.type, 'CLAIM_RECEIVED');
      expect(model.body, 'An NGO wants your bread');
      expect(model.createdAt, isNotNull);
    });

    test('copyWith marks a notification as read', () {
      const model = NotificationModel(
        id: 'abc',
        type: 'CLAIM_RECEIVED',
        title: 'New claim',
        body: 'An NGO wants your bread',
        isRead: false,
      );

      final read = model.copyWith(isRead: true);

      expect(read.isRead, isTrue);
      expect(read.id, 'abc');
      expect(read.type, 'CLAIM_RECEIVED');
      expect(model.isRead, isFalse);
    });
  });
}
