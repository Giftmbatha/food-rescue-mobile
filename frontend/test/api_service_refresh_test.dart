import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/errors/app_exception.dart';
import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/services/api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TokenStorage tokens;

  setUp(() {
    ApiService.resetRefreshState();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    tokens = TokenStorage();
  });

  Future<void> seedTokens({
    String access = 'access-old',
    String refresh = 'refresh-old',
  }) {
    return tokens.saveTokens(
      accessToken: access,
      refreshToken: refresh,
    );
  }

  http.Response jsonResponse(
    Object body, {
    int status = 200,
  }) {
    return http.Response(
      jsonEncode(body),
      status,
      headers: const {
        'content-type': 'application/json',
      },
    );
  }

  Map<String, dynamic> refreshSuccess(
    String accessToken,
  ) {
    return {
      'status': 200,
      'data': {
        'accessToken': accessToken,
        'refreshToken': 'refresh-old',
      },
    };
  }

  test('refreshes on 401 and retries the request once', () async {
    await seedTokens();

    var refreshCalls = 0;
    final apiCalls = <String?>[];

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/refresh')) {
        refreshCalls++;
        expect(
          jsonDecode(request.body)['refreshToken'],
          'refresh-old',
        );
        return jsonResponse(refreshSuccess('access-new'));
      }

      apiCalls.add(request.headers['Authorization']);
      if (request.headers['Authorization'] == 'Bearer access-new') {
        return jsonResponse({'ok': true});
      }
      return jsonResponse({'message': 'expired'}, status: 401);
    });

    final api = ApiService(
      client: client,
      tokenStorage: tokens,
    );

    final result = await api.get('/listings');

    expect(result, {'ok': true});
    expect(refreshCalls, 1);
    expect(apiCalls, [
      'Bearer access-old',
      'Bearer access-new',
    ]);
    expect(await tokens.accessToken, 'access-new');
    expect(await tokens.refreshToken, 'refresh-old');
  });

  test('concurrent 401s share a single refresh (single-flight)', () async {
    await seedTokens();

    var refreshCalls = 0;
    final apiCalls = <String>[];

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/refresh')) {
        refreshCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 25));
        return jsonResponse(refreshSuccess('access-new'));
      }

      apiCalls.add(request.url.path);
      if (request.headers['Authorization'] == 'Bearer access-new') {
        return jsonResponse({'ok': request.url.path});
      }
      return jsonResponse({'message': 'expired'}, status: 401);
    });

    final api = ApiService(
      client: client,
      tokenStorage: tokens,
    );

    final results = await Future.wait([
      api.get('/listings'),
      api.get('/notifications'),
    ]);

    expect(results, [
      {'ok': '/api/v1/listings'},
      {'ok': '/api/v1/notifications'},
    ]);
    expect(refreshCalls, 1);
    expect(
      apiCalls.where((p) => p == '/api/v1/listings'),
      hasLength(2),
    );
    expect(
      apiCalls.where((p) => p == '/api/v1/notifications'),
      hasLength(2),
    );
    expect(await tokens.accessToken, 'access-new');
  });

  test(
    'a rejected refresh clears tokens, emits expiry, and does not loop',
    () async {
      await seedTokens();

      var refreshCalls = 0;
      var apiCalls = 0;
      final expired = <void>[];

      final subscription = tokens.sessionExpired.listen(expired.add);

      final client = MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          return jsonResponse(
            {'message': 'Invalid or expired refresh token'},
            status: 401,
          );
        }
        apiCalls++;
        return jsonResponse(
          {'message': 'Authentication required'},
          status: 401,
        );
      });

      final api = ApiService(
        client: client,
        tokenStorage: tokens,
      );

      await expectLater(
        api.get('/listings'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(refreshCalls, 1);
      expect(apiCalls, 1);
      expect(expired, hasLength(1));
      expect(await tokens.accessToken, isNull);
      expect(await tokens.refreshToken, isNull);

      await subscription.cancel();
    },
  );

  test(
    'gives up after one retry when the new token is also rejected',
    () async {
      await seedTokens();

      var refreshCalls = 0;
      var apiCalls = 0;

      final client = MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          return jsonResponse(refreshSuccess('access-new'));
        }
        apiCalls++;
        return jsonResponse(
          {'message': 'still unauthorized'},
          status: 401,
        );
      });

      final api = ApiService(
        client: client,
        tokenStorage: tokens,
      );

      await expectLater(
        api.get('/listings'),
        throwsA(isA<ApiException>()),
      );

      expect(refreshCalls, 1);
      expect(apiCalls, 2);
      // The session is kept; the server rejecting a fresh token is not
      // proof that the refresh token is dead.
      expect(await tokens.accessToken, 'access-new');
    },
  );

  test('does not try to refresh for login failures', () async {
    await seedTokens();

    var refreshCalls = 0;

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/refresh')) {
        refreshCalls++;
        return jsonResponse(refreshSuccess('access-new'));
      }
      return jsonResponse(
        {'message': 'Invalid credentials'},
        status: 401,
      );
    });

    final api = ApiService(
      client: client,
      tokenStorage: tokens,
    );

    await expectLater(
      api.post(
        '/auth/login',
        body: {'email': 'a@b.c', 'password': 'wrong'},
      ),
      throwsA(
        isA<ApiException>().having(
          (e) => e.statusCode,
          'statusCode',
          401,
        ),
      ),
    );

    expect(refreshCalls, 0);
  });

  test(
    'keeps the session when refresh fails with a network error',
    () async {
      await seedTokens();

      final client = MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          throw const SocketException('offline');
        }
        return jsonResponse(
          {'message': 'Authentication required'},
          status: 401,
        );
      });

      final api = ApiService(
        client: client,
        tokenStorage: tokens,
      );

      await expectLater(
        api.get('/listings'),
        throwsA(isA<ApiException>()),
      );

      expect(await tokens.accessToken, 'access-old');
      expect(await tokens.refreshToken, 'refresh-old');
    },
  );
}
