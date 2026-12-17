import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/repositories/notification_repository.dart';
import 'package:food_rescue_mobile/services/api_service.dart';
import 'package:food_rescue_mobile/services/push_notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolvePushTarget', () {
    test('opens the claim screen for an NGO claim notification', () {
      final target = resolvePushTarget(
        {'claimId': 'claim-123', 'eventType': 'CLAIM_RECEIVED'},
        role: 'NGO',
      );

      expect(target.claimId, 'claim-123');
      expect(target.route, '/ngo/claim/claim-123');
    });

    test('opens the claim screen for a donor claim notification', () {
      final target = resolvePushTarget(
        {'claimId': ' claim-456 '},
        role: 'DONOR',
      );

      expect(target.claimId, 'claim-456');
      expect(target.route, '/donor/claim/claim-456');
    });

    test('falls back to the NGO notification centre without a claim', () {
      final target = resolvePushTarget(
        {'eventType': 'NEW_LISTING_CREATED'},
        role: 'NGO',
      );

      expect(target.claimId, isNull);
      expect(target.route, '/ngo/notifications');
    });

    test('falls back to the donor notification centre when role is missing',
        () {
      final target = resolvePushTarget(const {}, role: null);

      expect(target.claimId, isNull);
      expect(target.route, '/donor/notifications');
    });

    test('ignores a blank claim id', () {
      final target = resolvePushTarget(
        {'claimId': '   '},
        role: 'NGO',
      );

      expect(target.claimId, isNull);
      expect(target.route, '/ngo/notifications');
    });
  });

  group('NotificationRepository device tokens', () {
    late List<http.Request> requests;
    late NotificationRepository repository;

    setUp(() {
      ApiService.resetRefreshState();
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      requests = [];

      final api = ApiService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'DELETE') {
            return http.Response('', 204);
          }
          return http.Response(
            '',
            204,
            headers: const {'content-type': 'application/json'},
          );
        }),
        tokenStorage: TokenStorage(),
      );
      repository = NotificationRepository(api);
    });

    test('registerDeviceToken posts the token and platform', () async {
      await repository.registerDeviceToken(
        token: 'fcm-token-abc',
        platform: 'ANDROID',
      );

      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(
        requests.single.url.path,
        endsWith('/notifications/devices'),
      );
      expect(
        jsonDecode(requests.single.body),
        {'token': 'fcm-token-abc', 'platform': 'ANDROID'},
      );
    });

    test('unregisterDeviceToken deletes the token query parameter', () async {
      await repository.unregisterDeviceToken('fcm-token-abc');

      expect(requests, hasLength(1));
      expect(requests.single.method, 'DELETE');
      expect(
        requests.single.url.path,
        endsWith('/notifications/devices'),
      );
      expect(
        requests.single.url.queryParameters,
        {'token': 'fcm-token-abc'},
      );
    });
  });
}
