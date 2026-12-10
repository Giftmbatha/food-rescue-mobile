import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/claim_provider.dart';
import '../providers/listing_provider.dart';
import '../providers/ngo_provider.dart';
import '../providers/notification_provider.dart';
import '../providers/profile_provider.dart';

/// Shared "Log out" action for the donor and NGO profile screens.
///
/// Asks for confirmation, clears the session, drops cached per-user data
/// and lets the router redirect to the login screen.
class LogoutButton extends ConsumerStatefulWidget {
  const LogoutButton({super.key});

  @override
  ConsumerState<LogoutButton> createState() =>
      _LogoutButtonState();
}

class _LogoutButtonState extends ConsumerState<LogoutButton> {
  bool _busy = false;

  Future<void> _confirmAndLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Log out?'),
          content: const Text(
            'You will need to sign in again to use Food Rescue.',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor:
                    Theme.of(context).colorScheme.error,
              ),
              onPressed: () =>
                  Navigator.of(dialogContext).pop(true),
              child: const Text('Log out'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _busy = true;
    });

    try {
      await ref.read(authProvider.notifier).logout();
      _clearCachedUserData();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  /// Cached profiles, claims and notifications belong to the user who is
  /// leaving, so they must not be visible to the next account.
  void _clearCachedUserData() {
    ref.invalidate(donorProfileProvider);
    ref.invalidate(donorStatsProvider);
    ref.invalidate(ngoProvider);
    ref.invalidate(listingsProvider);
    ref.invalidate(nearbyListingsProvider);
    ref.invalidate(claimProvider);
    ref.invalidate(notificationsProvider);
    ref.invalidate(unreadNotificationCountProvider);
  }

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;

    return SizedBox(
      height: 50,
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _busy ? null : _confirmAndLogout,
        icon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
            : const Icon(Icons.logout),
        label: Text(
          _busy ? 'Logging out...' : 'Log Out',
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: errorColor,
          side: BorderSide(
            color: errorColor.withValues(alpha: 0.5),
          ),
        ),
      ),
    );
  }
}
