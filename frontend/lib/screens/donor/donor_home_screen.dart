import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/donor_model.dart';
import '../../models/listing_model.dart';
import '../../providers/listing_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/profile_provider.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/donor_ui.dart';
import '../../widgets/listing_image.dart';
import '../../widgets/ngo_ui.dart'
    show NgoEmptyState, formatCategoryLabel;
import 'listing_actions.dart';

enum _DashboardFilter { active, drafts, history }

class DonorHomeScreen extends ConsumerStatefulWidget {
  const DonorHomeScreen({super.key});

  @override
  ConsumerState<DonorHomeScreen> createState() =>
      _DonorHomeScreenState();
}

class _DonorHomeScreenState extends ConsumerState<DonorHomeScreen> {
  _DashboardFilter _filter = _DashboardFilter.active;

  Future<void> _refresh() async {
    ref.invalidate(myListingsProvider);
    ref.invalidate(listingsProvider);
    ref.invalidate(donorStatsProvider);

    await ref.read(myListingsProvider.future);

    if (!mounted) return;

    ref.invalidate(donorStatsProvider);
  }

  Future<void> _openCreateListing() async {
    await context.push('/donor/create-listing');

    if (!mounted) return;

    ref.invalidate(myListingsProvider);
    ref.invalidate(listingsProvider);
    ref.invalidate(donorStatsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final listingsAsync = ref.watch(myListingsProvider);
    final profileAsync = ref.watch(donorProfileProvider);
    final statsAsync = ref.watch(donorStatsProvider);
    final unread = ref.watch(unreadNotificationCountProvider).value ?? 0;

    final profile = profileAsync.value;
    final stats = statsAsync.value;

    return Scaffold(
      backgroundColor: AppColors.mint,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.brandGreen,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
            children: [
              _buildTopBar(unread),
              const SizedBox(height: 22),
              Text(
                '${_greeting()}, ${_firstName(profile)}',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                  letterSpacing: -0.8,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _impactLine(stats?.totalKgDonated),
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 18),
              _buildFilters(),
              const SizedBox(height: 18),
              ...listingsAsync.when(
                loading: () => [_buildLoadingCard()],
                error: (error, _) => [
                  NgoEmptyState(
                    icon: Icons.cloud_off_outlined,
                    title: 'Could not load your listings',
                    message:
                        'Check your connection and pull down to try '
                        'again.\n${_shortError(error)}',
                    iconColor: AppColors.danger,
                    iconBackground: AppColors.dangerSoft,
                    action: FilledButton.icon(
                      onPressed: () =>
                          ref.invalidate(myListingsProvider),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Try again'),
                    ),
                  ),
                ],
                data: (listings) {
                  final visible = _visible(listings);

                  if (visible.isEmpty) {
                    return [_buildEmptyState(listings.isEmpty)];
                  }

                  return [
                    for (final listing in visible)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _DonationCard(
                          listing: listing,
                          onManage: () =>
                              _showManageSheet(listing),
                        ),
                      ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateListing,
        backgroundColor: AppColors.brandGreen,
        foregroundColor: Colors.white,
        elevation: 2,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'List Surplus Food',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  Widget _buildTopBar(int unread) {
    return Row(
      children: [
        const BrandWordmark(),
        const Spacer(),
        Badge.count(
          count: unread,
          isLabelVisible: unread > 0,
          backgroundColor: AppColors.brandGreen,
          child: IconButton(
            tooltip: 'Notifications',
            onPressed: () => context.go('/donor/notifications'),
            icon: const Icon(
              Icons.notifications_none_rounded,
              color: AppColors.ink,
            ),
          ),
        ),
        const SizedBox(width: 2),
        GestureDetector(
          onTap: () => context.go('/donor/profile'),
          child: Container(
            width: 38,
            height: 38,
            decoration: const BoxDecoration(
              color: AppColors.brandGreen,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.person_outline_rounded,
              size: 21,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _filterPill(_DashboardFilter.active, 'Active'),
          const SizedBox(width: 8),
          _filterPill(_DashboardFilter.drafts, 'Drafts'),
          const SizedBox(width: 8),
          _filterPill(_DashboardFilter.history, 'History'),
        ],
      ),
    );
  }

  Widget _filterPill(_DashboardFilter filter, String label) {
    final selected = _filter == filter;

    return Material(
      color: selected ? AppColors.brandGreen : AppColors.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.brandGreen : AppColors.outline,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => setState(() => _filter = filter),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 9,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }

  List<ListingModel> _visible(List<ListingModel> listings) {
    switch (_filter) {
      case _DashboardFilter.active:
        return listings
            .where(
              (listing) =>
                  listing.status == 'AVAILABLE' ||
                  listing.status == 'CLAIMED',
            )
            .toList();
      case _DashboardFilter.history:
        return listings
            .where(
              (listing) =>
                  listing.status == 'COMPLETED' ||
                  listing.status == 'EXPIRED',
            )
            .toList();
      case _DashboardFilter.drafts:
        return const [];
    }
  }

  Widget _buildEmptyState(bool noListingsAtAll) {
    switch (_filter) {
      case _DashboardFilter.drafts:
        return const NgoEmptyState(
          icon: Icons.edit_note_rounded,
          title: 'No drafts',
          message:
              'Donations are published as soon as you finish the steps, '
              'so nothing is left waiting here.',
        );
      case _DashboardFilter.history:
        return const NgoEmptyState(
          icon: Icons.history_rounded,
          title: 'No past donations',
          message:
              'Completed and expired listings will appear here once '
              'your donations have run their course.',
          iconBackground: AppColors.mist,
          iconColor: AppColors.muted,
        );
      case _DashboardFilter.active:
        if (noListingsAtAll) {
          return NgoEmptyState(
            icon: Icons.volunteer_activism_outlined,
            title: 'No donations yet',
            message:
                'Share your first surplus food and local NGOs will be '
                'able to claim it.',
            action: FilledButton.icon(
              onPressed: _openCreateListing,
              icon: const Icon(Icons.add_rounded),
              label: const Text('List Surplus Food'),
            ),
          );
        }

        return const NgoEmptyState(
          icon: Icons.inventory_2_outlined,
          title: 'Nothing active right now',
          message:
              'All of your listings are wrapped up. Create a new one to '
              'keep rescuing food.',
        );
    }
  }

  Widget _buildLoadingCard() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 46),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.outline),
      ),
      child: const Column(
        children: [
          SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          SizedBox(height: 12),
          Text(
            'Loading your donations...',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Future<void> _showManageSheet(ListingModel listing) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.outline,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        listing.title,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    ListingStatusBadge(status: listing.status),
                  ],
                ),
                const SizedBox(height: 16),
                _sheetRow(
                  Icons.scale_outlined,
                  'Quantity',
                  '${_quantityLabel(listing.quantityKg)} kg',
                ),
                _sheetRow(
                  Icons.category_outlined,
                  'Category',
                  formatCategoryLabel(listing.category),
                ),
                _sheetRow(
                  Icons.schedule_rounded,
                  'Pickup window',
                  listing.pickupWindow.trim().isEmpty
                      ? 'Not specified'
                      : listing.pickupWindow,
                ),
                _sheetRow(
                  Icons.location_on_outlined,
                  'Pickup address',
                  listing.pickupAddress,
                ),
                _sheetRow(
                  Icons.how_to_reg_outlined,
                  'Claims',
                  listing.claimCount == 1
                      ? '1 NGO request'
                      : '${listing.claimCount} NGO requests',
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 50,
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      context.go('/donor/claims');
                    },
                    icon: const Icon(
                      Icons.inbox_outlined,
                      size: 19,
                    ),
                    label: const Text('Review claims'),
                  ),
                ),
                if (canManageListing(listing)) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(sheetContext).pop();
                              openEditListing(context, ref, listing);
                            },
                            icon: const Icon(
                              Icons.edit_outlined,
                              size: 18,
                            ),
                            label: const Text('Edit'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(sheetContext).pop();
                              confirmDeleteListing(
                                context,
                                ref,
                                listing,
                              );
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              side: const BorderSide(
                                color: AppColors.danger,
                              ),
                            ),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            label: const Text('Delete'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sheetRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.mint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: AppColors.brandGreen),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value.isEmpty ? 'Not provided' : value,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;

    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';

    return 'Good evening';
  }

  String _firstName(DonorModel? profile) {
    final contact = profile?.contactPerson.trim() ?? '';

    if (contact.isNotEmpty) {
      return contact.split(RegExp(r'\s+')).first;
    }

    final org = profile?.orgName.trim() ?? '';

    if (org.isNotEmpty) {
      return org;
    }

    return 'there';
  }

  String _impactLine(double? totalKg) {
    if (totalKg == null || totalKg <= 0) {
      return 'Your surplus food helps local NGOs serve the community. '
          'Keep it up!';
    }

    final kg = totalKg % 1 == 0
        ? totalKg.toStringAsFixed(0)
        : totalKg.toStringAsFixed(1);

    return 'Your organisation has rescued $kg kg of food so far. '
        'Keep it up!';
  }

  String _quantityLabel(double quantity) {
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }

  String _shortError(Object error) {
    final text = error.toString().replaceFirst('Exception: ', '');

    return text.length > 120 ? '${text.substring(0, 120)}...' : text;
  }
}

class _DonationCard extends StatelessWidget {
  const _DonationCard({
    required this.listing,
    required this.onManage,
  });

  final ListingModel listing;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.outline),
      ),
      child: InkWell(
        onTap: onManage,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      listing.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        letterSpacing: -0.2,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (listing.claimCount > 0)
                    ClaimsCountPill(count: listing.claimCount)
                  else
                    ListingStatusBadge(status: listing.status),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                listing.status == 'CLAIMED'
                    ? '${_quantityLabel(listing.quantityKg)} kg reserved '
                        '· ${formatCategoryLabel(listing.category)}'
                    : '${_quantityLabel(listing.quantityKg)} kg available '
                        '· ${formatCategoryLabel(listing.category)}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ListingImage(
                  imageUrls: listing.imageUrls,
                  width: double.infinity,
                  height: 148,
                  borderRadius: 14,
                  iconSize: 46,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    Icons.schedule_rounded,
                    size: 15,
                    color: _timeLeftColor(listing),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _timeLeftLabel(listing),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _timeLeftColor(listing),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: onManage,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                      ),
                      minimumSize: const Size(0, 34),
                      tapTargetSize:
                          MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Manage'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _timeLeftColor(ListingModel listing) {
    if (listing.status == 'COMPLETED') {
      return AppColors.brandGreen;
    }

    if (listing.status == 'EXPIRED') {
      return AppColors.danger;
    }

    final remaining = listing.expiryDate.difference(DateTime.now());

    return remaining.inHours < 6
        ? AppColors.amber
        : AppColors.muted;
  }

  String _timeLeftLabel(ListingModel listing) {
    if (listing.status == 'COMPLETED') {
      return 'Collected';
    }

    final remaining = listing.expiryDate.difference(DateTime.now());

    if (remaining.isNegative) {
      return 'Expired';
    }

    if (remaining.inMinutes < 60) {
      return '${remaining.inMinutes}m left';
    }

    if (remaining.inHours < 24) {
      return '${remaining.inHours}h left';
    }

    return '${remaining.inDays}d left';
  }

  String _quantityLabel(double quantity) {
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }
}
