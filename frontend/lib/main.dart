import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'providers/auth_provider.dart';
import 'providers/connectivity_provider.dart';
import 'providers/outbox_provider.dart';
import 'providers/push_notification_provider.dart';
import 'providers/sync_repository_provider.dart';
import 'router.dart';
import 'screens/splash/splash_screen.dart';
import 'services/push_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The app is designed for portrait phones.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  // Firebase push setup is Android-only for now; failures are logged and the
  // app still starts without push.
  await PushNotificationService.initializeFirebase();

  runApp(
    const ProviderScope(
      child: FoodRescueApp(),
    ),
  );
}

class FoodRescueApp extends ConsumerStatefulWidget {
  const FoodRescueApp({super.key});

  @override
  ConsumerState<FoodRescueApp> createState() => _FoodRescueAppState();
}

class _FoodRescueAppState extends ConsumerState<FoodRescueApp>
    with WidgetsBindingObserver {
  StreamSubscription<bool>? _connectivitySubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // If auth is already resolved when this widget mounts, sync push state.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Instantiate the coordinator early so connectivity-restored events
      // drain the outbox even before the next sign-in/resume.
      ref.read(syncCoordinatorProvider);
      _syncPushForAuth(ref.read(authProvider));

      // Reconnecting while the app is in the foreground refreshes the read
      // cache as well as draining the outbox (handled by the coordinator).
      _connectivitySubscription =
          ref.read(connectivityServiceProvider).onConnectivityChanged.listen(
        (online) {
          if (!online || !mounted) return;
          if (ref.read(isAuthenticatedProvider)) {
            unawaited(ref.read(syncCoordinatorProvider).sync(force: true));
            unawaited(ref.read(syncRepositoryProvider).refreshCache());
          }
        },
        onError: (_) {},
      );
    });
  }

  void _syncPushForAuth(AsyncValue<AuthState> authAsync) {
    final auth = authAsync.value;
    if (auth == null) {
      return;
    }

    final push = ref.read(pushNotificationServiceProvider);
    if (auth.isAuthenticated && auth.user != null) {
      unawaited(push.onSignedIn(role: auth.user!.role));
      // Drain offline writes queued by this user before refreshing the
      // snapshot so optimistic rows are not replaced prematurely.
      unawaited(ref.read(syncCoordinatorProvider).sync(force: true));
      // Best-effort full snapshot refresh so the read cache is ready offline.
      unawaited(ref.read(syncRepositoryProvider).refreshCache());
    } else if (auth.status == AuthStatus.unauthenticated) {
      push.onSignedOut();
    }
  }

  @override
  void dispose() {
    unawaited(_connectivitySubscription?.cancel());
    _connectivitySubscription = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(
    AppLifecycleState state,
  ) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      // Re-validate the session (and refresh the access token) when the app
      // comes back from the background.
      ref.read(authProvider.notifier).refreshSessionOnResume();

      if (ref.read(isAuthenticatedProvider)) {
        // Resume is a sync trigger: retry pending/backed-off writes, then
        // refresh the read cache.
        unawaited(ref.read(syncCoordinatorProvider).sync(force: true));
        unawaited(ref.read(syncRepositoryProvider).refreshCache());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    ref.read(pushNotificationServiceProvider).attachRouter(router);

    ref.listen<AsyncValue<AuthState>>(
      authProvider,
      (_, next) => _syncPushForAuth(next),
    );

    return MaterialApp.router(
      title: 'Food Rescue',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: buildAppTheme(),
      builder: (context, child) {
        // The splash sits above the router so session restoration happens
        // behind it and the login screen never flashes first.
        return Stack(
          fit: StackFit.expand,
          children: [
            if (child != null) child,
            const Positioned.fill(
              child: SplashScreen(),
            ),
          ],
        );
      },
    );
  }
}
