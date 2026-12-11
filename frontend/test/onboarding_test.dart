import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:food_rescue_mobile/screens/auth/onboarding_screen.dart';

GoRouter _router() {
  return GoRouter(
    initialLocation: '/onboarding',
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (_, __) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (_, __) =>
            const Scaffold(body: Text('login-screen')),
      ),
      GoRoute(
        path: '/register',
        builder: (_, state) => Scaffold(
          body: Text(
            'register-screen '
            '${state.uri.queryParameters['role']}',
          ),
        ),
      ),
    ],
  );
}

void main() {
  testWidgets(
    'onboarding shows the welcome copy and both roles',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp.router(routerConfig: _router()),
      );

      expect(find.text('Welcome to Rescue'), findsOneWidget);
      expect(find.text('I am a Donor'), findsOneWidget);
      expect(find.text('I am an NGO'), findsOneWidget);

      final next = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Next'),
      );
      expect(next.onPressed, isNull);
    },
  );

  testWidgets(
    'selecting a role continues to registration with that role',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp.router(routerConfig: _router()),
      );

      await tester.tap(find.text('I am an NGO'));
      await tester.pump();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Next'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('register-screen NGO'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'back goes to the sign-in screen',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp.router(routerConfig: _router()),
      );

      await tester.tap(
        find.widgetWithText(TextButton, 'Back'),
      );
      await tester.pumpAndSettle();

      expect(find.text('login-screen'), findsOneWidget);
    },
  );
}
