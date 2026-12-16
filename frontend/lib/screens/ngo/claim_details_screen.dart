import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../models/claim_model.dart';
import '../../providers/claim_provider.dart';
import '../../widgets/claim_rating_card.dart';
import '../../widgets/ngo_ui.dart';
import '../../widgets/pickup_location_card.dart';

class ClaimDetailsScreen extends ConsumerStatefulWidget {
  final ClaimModel claim;

  const ClaimDetailsScreen({
    super.key,
    required this.claim,
  });

  @override
  ConsumerState<ClaimDetailsScreen> createState() =>
      _ClaimDetailsScreenState();
}

class _ClaimDetailsScreenState
    extends ConsumerState<ClaimDetailsScreen> {
  Future<void> _cancelClaim() async {
    final claimId = widget.claim.id;

    if (claimId == null || claimId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid claim ID.'),
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Cancel Claim'),
          content: const Text(
            'Are you sure you want to cancel this claim?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep Claim'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
              ),
              child: const Text('Cancel Claim'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    final success = await ref
        .read(claimProvider.notifier)
        .cancelClaim(claimId);

    if (!mounted) return;

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Claim cancelled successfully.'),
        ),
      );

      Navigator.pop(context);
    } else {
      final error = ref.read(claimProvider).error;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error ?? 'Failed to cancel claim.',
          ),
        ),
      );
    }
  }

  Future<void> _completeClaim() async {
    final claimId = widget.claim.id;

    if (claimId == null || claimId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid claim ID.'),
        ),
      );
      return;
    }

    final success = await ref
        .read(claimProvider.notifier)
        .completeClaim(claimId);

    if (!mounted) return;

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pickup marked as completed.',
          ),
        ),
      );

      Navigator.pop(context);
    } else {
      final error = ref.read(claimProvider).error;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error ?? 'Failed to complete pickup.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final claim = widget.claim;
    final state = ref.watch(claimProvider);

    final status = claim.status.toUpperCase();

    final canCancel = status == 'PENDING';
    final canComplete = status == 'APPROVED';

    return Scaffold(
      backgroundColor: AppColors.mint,
      appBar: AppBar(
        title: const Text('Claim Details'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          _buildHeader(claim),
          const SizedBox(height: 16),
          NgoSectionCard(
            title: 'Claim Information',
            children: [
              NgoInfoRow(
                icon: Icons.fastfood_outlined,
                label: 'Food',
                value:
                    claim.listingTitle ?? 'Food Listing',
              ),
              NgoInfoRow(
                icon: Icons.business_outlined,
                label: 'Organization',
                value: claim.ngoOrgName ?? 'Organization',
              ),
              NgoInfoRow(
                icon: Icons.calendar_month_outlined,
                label: 'Pickup',
                value: _formatDateTime(
                  claim.proposedPickupTime,
                ),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
          const SizedBox(height: 16),
          PickupLocationCard(
            address: claim.pickupAddress ?? '',
            latitude: claim.pickupLatitude,
            longitude: claim.pickupLongitude,
          ),
          const SizedBox(height: 16),
          NgoSectionCard(
            title: 'Your Message',
            children: [
              Text(
                claim.message?.isNotEmpty == true
                    ? claim.message!
                    : 'No message provided.',
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
          if (claim.donorResponse != null &&
              claim.donorResponse!.isNotEmpty) ...[
            const SizedBox(height: 16),
            NgoSectionCard(
              title: 'Donor Response',
              children: [
                Text(
                  claim.donorResponse!,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.55,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ],
          if (claim.completedAt != null) ...[
            const SizedBox(height: 16),
            NgoSectionCard(
              title: 'Completed',
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.task_alt_rounded,
                      size: 18,
                      color: AppColors.brandGreen,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatDateTime(claim.completedAt),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
          if (status == 'COMPLETED') ...[
            const SizedBox(height: 16),
            ClaimRatingCard(claim: claim),
          ],
        ],
      ),
      bottomNavigationBar: canCancel || canComplete
          ? _buildActions(
              state,
              canCancel: canCancel,
              canComplete: canComplete,
            )
          : null,
    );
  }

  Widget _buildHeader(ClaimModel claim) {
    final color = claimStatusColor(claim.status);

    return NgoSectionCard(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: claimStatusBackground(claim.status),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                claimStatusIcon(claim.status),
                size: 28,
                color: color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    claim.listingTitle ?? 'Food Listing',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                      letterSpacing: -0.4,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    claim.ngoOrgName ?? 'Organization',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: ClaimStatusBadge(
            status: claim.status,
            large: true,
          ),
        ),
      ],
    );
  }

  Widget _buildActions(
    ClaimState state, {
    required bool canCancel,
    required bool canComplete,
  }) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.outline),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 52,
          child: canCancel
              ? OutlinedButton(
                  onPressed: state.isSubmitting
                      ? null
                      : _cancelClaim,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: const BorderSide(
                      color: AppColors.danger,
                    ),
                  ),
                  child: const Text('Cancel Claim'),
                )
              : FilledButton.icon(
                  onPressed: state.isSubmitting
                      ? null
                      : _completeClaim,
                  icon: state.isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(
                          Icons.task_alt_rounded,
                          size: 19,
                        ),
                  label: Text(
                    state.isSubmitting
                        ? 'Completing...'
                        : 'Mark Pickup as Completed',
                  ),
                ),
        ),
      ),
    );
  }

  String _formatDateTime(DateTime? dateTime) {
    if (dateTime == null) {
      return 'Not specified';
    }

    final date =
        '${dateTime.day.toString().padLeft(2, '0')}/'
        '${dateTime.month.toString().padLeft(2, '0')}/'
        '${dateTime.year}';

    final time =
        '${dateTime.hour.toString().padLeft(2, '0')}:'
        '${dateTime.minute.toString().padLeft(2, '0')}';

    return '$date at $time';
  }
}
