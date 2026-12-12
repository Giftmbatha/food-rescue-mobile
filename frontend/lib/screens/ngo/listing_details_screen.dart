import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../models/listing_model.dart';
import '../../widgets/listing_image.dart';
import '../../widgets/ngo_ui.dart';
import '../../widgets/pickup_location_card.dart';

class ListingDetailsScreen extends StatefulWidget {
  final ListingModel listing;

  const ListingDetailsScreen({
    super.key,
    required this.listing,
  });

  @override
  State<ListingDetailsScreen> createState() =>
      _ListingDetailsScreenState();
}

class _ListingDetailsScreenState
    extends State<ListingDetailsScreen> {
  bool _saved = false;

  bool get _canClaim => widget.listing.status == 'AVAILABLE';

  void _claim() {
    final listing = widget.listing;

    context.push(
      '/ngo/discover/listing/${listing.id}/claim',
      extra: listing,
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: AppColors.mint,
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: 60,
                        ),
                        child: _buildHero(topInset),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 0,
                        child: _buildDonorCard(),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      18,
                      16,
                      24,
                    ),
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.stretch,
                      children: [
                        _buildAbout(),
                        const SizedBox(height: 16),
                        _buildDonorContactSection(),
                        _buildImpactRow(),
                        const SizedBox(height: 16),
                        _buildPickupCard(),
                        const SizedBox(height: 16),
                        _buildWhatToBring(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          _buildBottomBar(),
        ],
      ),
    );
  }

  Widget _buildHero(double topInset) {
    final listing = widget.listing;

    return SizedBox(
      height: 268,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ListingImage(
            imageUrls: listing.imageUrls,
            width: double.infinity,
            height: 268,
            borderRadius: 0,
            iconSize: 64,
          ),
          Positioned(
            left: 16,
            top: topInset + 10,
            child: _CircleAction(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              onTap: () => context.pop(),
            ),
          ),
          Positioned(
            right: 16,
            top: topInset + 10,
            child: _CircleAction(
              icon: _saved
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: _saved
                  ? AppColors.brandGreen
                  : AppColors.ink,
              tooltip: _saved
                  ? 'Remove from saved'
                  : 'Save listing',
              onTap: () => setState(() => _saved = !_saved),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDonorCard() {
    final listing = widget.listing;
    final urgency = ListingUrgency.from(listing.expiryDate);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const NgoIconTile(
                icon: Icons.storefront_outlined,
                size: 50,
                foreground: Colors.white,
                background: AppColors.brandGreen,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      listing.donorOrgName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        letterSpacing: -0.3,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const NgoPill(
                      label: 'Verified Donor',
                      icon: Icons.verified_rounded,
                      background: AppColors.leafSoft,
                      foreground: AppColors.brandGreen,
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
                label: formatCategoryLabel(listing.category),
                background: AppColors.mist,
                foreground: AppColors.ink,
                borderColor: AppColors.outline,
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
              if (listing.pickupWindow.trim().isNotEmpty)
                NgoPill(
                  label: listing.pickupWindow,
                  icon: Icons.access_time_rounded,
                  background: AppColors.mist,
                  foreground: AppColors.muted,
                  borderColor: AppColors.outline,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAbout() {
    final description =
        widget.listing.description?.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'About this listing',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          description.isEmpty
              ? 'No description was provided for this listing.'
              : description,
          style: const TextStyle(
            fontSize: 14,
            height: 1.55,
            color: AppColors.muted,
          ),
        ),
      ],
    );
  }

  Widget _buildDonorContactSection() {
    final listing = widget.listing;
    final contact = listing.donorContactPerson?.trim() ?? '';
    final phone = listing.donorPhone?.trim() ?? '';

    if (contact.isEmpty && phone.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: _buildDonorContact(contact, phone),
    );
  }

  Widget _buildDonorContact(String contact, String phone) {
    return NgoSectionCard(
      title: 'Donor contact',
      children: [
        if (contact.isNotEmpty)
          NgoInfoRow(
            icon: Icons.person_outline_rounded,
            label: 'Contact person',
            value: contact,
            padding: EdgeInsets.only(
              bottom: phone.isEmpty ? 0 : 14,
            ),
          ),
        if (phone.isNotEmpty)
          NgoInfoRow(
            icon: Icons.phone_outlined,
            label: 'Phone',
            value: phone,
            padding: EdgeInsets.zero,
            trailing: IconButton(
              tooltip: 'Call donor',
              onPressed: () => _callDonor(phone),
              style: IconButton.styleFrom(
                backgroundColor: AppColors.leafSoft,
                foregroundColor: AppColors.brandGreen,
              ),
              icon: const Icon(
                Icons.call_outlined,
                size: 19,
              ),
            ),
          ),
        const SizedBox(height: 10),
        const Text(
          'Call ahead if you need help finding the pickup point.',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.4,
            color: AppColors.muted,
          ),
        ),
      ],
    );
  }

  Future<void> _callDonor(String phone) async {
    final messenger = ScaffoldMessenger.of(context);
    final number = phone.replaceAll(RegExp(r'[^0-9+]'), '');

    if (number.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No phone number is available for this donor.'),
        ),
      );

      return;
    }

    try {
      final opened = await launchUrl(
        Uri(scheme: 'tel', path: number),
        mode: LaunchMode.externalApplication,
      );

      if (!opened) {
        throw StateError('No dialler accepted the call.');
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not open the phone dialler.'),
        ),
      );
    }
  }

  Widget _buildImpactRow() {
    final listing = widget.listing;
    final co2 = listing.quantityKg * 0.5;

    return NgoSectionCard(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: _impactItem(
                Icons.scale_outlined,
                'Weight',
                '${_quantityLabel(listing.quantityKg)}kg',
              ),
            ),
            Container(
              width: 1,
              height: 40,
              color: AppColors.outline,
            ),
            Expanded(
              child: _impactItem(
                Icons.eco_outlined,
                'CO2 Saved',
                '${co2.toStringAsFixed(1)}kg',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _impactItem(
    IconData icon,
    String label,
    String value,
  ) {
    return Row(
      children: [
        Icon(icon, size: 20, color: AppColors.brandGreen),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.muted,
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPickupCard() {
    final listing = widget.listing;
    final hasCoordinates =
        listing.pickupLatitude != null &&
            listing.pickupLongitude != null;

    return NgoSectionCard(
      title: 'Pickup details',
      children: [
        NgoInfoRow(
          icon: Icons.schedule_rounded,
          label: 'Pickup Window',
          value: listing.pickupWindow.trim().isEmpty
              ? 'Not specified'
              : listing.pickupWindow,
          note: 'Strict window - please be on time',
          noteColor: AppColors.danger,
        ),
        NgoInfoRow(
          icon: Icons.location_on_rounded,
          label: 'Pickup Address',
          value: listing.pickupAddress,
          padding: EdgeInsets.zero,
        ),
        if (hasCoordinates) ...[
          const SizedBox(height: 12),
          _buildMiniMap(
            LatLng(
              listing.pickupLatitude!,
              listing.pickupLongitude!,
            ),
          ),
        ],
        if (hasCoordinates) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => openPickupNavigation(
                context,
                address: listing.pickupAddress,
                latitude: listing.pickupLatitude,
                longitude: listing.pickupLongitude,
              ),
              icon: const Icon(
                Icons.directions_rounded,
                size: 18,
              ),
              label: const Text('Navigate'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMiniMap(LatLng point) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 108,
        child: Stack(
          children: [
            FlutterMap(
              options: MapOptions(
                initialCenter: point,
                initialZoom: 15,
                interactionOptions:
                    const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName:
                      'com.example.food_rescue_mobile',
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: point,
                      width: 40,
                      height: 40,
                      child: const Icon(
                        Icons.location_on,
                        size: 36,
                        color: AppColors.brandGreen,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Positioned(
              right: 5,
              bottom: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 1,
                ),
                color: Colors.white70,
                child: const Text(
                  'OpenStreetMap',
                  style: TextStyle(
                    fontSize: 8,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => openPickupNavigation(
                    context,
                    address: widget.listing.pickupAddress,
                    latitude: widget.listing.pickupLatitude,
                    longitude: widget.listing.pickupLongitude,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWhatToBring() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'What to bring',
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 10),
        const Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            NgoPill(
              label: 'Own reusable bags',
              icon: Icons.shopping_bag_outlined,
              background: AppColors.surface,
              foreground: AppColors.ink,
              borderColor: AppColors.outline,
            ),
            NgoPill(
              label: 'App claim ID',
              icon: Icons.qr_code_2_rounded,
              background: AppColors.surface,
              foreground: AppColors.ink,
              borderColor: AppColors.outline,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBottomBar() {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.outline),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: _canClaim ? _claim : null,
            icon: const Icon(
              Icons.shopping_basket_outlined,
              size: 20,
            ),
            label: Text(
              _canClaim
                  ? 'Claim This Listing'
                  : 'No longer available',
            ),
          ),
        ),
      ),
    );
  }

  String _quantityLabel(double quantity) {
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color = AppColors.ink,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: const CircleBorder(),
      elevation: 2,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(icon, size: 22, color: color),
      ),
    );
  }
}
