import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'models/listing_model.dart';
import 'models/claim_model.dart';

import 'providers/auth_provider.dart';
import 'providers/organization_setup_provider.dart';
import 'providers/registration_provider.dart';

import 'screens/auth/onboarding_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/forgot_password_screen.dart';
import 'screens/auth/register_screen.dart';
import 'screens/auth/organization_setup_screen.dart';

import 'screens/donor/donor_home_screen.dart';
import 'screens/donor/donor_shell.dart';
import 'screens/donor/my_donations_screen.dart';
import 'screens/donor/profile_screen.dart';
import 'screens/donor/edit_profile_screen.dart';
import 'screens/donor/create_listing_screen.dart';
import 'screens/donor/incoming_claims_screen.dart';
import 'screens/donor/incoming_claim_details_screen.dart';
import 'screens/donor/sync_queue_screen.dart';

import 'screens/ngo/discover_screen.dart';
import 'screens/ngo/nearby_map_screen.dart';
import 'screens/ngo/ngo_shell.dart';
import 'screens/ngo/my_claims_screen.dart';
import 'screens/ngo/profile_screen.dart';
import 'screens/ngo/edit_profile_screen.dart';
import 'screens/ngo/listing_details_screen.dart';
import 'screens/ngo/claim_food_screen.dart';
import 'screens/ngo/claim_details_screen.dart';
import 'screens/ngo/sync_queue_screen.dart';

import 'screens/notifications/notification_center_screen.dart';

OrganizationRole _registrationRole(GoRouterState state) {
  final query =
      state.uri.queryParameters['role']?.toUpperCase();

  if (query == 'NGO') {
    return OrganizationRole.ngo;
  }

  if (query == 'DONOR') {
    return OrganizationRole.donor;
  }

  final extra = state.extra;

  if (extra is OrganizationRole) {
    return extra;
  }

  return OrganizationRole.donor;
}

final routerProvider = Provider<GoRouter>((ref) {
  // Keep one router instance for the life of the app and refresh its
  // redirects when auth/registration changes. Recreating the router used to
  // reset the navigation stack mid-registration.
  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);

  ref.listen(authProvider, (_, __) => refresh.value++);
  ref.listen(
    registrationCompletedProvider,
    (_, __) => refresh.value++,
  );

  final router = GoRouter(
    initialLocation: '/onboarding',
    refreshListenable: refresh,

    redirect: (context, state) {
      final authAsync = ref.read(authProvider);
      final auth = authAsync.value;

      if (authAsync.isLoading || auth == null) {
        return null;
      }

      final location = state.matchedLocation;

      final isPublicRoute =
          location == '/onboarding' ||
              location == '/login' ||
              location == '/forgot-password' ||
              location == '/register' ||
              location == '/organization-setup';

      // The success screen is shown on /register after the profile is saved.
      if (ref.read(registrationCompletedProvider) &&
          location == '/register') {
        return null;
      }

      if (auth.needsOrganizationSetup) {
        if (location == '/register' ||
            location == '/organization-setup') {
          return null;
        }

        return '/organization-setup';
      }

      if (auth.isAuthenticated) {
        if (isPublicRoute) {
          return auth.user?.role == 'DONOR'
              ? '/donor/home'
              : '/ngo/discover';
        }

        return null;
      }

      if (isPublicRoute) {
        return null;
      }

      return '/login';
    },

    routes: [
      // ----------------------------------------------------------
      // ONBOARDING AND AUTHENTICATION
      // ----------------------------------------------------------

      GoRoute(
        path: '/onboarding',
        builder: (_, __) => const OnboardingScreen(),
      ),

      GoRoute(
        path: '/login',
        builder: (_, __) => const LoginScreen(),
      ),

      GoRoute(
        path: '/forgot-password',
        builder: (_, state) => ForgotPasswordScreen(
          initialEmail: state.extra is String ? state.extra as String : null,
        ),
      ),

      GoRoute(
        path: '/register',
        builder: (_, state) => RegisterScreen(
          role: _registrationRole(state),
        ),
      ),

      GoRoute(
        path: '/organization-setup',
        builder: (context, state) {
          final role = state.extra as OrganizationRole?;

          final userRole = ref.read(userRoleProvider);

          final resolvedRole = role ??
              (userRole == 'DONOR'
                  ? OrganizationRole.donor
                  : OrganizationRole.ngo);

          return OrganizationSetupScreen(
            role: resolvedRole,
          );
        },
      ),

      // ----------------------------------------------------------
      // DONOR APPLICATION
      // ----------------------------------------------------------

      StatefulShellRoute.indexedStack(
        builder: (
          context,
          state,
          navigationShell,
        ) {
          return DonorShell(
            navigationShell: navigationShell,
            location: state.uri.path,
          );
        },
        branches: [
          // ------------------------------------------------------
          // DONOR HOME
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/home',
                builder: (_, __) => const DonorHomeScreen(),
              ),
            ],
          ),

          // ------------------------------------------------------
          // DONOR DONATIONS
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/donations',
                builder: (_, __) => const MyDonationsScreen(),
              ),
            ],
          ),

          // ------------------------------------------------------
          // DONOR CLAIMS
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/claims',
                builder: (_, __) =>
                    const IncomingClaimsScreen(),
              ),
            ],
          ),

          // ------------------------------------------------------
          // DONOR NOTIFICATIONS
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/notifications',
                builder: (_, __) =>
                    const NotificationCenterScreen(),
              ),
            ],
          ),

          // ------------------------------------------------------
          // DONOR PROFILE
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/donor/profile',
                builder: (_, __) => const ProfileScreen(),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (_, __) =>
                        const EditProfileScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),

      // ----------------------------------------------------------
      // CREATE DONATION
      // ----------------------------------------------------------

      GoRoute(
        path: '/donor/create-listing',
        builder: (_, __) =>
            const CreateListingScreen(),
      ),

      GoRoute(
        path: '/donor/edit-listing',
        builder: (_, state) {
          final listing = state.extra as ListingModel;

          return CreateListingScreen(
            listing: listing,
          );
        },
      ),

      GoRoute(
        path: '/donor/sync',
        builder: (_, __) =>
            const DonorSyncQueueScreen(),
      ),

      GoRoute(
        path: '/donor/claim/:id',
        builder: (_, state) {
          final claim = state.extra as ClaimModel;

          return IncomingClaimDetailsScreen(
            claim: claim,
          );
        },
      ),

      // ----------------------------------------------------------
      // NGO APPLICATION
      // ----------------------------------------------------------

      StatefulShellRoute.indexedStack(
        builder: (
          context,
          state,
          navigationShell,
        ) {
          return NgoShell(
            navigationShell: navigationShell,
            location: state.uri.path,
          );
        },
        branches: [
          // ------------------------------------------------------
          // NGO DISCOVER
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/ngo/discover',
                builder: (_, __) => const DiscoverScreen(),
                routes: [
                  GoRoute(
                    path: 'listing/:id',
                    builder: (_, state) {
                      final listing =
                          state.extra as ListingModel;

                      return ListingDetailsScreen(
                        listing: listing,
                      );
                    },
                    routes: [
                      GoRoute(
                        path: 'claim',
                        builder: (_, state) {
                          final listing =
                              state.extra as ListingModel;

                          return ClaimFoodScreen(
                            listing: listing,
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),

          // ------------------------------------------------------
          // NGO MY CLAIMS
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/ngo/claims',
                builder: (_, __) => const MyClaimsScreen(),
              ),
            ],
          ),

          // ------------------------------------------------------
          // NGO NOTIFICATIONS
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/ngo/notifications',
                builder: (_, __) =>
                    const NotificationCenterScreen(),
              ),
            ],
          ),

          // ------------------------------------------------------
          // NGO PROFILE
          // ------------------------------------------------------

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/ngo/profile',
                builder: (_, __) =>
                    const NgoProfileScreen(),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (_, __) =>
                        const NgoEditProfileScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),

      // ------------------------------------------------------
      // NGO NEARBY MAP
      // ------------------------------------------------------

      GoRoute(
        path: '/ngo/map',
        builder: (_, __) => const NearbyMapScreen(),
      ),

      // ------------------------------------------------------
      // NGO OFFLINE SYNC QUEUE
      // ------------------------------------------------------

      GoRoute(
        path: '/ngo/sync',
        builder: (_, __) => const SyncQueueScreen(),
      ),

      // ------------------------------------------------------
      // NGO CLAIM DETAILS
      // ------------------------------------------------------

      GoRoute(
        path: '/ngo/claim/:id',
        builder: (_, state) {
          final claim = state.extra as ClaimModel;

          return ClaimDetailsScreen(
            claim: claim,
          );
        },
      ),
    ],
  );

  ref.onDispose(router.dispose);

  return router;
});
