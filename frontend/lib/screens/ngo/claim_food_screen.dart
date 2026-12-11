import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/listing_model.dart';
import '../../providers/claim_provider.dart';
import '../../widgets/listing_image.dart';
import '../../widgets/ngo_ui.dart';

class ClaimFoodScreen extends ConsumerStatefulWidget {
  final ListingModel listing;

  const ClaimFoodScreen({
    super.key,
    required this.listing,
  });

  @override
  ConsumerState<ClaimFoodScreen> createState() =>
      _ClaimFoodScreenState();
}

class _ClaimFoodScreenState
    extends ConsumerState<ClaimFoodScreen> {
  final _formKey = GlobalKey<FormState>();

  late DateTime _pickupTime;
  final _messageController = TextEditingController();

  @override
  void initState() {
    super.initState();

    // Default pickup time: tomorrow at 10:00
    final tomorrow = DateTime.now().add(
      const Duration(days: 1),
    );

    _pickupTime = DateTime(
      tomorrow.year,
      tomorrow.month,
      tomorrow.day,
      10,
    );
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _selectPickupTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _pickupTime,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(
        const Duration(days: 30),
      ),
    );

    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_pickupTime),
    );

    if (time == null || !mounted) return;

    setState(() {
      _pickupTime = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _submitClaim() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final claim = await ref
        .read(claimProvider.notifier)
        .createClaim(
      listingId: widget.listing.id,
      proposedPickupTime: _pickupTime,
      message: _messageController.text.trim().isEmpty
          ? null
          : _messageController.text.trim(),
    );

    if (!mounted) return;

    if (claim != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Food claim submitted successfully.',
          ),
        ),
      );

      context.pop();
      return;
    }

    final error = ref.read(claimProvider).error;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ?? 'Failed to submit claim.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final claimState = ref.watch(claimProvider);

    return Scaffold(
      backgroundColor: AppColors.mint,
      appBar: AppBar(
        title: const Text('Claim Food'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            _buildListingSummary(),
            const SizedBox(height: 24),
            const Text(
              'Pickup Details',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 12),
            NgoSectionCard(
              children: [
                _buildPickupTimeField(),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _messageController,
                  maxLines: 4,
                  maxLength: 300,
                  textCapitalization:
                      TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Message to donor',
                    hintText:
                        'Add any information the donor should know...',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildClaimSummary(),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomBar(claimState),
    );
  }

  Widget _buildListingSummary() {
    final listing = widget.listing;
    final urgency = ListingUrgency.from(listing.expiryDate);

    return NgoSectionCard(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListingImage(
              imageUrls: listing.imageUrls,
              width: 66,
              height: 66,
              borderRadius: 12,
              cacheWidth: 132,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    listing.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      letterSpacing: -0.2,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    listing.donorOrgName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            NgoPill(
              label: '${_quantityLabel(listing.quantityKg)} kg',
              icon: Icons.scale_outlined,
              background: AppColors.mint,
              foreground: AppColors.brandGreen,
            ),
            NgoPill(
              label: urgency.label,
              icon: Icons.schedule_rounded,
              background: urgency.isUrgent
                  ? AppColors.warningSoft
                  : AppColors.leafSoft,
              foreground: urgency.isUrgent
                  ? AppColors.amber
                  : AppColors.brandGreen,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.location_on_outlined,
              size: 17,
              color: AppColors.muted,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                listing.pickupAddress,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppColors.muted,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPickupTimeField() {
    return InkWell(
      onTap: _selectPickupTime,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Proposed pickup time',
          prefixIcon: Icon(Icons.calendar_month_outlined),
        ),
        child: Text(
          _formatDateTime(_pickupTime),
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
      ),
    );
  }

  Widget _buildClaimSummary() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.leafSoft.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.leaf.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Claim Summary',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 12),
          _summaryRow('Food', widget.listing.title),
          _summaryRow(
            'Quantity',
            '${_quantityLabel(widget.listing.quantityKg)} kg',
          ),
          _summaryRow(
            'Pickup',
            _formatDateTime(_pickupTime),
          ),
          _summaryRow(
            'Status',
            'Pending donor approval',
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.muted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(ClaimState claimState) {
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
          child: FilledButton.icon(
            onPressed: claimState.isSubmitting
                ? null
                : _submitClaim,
            icon: claimState.isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.send_rounded, size: 19),
            label: Text(
              claimState.isSubmitting
                  ? 'Submitting...'
                  : 'Submit Claim',
            ),
          ),
        ),
      ),
    );
  }

  String _formatDateTime(DateTime dateTime) {
    final date =
        '${dateTime.day.toString().padLeft(2, '0')}/'
        '${dateTime.month.toString().padLeft(2, '0')}/'
        '${dateTime.year}';

    final hour =
        dateTime.hour.toString().padLeft(2, '0');

    final minute =
        dateTime.minute.toString().padLeft(2, '0');

    return '$date at $hour:$minute';
  }

  String _quantityLabel(double quantity) {
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }
}
