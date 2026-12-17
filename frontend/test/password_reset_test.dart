import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/errors/app_exception.dart';
import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/repositories/auth_repository.dart';
import 'package:food_rescue_mobile/screens/auth/forgot_password_screen.dart';
import 'package:food_rescue_mobile/services/api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;
  late TokenStorage tokens;

  setUp(() {
    ApiService.resetRefreshState();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    tokens = TokenStorage();
    requests = [];
  });

  http.Response jsonResponse(Object body, {int status = 200}) {
    return http.Response(
      jsonEncode(body),
      status,
      headers: const {'content-type': 'application/json'},
    );
  }

  AuthRepository repositoryWith(
    Future<http.Response> Function(http.Request request) handler,
  ) {
    return AuthRepository(
      ApiService(
        client: MockClient((request) async {
          requests.add(request);
          return handler(request);
        }),
        tokenStorage: tokens,
      ),
    );
  }

  // ---------------------------------------------------------------
  // Repository
  // ---------------------------------------------------------------

  group('AuthRepository password reset', () {
    test('requestPasswordReset posts the trimmed email', () async {
      final repo = repositoryWith(
        (_) async => jsonResponse(
          {'status': 202, 'message': 'ok'},
          status: 202,
        ),
      );

      await repo.requestPasswordReset('  donor@example.com  ');

      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(
        requests.single.url.path,
        endsWith('/auth/password-reset/request'),
      );
      expect(
        jsonDecode(requests.single.body),
        {'email': 'donor@example.com'},
      );
    });

    test('confirmPasswordReset posts email, code and new password', () async {
      final repo = repositoryWith(
        (_) async => http.Response('', 204),
      );

      await repo.confirmPasswordReset(
        email: 'donor@example.com',
        code: ' 482913 ',
        newPassword: 'new-password-123',
      );

      expect(requests, hasLength(1));
      expect(
        requests.single.url.path,
        endsWith('/auth/password-reset/confirm'),
      );
      expect(
        jsonDecode(requests.single.body),
        {
          'email': 'donor@example.com',
          'code': '482913',
          'newPassword': 'new-password-123',
        },
      );
    });

    test('invalid code surfaces the server message and status', () async {
      final repo = repositoryWith(
        (_) async => jsonResponse(
          {
            'status': 400,
            'message': 'That code is invalid or has expired',
          },
          status: 400,
        ),
      );

      await expectLater(
        repo.confirmPasswordReset(
          email: 'donor@example.com',
          code: '000000',
          newPassword: 'new-password-123',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having(
                (e) => e.message,
                'message',
                'That code is invalid or has expired',
              ),
        ),
      );
    });
  });

  // ---------------------------------------------------------------
  // Screen
  // ---------------------------------------------------------------

  GoRouter buildRouter({String? initialEmail}) {
    return GoRouter(
      initialLocation: '/forgot-password',
      routes: [
        GoRoute(
          path: '/forgot-password',
          builder: (_, __) => ForgotPasswordScreen(
            initialEmail: initialEmail,
            repository: repositoryWith(
              (request) async {
                if (request.url.path.endsWith('/request')) {
                  return jsonResponse(
                    {'status': 202, 'message': 'ok'},
                    status: 202,
                  );
                }
                return http.Response('', 204);
              },
            ),
          ),
        ),
        GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(
            body: Center(child: Text('login-screen')),
          ),
        ),
      ],
    );
  }

  Future<void> enterCode(WidgetTester tester, String code) async {
    await tester.enterText(
      find.byKey(const ValueKey('reset-code')),
      code,
    );
    await tester.pump();
  }

  Future<void> tapResetSubmit(WidgetTester tester) async {
    final submit = find.byKey(const ValueKey('reset-submit'));
    await tester.ensureVisible(submit);
    await tester.pump();
    await tester.tap(submit);
  }

  testWidgets('email step validates before calling the API', (tester) async {
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: buildRouter(),
    ));

    expect(find.text('Forgot password?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reset-send-code')));
    await tester.pump();

    expect(find.text('Enter your email address'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets('valid email advances to the code step', (tester) async {
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: buildRouter(initialEmail: 'donor@example.com'),
    ));

    await tester.tap(find.byKey(const ValueKey('reset-send-code')));
    await tester.pumpAndSettle();

    expect(find.text('Check your email'), findsOneWidget);
    expect(find.byKey(const ValueKey('reset-code')), findsOneWidget);
    expect(requests, hasLength(1));
    expect(
      requests.single.url.path,
      endsWith('/auth/password-reset/request'),
    );
  });

  testWidgets('code step validates code and matching passwords', (tester) async {
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: buildRouter(initialEmail: 'donor@example.com'),
    ));

    await tester.tap(find.byKey(const ValueKey('reset-send-code')));
    await tester.pumpAndSettle();

    // Too-short code and mismatched passwords.
    await enterCode(tester, '123');
    await tester.enterText(
      find.byKey(const ValueKey('reset-password')),
      'new-password-123',
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-confirm')),
      'different-password',
    );
    await tapResetSubmit(tester);
    await tester.pump();

    expect(
      find.text('Enter the 6-digit code from your email'),
      findsOneWidget,
    );
    expect(find.text('Passwords do not match'), findsOneWidget);
    expect(requests, hasLength(1)); // only the request-code call
  });

  testWidgets('valid code and password confirm the reset and leave the screen',
      (tester) async {
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: buildRouter(initialEmail: 'donor@example.com'),
    ));

    await tester.tap(find.byKey(const ValueKey('reset-send-code')));
    await tester.pumpAndSettle();

    await enterCode(tester, '482913');
    await tester.enterText(
      find.byKey(const ValueKey('reset-password')),
      'new-password-123',
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-confirm')),
      'new-password-123',
    );
    await tapResetSubmit(tester);
    await tester.pumpAndSettle();

    expect(requests, hasLength(2));
    expect(
      requests.last.url.path,
      endsWith('/auth/password-reset/confirm'),
    );
    expect(
      jsonDecode(requests.last.body),
      {
        'email': 'donor@example.com',
        'code': '482913',
        'newPassword': 'new-password-123',
      },
    );
    expect(find.text('login-screen'), findsOneWidget);
  });

  testWidgets('server rejection keeps the form and shows the message',
      (tester) async {
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: '/forgot-password',
        routes: [
          GoRoute(
            path: '/forgot-password',
            builder: (_, __) => ForgotPasswordScreen(
              initialEmail: 'donor@example.com',
              repository: repositoryWith((request) async {
                if (request.url.path.endsWith('/request')) {
                  return jsonResponse(
                    {'status': 202, 'message': 'ok'},
                    status: 202,
                  );
                }
                return jsonResponse(
                  {
                    'status': 400,
                    'message': 'That code is invalid or has expired',
                  },
                  status: 400,
                );
              }),
            ),
          ),
          GoRoute(
            path: '/login',
            builder: (_, __) => const Scaffold(
              body: Center(child: Text('login-screen')),
            ),
          ),
        ],
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('reset-send-code')));
    await tester.pumpAndSettle();

    await enterCode(tester, '000000');
    await tester.enterText(
      find.byKey(const ValueKey('reset-password')),
      'new-password-123',
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-confirm')),
      'new-password-123',
    );
    await tapResetSubmit(tester);
    await tester.pumpAndSettle();

    expect(find.text('Check your email'), findsOneWidget);
    expect(
      find.text('That code is invalid or has expired'),
      findsOneWidget,
    );
  });
}
