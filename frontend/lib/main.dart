import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'providers/auth_provider.dart';
import 'router.dart';
import 'screens/splash/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The app is designed for portrait phones.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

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
