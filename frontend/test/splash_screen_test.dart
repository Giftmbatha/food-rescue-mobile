import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/providers/auth_provider.dart';
import 'package:food_rescue_mobile/screens/splash/splash_screen.dart';

class _FakeAuth extends Auth {
  @override
  Future<AuthState> build() async => const AuthState(
        status: AuthStatus.unauthenticated,
      );
}

class _PendingAuth extends Auth {
  final Completer<AuthState> completer =
      Completer<AuthState>();

  @override
  Future<AuthState> build() => completer.future;
}

Widget _app({required Auth Function() auth}) {
  return ProviderScope(
    overrides: [authProvider.overrideWith(auth)],
    child: MaterialApp(
      home: Stack(
        children: const [
          Scaffold(body: Text('destination')),
          Positioned.fill(child: SplashScreen()),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets(
    'splash shows the brand, then reveals the app after the animation',
    (tester) async {
      await tester.pumpWidget(_app(auth: _FakeAuth.new));
      await tester.pump();

      expect(find.text('Food Rescue'), findsOneWidget);
      expect(find.text('reduce waste.'), findsOneWidget);
      expect(find.text('destination'), findsOneWidget);

      // Still covering the app mid-animation.
      await tester.pump(const Duration(milliseconds: 1000));
      expect(find.text('Food Rescue'), findsOneWidget);

      // Finish the entrance, run the fade, then remove the overlay.
      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump();

      expect(find.text('Food Rescue'), findsNothing);
      expect(find.text('destination'), findsOneWidget);
    },
  );

  testWidgets(
    'splash waits for the session check before fading out',
    (tester) async {
      final auth = _PendingAuth();

      await tester.pumpWidget(_app(auth: () => auth));
      await tester.pump();

      // Entrance animation is over but auth is still loading, so the
      // splash must stay on screen (no login flash).
      await tester.pump(const Duration(milliseconds: 2400));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Food Rescue'), findsOneWidget);

      auth.completer.complete(
        const AuthState(
          status: AuthStatus.unauthenticated,
        ),
      );
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump();

      expect(find.text('Food Rescue'), findsNothing);
      expect(find.text('destination'), findsOneWidget);
    },
  );
}
