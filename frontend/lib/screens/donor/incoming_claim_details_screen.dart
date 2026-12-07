import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/claim_model.dart';
import '../../providers/claim_provider.dart';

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
        ref.read(claimProvider).error ??
            'Unable to approve claim.',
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
        ref.read(claimProvider).error ??
            'Unable to reject claim.',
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
      appBar: AppBar(
        title: const Text('Claim Details'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(claim),

            const SizedBox(height: 20),

            _buildSection(
              title: 'NGO',
              icon: Icons.business_outlined,
              children: [
                _InfoRow(
                  label: 'Organization',
                  value: claim.ngoOrgName ?? 'Unknown',
                ),
              ],
            ),

            const SizedBox(height: 16),

            _buildSection(
              title: 'Food Listing',
              icon: Icons.restaurant_outlined,
              children: [
                _InfoRow(
                  label: 'Food',
                  value: claim.listingTitle ?? 'Unknown',
                ),
                _InfoRow(
                  label: 'Category',
                  value: claim.category ?? 'Unknown',
                ),
                if (claim.quantityKg != null)
                  _InfoRow(
                    label: 'Quantity',
                    value:
                    '${claim.quantityKg!.toStringAsFixed(1)} kg',
                  ),
                if (claim.expiryDate != null)
                  _InfoRow(
                    label: 'Expiry',
                    value: _formatDate(
                      claim.expiryDate!,
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 16),

            _buildSection(
              title: 'Pickup',
              icon: Icons.local_shipping_outlined,
              children: [
                if (claim.pickupAddress != null)
                  _InfoRow(
                    label: 'Address',
                    value: claim.pickupAddress!,
                  ),
                if (claim.pickupWindow != null)
                  _InfoRow(
                    label: 'Pickup window',
                    value: claim.pickupWindow!,
                  ),
                if (claim.proposedPickupTime != null)
                  _InfoRow(
                    label: 'Requested time',
                    value: _formatDateTime(
                      claim.proposedPickupTime!,
                    ),
                  ),
              ],
            ),

            if (claim.message != null &&
                claim.message!.trim().isNotEmpty) ...[
              const SizedBox(height: 16),
              _buildSection(
                title: 'NGO Message',
                icon: Icons.message_outlined,
                children: [
                  Text(claim.message!),
                ],
              ),
            ],

            if (claim.donorResponse != null &&
                claim.donorResponse!.trim().isNotEmpty) ...[
              const SizedBox(height: 16),
              _buildSection(
                title: 'Your Response',
                icon: Icons.reply_outlined,
                children: [
                  Text(claim.donorResponse!),
                ],
              ),
            ],

            if (isPending) ...[
              const SizedBox(height: 24),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: state.isSubmitting
                          ? null
                          : _rejectClaim,
                      icon: const Icon(
                        Icons.close,
                      ),
                      label: const Text('Reject'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: state.isSubmitting
                          ? null
                          : _approveClaim,
                      icon: const Icon(
                        Icons.check,
                      ),
                      label: const Text('Approve'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ClaimModel claim) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    claim.listingTitle ?? 'Food Claim',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                _StatusBadge(
                  status: claim.status,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Claim submitted by '
                  '${claim.ngoOrgName ?? 'NGO'}',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();

    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/'
        '${local.year}';
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();

    return '${_formatDate(local)} at '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context)
                    .colorScheme
                    .onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final normalized = status.toUpperCase();

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: _color(context).withValues(alpha: 0.12),
      ),
      child: Text(
        normalized,
        style: TextStyle(
          color: _color(context),
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }

  Color _color(BuildContext context) {
    switch (status.toUpperCase()) {
      case 'APPROVED':
        return Colors.green;
      case 'REJECTED':
        return Colors.red;
      case 'COMPLETED':
        return Colors.blue;
      case 'CANCELLED':
        return Colors.orange;
      default:
        return Theme.of(context).colorScheme.primary;
    }
  }
}