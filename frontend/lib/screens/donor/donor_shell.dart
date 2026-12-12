import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/notification_provider.dart';

class DonorShell extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;

  const DonorShell({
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
      initialLocation: index == navigationShell.currentIndex,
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
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: AppColors.outline),
          ),
        ),
        child: NavigationBar(
          height: 68,
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          indicatorColor: AppColors.leafSoft,
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: (index) =>
              _onItemTapped(index, ref),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront),
              label: 'Listings',
            ),
            const NavigationDestination(
              icon: Icon(
                Icons.volunteer_activism_outlined,
              ),
              selectedIcon: Icon(
                Icons.volunteer_activism,
              ),
              label: 'Donations',
            ),
            const NavigationDestination(
              icon: Icon(Icons.inbox_outlined),
              selectedIcon: Icon(Icons.inbox),
              label: 'Claims',
            ),
            NavigationDestination(
              icon: Badge.count(
                count: unreadCount,
                isLabelVisible: unreadCount > 0,
                child: const Icon(
                  Icons.notifications_outlined,
                ),
              ),
              selectedIcon: Badge.count(
                count: unreadCount,
                isLabelVisible: unreadCount > 0,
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
    );
  }
}
