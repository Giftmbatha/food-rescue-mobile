import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:food_rescue_mobile/providers/organization_setup_provider.dart'
    show OrganizationRole;
import 'package:food_rescue_mobile/screens/auth/login_screen.dart';
import 'package:food_rescue_mobile/screens/auth/register_screen.dart';

GoRouter _router(OrganizationRole role, {String start = '/register'}) {
  return GoRouter(
    initialLocation: start,
    routes: [
      GoRoute(
        path: '/login',
        builder: (_, __) => const LoginScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (_, __) =>
            const Scaffold(body: Text('onboarding-screen')),
      ),
      GoRoute(
        path: '/register',
        builder: (_, __) => RegisterScreen(role: role),
      ),
      GoRoute(
        path: '/donor/create-listing',
        builder: (_, __) => const Scaffold(body: Text('donor-home')),
      ),
      GoRoute(
        path: '/ngo/discover',
        builder: (_, __) => const Scaffold(body: Text('ngo-home')),
      ),
    ],
  );
}

Widget _app(GoRouter router) {
  return ProviderScope(
    child: MaterialApp.router(routerConfig: router),
  );
}

Future<void> _fillAccountStep(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const ValueKey('reg-email')),
    'rescuer@example.com',
  );
  await tester.enterText(
    find.byKey(const ValueKey('reg-password')),
    'Password1!',
  );
  await tester.enterText(
    find.byKey(const ValueKey('reg-confirm')),
    'Password1!',
  );

  await tester.ensureVisible(find.byKey(const ValueKey('reg-terms')));
  await tester.tap(find.byKey(const ValueKey('reg-terms')));
  await tester.pump();
}

void main() {
  testWidgets(
    'login screen shows the welcome copy and validates empty fields',
    (tester) async {
      await tester.pumpWidget(_app(_router(
        OrganizationRole.donor,
        start: '/login',
      )));

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Sign in to continue'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('login-submit')));
      await tester.pump();

      expect(find.text('Enter your email address'), findsOneWidget);
      expect(find.text('Enter your password'), findsOneWidget);
    },
  );

  testWidgets(
    'login screen links to onboarding for new users',
    (tester) async {
      await tester.pumpWidget(_app(_router(
        OrganizationRole.donor,
        start: '/login',
      )));

      await tester.ensureVisible(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();

      expect(find.text('onboarding-screen'), findsOneWidget);
    },
  );

  testWidgets(
    'donor registration requires the terms before step 2',
    (tester) async {
      await tester.pumpWidget(_app(_router(OrganizationRole.donor)));

      expect(find.text('Create your account'), findsOneWidget);
      expect(find.text('25% Complete'), findsOneWidget);

      await _fillAccountStep(tester);
      await tester.tap(find.byKey(const ValueKey('reg-next')));
      await tester.pumpAndSettle();

      expect(
        find.text('Tell us about your business'),
        findsOneWidget,
      );
      expect(find.text('50% Complete'), findsOneWidget);
    },
  );

  testWidgets(
    'donor registration blocks step 2 without accepting the terms',
    (tester) async {
      await tester.pumpWidget(_app(_router(OrganizationRole.donor)));

      await tester.enterText(
        find.byKey(const ValueKey('reg-email')),
        'rescuer@example.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('reg-password')),
        'Password1!',
      );
      await tester.enterText(
        find.byKey(const ValueKey('reg-confirm')),
        'Password1!',
      );

      await tester.tap(find.byKey(const ValueKey('reg-next')));
      await tester.pump();

      expect(
        find.text('Please accept the terms to continue.'),
        findsOneWidget,
      );
      expect(find.text('Create your account'), findsOneWidget);
    },
  );

  testWidgets(
    'NGO registration collects contact details before the organization',
    (tester) async {
      await tester.pumpWidget(_app(_router(OrganizationRole.ngo)));

      await _fillAccountStep(tester);
      await tester.tap(find.byKey(const ValueKey('reg-next')));
      await tester.pumpAndSettle();

      expect(find.text('Tell us about yourself'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('reg-full-name')),
        'Thandi Mokoena',
      );
      await tester.enterText(
        find.byKey(const ValueKey('reg-phone')),
        '+27 82 000 0000',
      );

      await tester.tap(find.byKey(const ValueKey('reg-next')));
      await tester.pumpAndSettle();

      expect(find.text('Your organization'), findsOneWidget);
      expect(find.text('75% Complete'), findsOneWidget);
      expect(find.textContaining('OTP'), findsNothing);
    },
  );
}
