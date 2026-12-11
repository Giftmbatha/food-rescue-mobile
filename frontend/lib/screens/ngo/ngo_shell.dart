import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/notification_provider.dart';

class NgoShell extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;

  const NgoShell({
    super.key,
    required this.navigationShell,
  });

  void _onItemTapped(
    int index,
    WidgetRef ref,
  ) {
    // Keep the badge fresh without a push channel: re-fetch the unread
    // count whenever the user moves around the app.
    ref.invalidate(unreadNotificationCountProvider);

    navigationShell.goBranch(
      index,
      initialLocation:
          index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
  ) {
    final unreadCount = ref
            .watch(unreadNotificationCountProvider)
            .value ??
        0;

    return Scaffold(
      backgroundColor: AppColors.mint,
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(color: AppColors.outline),
          ),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            indicatorColor: Colors.transparent,
            elevation: 0,
            height: 66,
            labelTextStyle:
                WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(
                WidgetState.selected,
              );

              return TextStyle(
                fontSize: 11,
                fontWeight: selected
                    ? FontWeight.w700
                    : FontWeight.w500,
                color: selected
                    ? AppColors.brandGreen
                    : AppColors.muted,
              );
            }),
            iconTheme:
                WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(
                WidgetState.selected,
              );

              return IconThemeData(
                size: 24,
                color: selected
                    ? AppColors.brandGreen
                    : AppColors.muted,
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: navigationShell.currentIndex,
            onDestinationSelected: (index) =>
                _onItemTapped(index, ref),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore),
                label: 'Discover',
              ),
              const NavigationDestination(
                icon: Icon(Icons.assignment_outlined),
                selectedIcon: Icon(Icons.assignment),
                label: 'Claims',
              ),
              NavigationDestination(
                icon: Badge.count(
                  count: unreadCount,
                  isLabelVisible: unreadCount > 0,
                  backgroundColor: AppColors.brandGreen,
                  child: const Icon(
                    Icons.notifications_outlined,
                  ),
                ),
                selectedIcon: Badge.count(
                  count: unreadCount,
                  isLabelVisible: unreadCount > 0,
                  backgroundColor: AppColors.brandGreen,
                  child: const Icon(
                    Icons.notifications,
                  ),
                ),
                label: 'Alerts',
              ),
              const NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: 'Profile',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
