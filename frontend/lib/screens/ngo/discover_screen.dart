import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/geo_utils.dart';
import '../../models/listing_model.dart';
import '../../providers/listing_provider.dart';
import '../../providers/ngo_provider.dart';
import '../../providers/notification_provider.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/listing_image.dart';
import '../../widgets/ngo_ui.dart';

enum _DiscoverFilter {
  all,
  nearby,
  expiresToday,
  bakery,
}

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() =>
      _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final _searchController = TextEditingController();

  String _query = '';
  _DiscoverFilter _filter = _DiscoverFilter.all;

  @override
  void initState() {
    super.initState();

    Future.microtask(() {
      if (!mounted) return;

      if (ref.read(ngoProvider).profile == null) {
        ref
            .read(ngoProvider.notifier)
            .loadProfileAndStats();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(listingsProvider);
    ref.invalidate(ngoProvider);

    await ref.read(listingsProvider.future);

    if (!mounted) return;

    ref
        .read(ngoProvider.notifier)
        .loadProfileAndStats();
  }

  void _openListing(ListingModel listing) {
    context.push(
      '/ngo/discover/listing/${listing.id}',
      extra: listing,
    );
  }

  @override
  Widget build(BuildContext context) {
    final listingsAsync = ref.watch(listingsProvider);
    final ngoState = ref.watch(ngoProvider);
    final unread = ref.watch(unreadNotificationCountProvider).value ?? 0;

    final origin = ngoState.profile;

    return Scaffold(
      backgroundColor: AppColors.mint,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.brandGreen,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              Row(
                children: [
                  const BrandWordmark(),
                  const Spacer(),
                  Badge.count(
                    count: unread,
                    isLabelVisible: unread > 0,
                    backgroundColor: AppColors.brandGreen,
                    child: IconButton(
                      tooltip: 'Notifications',
                      onPressed: () =>
                          context.go('/ngo/notifications'),
                      icon: const Icon(
                        Icons.notifications_none_rounded,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  GestureDetector(
                    onTap: () => context.go('/ngo/profile'),
                    child: CircleAvatar(
                      radius: 19,
                      backgroundColor: AppColors.leafSoft,
                      child: Text(
                        _initial(ngoState.profile?.orgName),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.brandGreen,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _buildSearchField(),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filterPill(
                      _DiscoverFilter.all,
                      'All',
                    ),
                    const SizedBox(width: 8),
                    _filterPill(
                      _DiscoverFilter.nearby,
                      'Nearby',
                    ),
                    const SizedBox(width: 8),
                    _filterPill(
                      _DiscoverFilter.expiresToday,
                      'Expires Today',
                    ),
                    const SizedBox(width: 8),
                    _filterPill(
                      _DiscoverFilter.bakery,
                      'Bakery',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Available Near You',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.push('/ngo/map'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                      ),
                      minimumSize: const Size(0, 34),
                      tapTargetSize:
                          MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('View Map'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ...listingsAsync.when(
                loading: () => [_buildLoading()],
                error: (error, _) => [
                  NgoEmptyState(
                    icon: Icons.cloud_off_outlined,
                    title: 'Could not load donations',
                    message:
                        'Check your connection and try again.\n'
                        '${_shortError(error)}',
                    iconColor: AppColors.danger,
                    iconBackground: AppColors.dangerSoft,
                    action: FilledButton.icon(
                      onPressed: () =>
                          ref.invalidate(listingsProvider),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Try again'),
                    ),
                  ),
                ],
                data: (all) {
                  final visible = _visibleListings(all);

                  if (all.isEmpty) {
                    return [
                      NgoEmptyState(
                        icon: Icons.restaurant_outlined,
                        title: 'No surplus food right now',
                        message:
                            'New donations will appear here. '
                            'Pull down to refresh or check the map.',
                        action: FilledButton.icon(
                          onPressed: () =>
                              context.push('/ngo/map'),
                          icon: const Icon(
                            Icons.map_outlined,
                          ),
                          label: const Text('Open map'),
                        ),
                      ),
                    ];
                  }

                  if (visible.isEmpty) {
                    return [
                      NgoEmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'Nothing matches this filter',
                        message:
                            'Try a different category or clear your '
                            'search to see all donations.',
                        action: OutlinedButton(
                          onPressed: _clearFilters,
                          child: const Text('Clear filters'),
                        ),
                      ),
                    ];
                  }

                  return [
                    for (final listing in visible)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _ListingCard(
                          listing: listing,
                          distanceLabel: _distanceLabel(
                            listing,
                            origin?.latitude,
                            origin?.longitude,
                          ),
                          onTap: () => _openListing(listing),
                        ),
                      ),
                    const SizedBox(height: 6),
                    _ImpactCard(
                      kilograms:
                          ngoState.stats?.totalKgReceived,
                      onTap: () => context.go('/ngo/profile'),
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.outline),
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (value) => setState(() => _query = value),
        textInputAction: TextInputAction.search,
        style: const TextStyle(
          fontSize: 14,
          color: AppColors.ink,
        ),
        decoration: InputDecoration(
          hintText: 'Search surplus food nearby...',
          hintStyle: const TextStyle(
            fontSize: 13.5,
            color: AppColors.muted,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 21,
            color: AppColors.muted,
          ),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            vertical: 14,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _filterPill(
    _DiscoverFilter filter,
    String label,
  ) {
    final selected = _filter == filter;

    return Material(
      color: selected
          ? AppColors.brandGreen
          : AppColors.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected
              ? AppColors.brandGreen
              : AppColors.outline,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => setState(() => _filter = filter),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 8,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected
                  ? Colors.white
                  : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }

  List<ListingModel> _visibleListings(
    List<ListingModel> listings,
  ) {
    Iterable<ListingModel> items = listings;

    switch (_filter) {
      case _DiscoverFilter.nearby:
        items = items.where(
          (listing) =>
              listing.pickupLatitude != null &&
              listing.pickupLongitude != null,
        );
        break;
      case _DiscoverFilter.expiresToday:
        final now = DateTime.now();
        items = items.where((listing) {
          final expiry = listing.expiryDate.toLocal();

          return expiry.year == now.year &&
              expiry.month == now.month &&
              expiry.day == now.day;
        });
        break;
      case _DiscoverFilter.bakery:
        items = items.where((listing) {
          final category =
              listing.category.toUpperCase();

          return category.contains('BAKERY') ||
              category.contains('BREAD') ||
              category.contains('PASTRY') ||
              category.contains('CAKE');
        });
        break;
      case _DiscoverFilter.all:
        break;
    }

    final query = _query.trim().toLowerCase();

    if (query.isEmpty) {
      return items.toList();
    }

    return items.where((listing) {
      final haystack = [
        listing.title,
        listing.donorOrgName,
        listing.category,
        listing.pickupAddress,
      ].join(' ').toLowerCase();

      return haystack.contains(query);
    }).toList();
  }

  void _clearFilters() {
    _searchController.clear();

    setState(() {
      _query = '';
      _filter = _DiscoverFilter.all;
    });
  }

  String? _distanceLabel(
    ListingModel listing,
    double? originLatitude,
    double? originLongitude,
  ) {
    final latitude = listing.pickupLatitude;
    final longitude = listing.pickupLongitude;

    if (originLatitude == null ||
        originLongitude == null ||
        latitude == null ||
        longitude == null) {
      return null;
    }

    final distance = distanceInMeters(
      fromLatitude: originLatitude,
      fromLongitude: originLongitude,
      toLatitude: latitude,
      toLongitude: longitude,
    );

    return '${formatDistance(distance)} away';
  }

  Widget _buildLoading() {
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
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
            ),
          ),
          SizedBox(height: 12),
          Text(
            'Finding surplus food nearby...',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }

  String _initial(String? name) {
    final trimmed = name?.trim() ?? '';

    return trimmed.isEmpty ? 'N' : trimmed[0].toUpperCase();
  }

  String _shortError(Object error) {
    final text = error.toString().replaceFirst('Exception: ', '');

    return text.length > 120 ? '${text.substring(0, 120)}...' : text;
  }
}

class _ListingCard extends StatelessWidget {
  const _ListingCard({
    required this.listing,
    required this.onTap,
    this.distanceLabel,
  });

  final ListingModel listing;
  final String? distanceLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final urgency = ListingUrgency.from(listing.expiryDate);

    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.outline),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                ListingImage(
                  imageUrls: listing.imageUrls,
                  width: double.infinity,
                  height: 154,
                  borderRadius: 0,
                  iconSize: 48,
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: ExpiryPill(urgency: urgency),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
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
                  const SizedBox(height: 4),
                  Text(
                    listing.donorOrgName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      const Icon(
                        Icons.near_me_outlined,
                        size: 14,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          distanceLabel ??
                              listing.pickupAddress,
                          maxLines: 1,
                          overflow:
                              TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FreshnessBar(urgency: urgency),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 44,
                    child: FilledButton(
                      onPressed: onTap,
                      style: FilledButton.styleFrom(
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('Claim Now'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImpactCard extends StatelessWidget {
  const _ImpactCard({
    required this.kilograms,
    required this.onTap,
  });

  final double? kilograms;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rescued = kilograms == null
        ? null
        : kilograms! % 1 == 0
            ? kilograms!.toStringAsFixed(0)
            : kilograms!.toStringAsFixed(1);

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.outline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Your Impact This Week',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      rescued == null
                          ? 'Every claim you make helps rescue more food.'
                          : "You've rescued ${rescued}kg of food!",
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const NgoIconTile(
                icon: Icons.volunteer_activism_outlined,
                size: 46,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
