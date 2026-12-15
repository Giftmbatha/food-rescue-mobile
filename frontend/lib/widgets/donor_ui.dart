import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Shared branding pieces used by the donor screens.
///
/// The donor panels use the same white-card / mint-background language as the
/// NGO side, so the generic pieces live in `ngo_ui.dart`. Only the
/// listing-status vocabulary is donor specific.

String formatListingStatus(String status) {
  switch (status.toUpperCase()) {
    case 'AVAILABLE':
      return 'Active';
    case 'CLAIMED':
      return 'Pickup pending';
    case 'COMPLETED':
      return 'Completed';
    case 'EXPIRED':
      return 'Expired';
    default:
      return status
          .replaceAll('_', ' ')
          .split(' ')
          .where((word) => word.isNotEmpty)
          .map(
            (word) =>
                word[0].toUpperCase() +
                word.substring(1).toLowerCase(),
          )
          .join(' ');
  }
}

Color listingStatusColor(String status) {
  switch (status.toUpperCase()) {
    case 'AVAILABLE':
      return AppColors.brandGreen;
    case 'CLAIMED':
      return AppColors.brandGreen;
    case 'COMPLETED':
      return AppColors.brandGreen;
    case 'EXPIRED':
      return AppColors.danger;
    default:
      return AppColors.muted;
  }
}

Color listingStatusBackground(String status) {
  switch (status.toUpperCase()) {
    case 'AVAILABLE':
      return AppColors.leafSoft;
    case 'CLAIMED':
      return AppColors.leafSoft;
    case 'COMPLETED':
      return AppColors.mint;
    case 'EXPIRED':
      return AppColors.dangerSoft;
    default:
      return AppColors.mist;
  }
}

class ListingStatusBadge extends StatelessWidget {
  const ListingStatusBadge({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: listingStatusBackground(status),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        formatListingStatus(status),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: listingStatusColor(status),
        ),
      ),
    );
  }
}

/// Amber pill that shows how many NGOs have claimed a listing.
class ClaimsCountPill extends StatelessWidget {
  const ClaimsCountPill({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.gold.withValues(alpha: 0.4),
        ),
      ),
      child: Text(
        count == 1 ? '1 claim' : '$count claims',
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: AppColors.amber,
        ),
      ),
    );
  }
}
