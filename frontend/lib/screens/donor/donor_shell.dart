import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/notification_provider.dart';
import '../../widgets/floating_nav_bar.dart';

class DonorShell extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;
  final String location;

  const DonorShell({
    super.key,
    required this.navigationShell,
    required this.location,
  });

  static const _rootLocations = {
    '/donor/home',
    '/donor/donations',
    '/donor/claims',
    '/donor/notifications',
    '/donor/profile',
  };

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

    final showNav = shouldShowFloatingNav(
      location: location,
      rootLocations: _rootLocations,
    );

    return Scaffold(
      backgroundColor: AppColors.mint,
      body: navigationShell,
      bottomNavigationBar: showNav
          ? FloatingNavBar(
              items: [
                const FloatingNavItem(
                  icon: Icons.storefront_outlined,
                  selectedIcon: Icons.storefront,
                  label: 'Listings',
                ),
                const FloatingNavItem(
                  icon: Icons.volunteer_activism_outlined,
                  selectedIcon: Icons.volunteer_activism,
                  label: 'Donations',
                ),
                const FloatingNavItem(
                  icon: Icons.inbox_outlined,
                  selectedIcon: Icons.inbox,
                  label: 'Claims',
                ),
                FloatingNavItem(
                  icon: Icons.notifications_outlined,
                  selectedIcon: Icons.notifications,
                  label: 'Alerts',
                  badgeCount: unreadCount,
                ),
                const FloatingNavItem(
                  icon: Icons.person_outline,
                  selectedIcon: Icons.person,
                  label: 'Profile',
                ),
              ],
              selectedIndex: navigationShell.currentIndex,
              onSelected: (index) =>
                  _onItemTapped(index, ref),
            )
          : null,
    );
  }
}
