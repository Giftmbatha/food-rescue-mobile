import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/listing_model.dart';
import '../../providers/listing_provider.dart';
import '../../providers/profile_provider.dart';

/// A donation can only be changed while it is still open. Completed and
/// expired listings stay in history as a record of what was rescued.
bool canManageListing(ListingModel listing) {
  final manageableStatus =
      listing.status == 'AVAILABLE' || listing.status == 'CLAIMED';

  return manageableStatus && listing.expiryDate.isAfter(DateTime.now());
}

void _invalidateDonorListings(WidgetRef ref) {
  ref.invalidate(myListingsProvider);
  ref.invalidate(listingsProvider);
  ref.invalidate(donorStatsProvider);
}

/// Opens the listing wizard in edit mode and refreshes the donor screens when
/// the change is saved.
Future<void> openEditListing(
  BuildContext context,
  WidgetRef ref,
  ListingModel listing,
) async {
  if (!canManageListing(listing)) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Completed or expired donations cannot be edited.'),
      ),
    );

    return;
  }

  final saved = await context.push<bool>(
    '/donor/edit-listing',
    extra: listing,
  );

  if (saved == true) {
    _invalidateDonorListings(ref);
  }
}

/// Confirms and soft-deletes a donation. The backend marks it EXPIRED so the
/// record stays available to any NGO that already claimed it.
Future<void> confirmDeleteListing(
  BuildContext context,
  WidgetRef ref,
  ListingModel listing,
) async {
  if (!canManageListing(listing)) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Completed or expired donations cannot be deleted.'),
      ),
    );

    return;
  }

  final messenger = ScaffoldMessenger.of(context);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        icon: Container(
          width: 52,
          height: 52,
          decoration: const BoxDecoration(
            color: AppColors.dangerSoft,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.delete_outline_rounded,
            color: AppColors.danger,
          ),
        ),
        title: const Text(
          'Delete donation?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: AppColors.ink,
          ),
        ),
        content: Text(
          '"${listing.title}" will be removed from the listings NGOs can '
          'claim. Existing claims are kept for reference.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: AppColors.muted,
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      );
    },
  );

  if (confirmed != true) {
    return;
  }

  try {
    await ref
        .read(listingRepositoryProvider)
        .deleteListing(listing.id);

    _invalidateDonorListings(ref);

    messenger.showSnackBar(
      const SnackBar(
        content: Text('Donation deleted.'),
      ),
    );
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          error
              .toString()
              .replaceFirst('Exception: ', '')
              .replaceFirst('ApiException: ', ''),
        ),
      ),
    );
  }
}
