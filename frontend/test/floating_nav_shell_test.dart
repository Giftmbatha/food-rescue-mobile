import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:food_rescue_mobile/core/theme/app_theme.dart';
import 'package:food_rescue_mobile/models/notification_model.dart';
import 'package:food_rescue_mobile/providers/notification_provider.dart';
import 'package:food_rescue_mobile/repositories/notification_repository.dart';
import 'package:food_rescue_mobile/screens/donor/donor_shell.dart';

class _EmptyNotificationRepository implements NotificationRepository {
  @override
  Future<List<NotificationModel>> getNotifications() async => [];

  @override
  Future<int> getUnreadCount() async => 0;

  @override
  Future<void> markAsRead(String id) async {}

  @override
  Future<void> markAllAsRead() async {}

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  }) async {}

  @override
  Future<void> unregisterDeviceToken(String token) async {}
}

GoRouter _router() {
  return GoRouter(
    initialLocation: '/donor/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return DonorShell(
            navigationShell: navigationShell,
            location: state.uri.path,
          );
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/home',
                builder: (_, __) => const Scaffold(body: Text('Home page')),
                routes: [
                  GoRoute(
                    path: 'detail',
                    builder: (_, __) => const Scaffold(
                      body: Text('Home detail'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/donations',
                builder: (_, __) =>
                    const Scaffold(body: Text('Donations page')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/claims',
                builder: (_, __) => const Scaffold(body: Text('Claims page')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/notifications',
                builder: (_, __) => const Scaffold(body: Text('Alerts page')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/profile',
                builder: (_, __) => const Scaffold(body: Text('Profile page')),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

Widget _app(GoRouter router) {
  return ProviderScope(
    overrides: [
      notificationRepositoryProvider.overrideWithValue(
        _EmptyNotificationRepository(),
      ),
    ],
    child: MaterialApp.router(
      theme: buildAppTheme(),
      routerConfig: router,
    ),
  );
}

void main() {
  testWidgets('shows the floating bar on tab roots and switches branches',
      (tester) async {
    final router = _router();

    await tester.pumpWidget(_app(router));
    await tester.pumpAndSettle();

    expect(find.text('Home page'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('floating-nav-item-1')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('floating-nav-item-1')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Donations page'), findsOneWidget);
    expect(router.state.uri.path, '/donor/donations');
  });

  testWidgets('hides the floating bar on nested screens', (tester) async {
    final router = _router();

    await tester.pumpWidget(_app(router));
    await tester.pumpAndSettle();

    router.go('/donor/home/detail');
    await tester.pumpAndSettle();

    expect(find.text('Home detail'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('floating-nav-item-0')),
      findsNothing,
    );
  });
}
