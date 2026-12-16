import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../models/claim_model.dart';
import '../../providers/claim_provider.dart';
import '../../widgets/claim_rating_card.dart';
import '../../widgets/ngo_ui.dart';

class IncomingClaimDetailsScreen extends ConsumerStatefulWidget {
  final ClaimModel claim;

  const IncomingClaimDetailsScreen({
    super.key,
    required this.claim,
  });

  @override
  ConsumerState<IncomingClaimDetailsScreen> createState() =>
      _IncomingClaimDetailsScreenState();
}

class _IncomingClaimDetailsScreenState
    extends ConsumerState<IncomingClaimDetailsScreen> {
  Future<void> _approveClaim() async {
    final claimId = widget.claim.id;

    if (claimId == null || claimId.isEmpty) {
      _showMessage('Invalid claim ID');
      return;
    }

    final response = await _showResponseDialog(
      title: 'Approve Claim',
      hint: 'Optional message to the NGO',
      confirmText: 'Approve',
    );

    if (response == null) {
      return;
    }

    final success = await ref
        .read(claimProvider.notifier)
        .approveClaim(
          claimId: claimId,
          donorResponse: response,
        );

    if (!mounted) return;

    if (success) {
      _showMessage('Claim approved successfully.');

      Navigator.of(context).pop();
    } else {
      _showMessage(
        ref.read(claimProvider).error ?? 'Unable to approve claim.',
      );
    }
  }

  Future<void> _rejectClaim() async {
    final claimId = widget.claim.id;

    if (claimId == null || claimId.isEmpty) {
      _showMessage('Invalid claim ID');
      return;
    }

    final response = await _showResponseDialog(
      title: 'Reject Claim',
      hint: 'Optional reason for rejecting the claim',
      confirmText: 'Reject',
    );

    if (response == null) {
      return;
    }

    final success = await ref
        .read(claimProvider.notifier)
        .rejectClaim(
          claimId: claimId,
          donorResponse: response,
        );

    if (!mounted) return;

    if (success) {
      _showMessage('Claim rejected.');

      Navigator.of(context).pop();
    } else {
      _showMessage(
        ref.read(claimProvider).error ?? 'Unable to reject claim.',
      );
    }
  }

  Future<String?> _showResponseDialog({
    required String title,
    required String hint,
    required String confirmText,
  }) async {
    final controller = TextEditingController();

    final result = await showDialog<String?>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            maxLength: 300,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: hint,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(
                  context,
                  controller.text.trim(),
                );
              },
              child: Text(confirmText),
            ),
          ],
        );
      },
    );

    controller.dispose();

    return result;
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final claim = widget.claim;
    final state = ref.watch(claimProvider);

    final status = claim.status.toUpperCase();
    final isPending = status == 'PENDING';

    return Scaffold(
      backgroundColor: AppColors.mint,
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        surfaceTintColor: Colors.transparent,
        title: const Text('Claim Details'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          _buildHero(claim),
          const SizedBox(height: 16),
          NgoSectionCard(
            title: 'NGO Request',
            children: [
              NgoInfoRow(
                icon: Icons.business_outlined,
                label: 'Organization',
                value: claim.ngoOrgName ?? 'Unknown',
              ),
              NgoInfoRow(
                icon: Icons.schedule_rounded,
                label: 'Requested pickup',
                value: claim.proposedPickupTime == null
                    ? 'Not specified'
                    : _formatDateTime(claim.proposedPickupTime!),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
          const SizedBox(height: 16),
          NgoSectionCard(
            title: 'Food Listing',
            children: [
              NgoInfoRow(
                icon: Icons.restaurant_outlined,
                label: 'Food',
                value: claim.listingTitle ?? 'Unknown',
              ),
              NgoInfoRow(
                icon: Icons.category_outlined,
                label: 'Category',
                value: claim.category == null
                    ? 'Unknown'
                    : formatCategoryLabel(claim.category!),
              ),
              if (claim.quantityKg != null)
                NgoInfoRow(
                  icon: Icons.scale_outlined,
                  label: 'Quantity',
                  value: '${_quantityLabel(claim.quantityKg!)} kg',
                ),
              if (claim.expiryDate != null)
                NgoInfoRow(
                  icon: Icons.event_busy_outlined,
                  label: 'Best before',
                  value: _formatDate(claim.expiryDate!),
                  padding: EdgeInsets.zero,
                ),
            ],
          ),
          const SizedBox(height: 16),
          NgoSectionCard(
            title: 'Pickup',
            children: [
              if (claim.pickupAddress != null)
                NgoInfoRow(
                  icon: Icons.location_on_outlined,
                  label: 'Address',
                  value: claim.pickupAddress!,
                ),
              if (claim.pickupWindow != null)
                NgoInfoRow(
                  icon: Icons.access_time_rounded,
                  label: 'Pickup window',
                  value: claim.pickupWindow!,
                  padding: EdgeInsets.zero,
                ),
            ],
          ),
          if (claim.message != null && claim.message!.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildNoteCard(
              icon: Icons.chat_bubble_outline_rounded,
              title: 'Message from the NGO',
              message: claim.message!,
            ),
          ],
          if (claim.donorResponse != null &&
              claim.donorResponse!.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildNoteCard(
              icon: Icons.reply_rounded,
              title: 'Your response',
              message: claim.donorResponse!,
            ),
          ],
          if (status == 'COMPLETED') ...[
            const SizedBox(height: 16),
            ClaimRatingCard(claim: claim),
          ],
          if (isPending) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed:
                          state.isSubmitting ? null : _rejectClaim,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: const BorderSide(
                          color: AppColors.danger,
                        ),
                      ),
                      icon: const Icon(Icons.close_rounded, size: 19),
                      label: const Text('Reject'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed:
                          state.isSubmitting ? null : _approveClaim,
                      icon: state.isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.check_rounded,
                              size: 19,
                            ),
                      label: const Text('Approve'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHero(ClaimModel claim) {
    final status = claim.status.toUpperCase();
    final isPending = status == 'PENDING';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.leafSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.inbox_outlined,
                  color: AppColors.brandGreen,
                ),
              ),
              const Spacer(),
              ClaimStatusBadge(status: claim.status, large: true),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            claim.listingTitle ?? 'Food Claim',
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              height: 1.2,
              letterSpacing: -0.5,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Requested by ${claim.ngoOrgName ?? 'an NGO'}',
            style: const TextStyle(
              fontSize: 13.5,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (claim.proposedPickupTime != null)
                Expanded(
                  child: NgoPill(
                    label: _formatDateTime(
                      claim.proposedPickupTime!,
                    ),
                    icon: Icons.schedule_rounded,
                    background: AppColors.mint,
                    foreground: AppColors.brandGreen,
                  ),
                ),
              if (claim.proposedPickupTime != null)
                const SizedBox(width: 8),
              if (claim.quantityKg != null)
                NgoPill(
                  label:
                      '${_quantityLabel(claim.quantityKg!)} kg',
                  icon: Icons.scale_outlined,
                  background: AppColors.warningSoft,
                  foreground: AppColors.amber,
                ),
            ],
          ),
          if (isPending) ...[
            const SizedBox(height: 14),
            const Text(
              'Review the request and approve or reject the pickup.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNoteCard({
    required IconData icon,
    required String title,
    required String message,
  }) {
    return NgoSectionCard(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.mint,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                size: 18,
                color: AppColors.brandGreen,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _quantityLabel(double quantity) {
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();

    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/'
        '${local.year}';
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();

    return '${_formatDate(local)} · '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }
}
