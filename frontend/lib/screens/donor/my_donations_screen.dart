import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/listing_model.dart';
import '../../providers/listing_provider.dart';
import '../../widgets/donor_ui.dart';
import '../../widgets/listing_image.dart';
import '../../widgets/ngo_ui.dart';
import 'listing_actions.dart';

class MyDonationsScreen extends ConsumerWidget {
  const MyDonationsScreen({
    super.key,
  });

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
  ) {
    final listingsAsync = ref.watch(myListingsProvider);

    return Scaffold(
      backgroundColor: AppColors.mint,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: NgoTabHeader(
                title: 'My Donations',
                subtitle:
                    'Every surplus listing you have shared, in one place.',
                trailing: [
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: () =>
                        ref.invalidate(myListingsProvider),
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: listingsAsync.when(
                loading: () => const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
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
                        'Loading your donations...',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                error: (error, _) => ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  children: [
                    NgoEmptyState(
                      icon: Icons.cloud_off_outlined,
                      title: 'Unable to load donations',
                      message: _shortError(error),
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
                ),
                data: (listings) {
                  if (listings.isEmpty) {
                    return ListView(
                      physics:
                          const AlwaysScrollableScrollPhysics(),
                      padding:
                          const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      children: [
                        NgoEmptyState(
                          icon: Icons
                              .volunteer_activism_outlined,
                          title: 'No donations yet',
                          message:
                              'Share your first surplus food and local '
                              'NGOs will be able to claim it.',
                          action: FilledButton.icon(
                            onPressed: () async {
                              await context
                                  .push('/donor/create-listing');

                              if (context.mounted) {
                                ref.invalidate(myListingsProvider);
                              }
                            },
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('List Surplus Food'),
                          ),
                        ),
                      ],
                    );
                  }

                  return RefreshIndicator(
                    color: AppColors.brandGreen,
                    onRefresh: () async {
                      ref.invalidate(myListingsProvider);

                      await ref.read(myListingsProvider.future);
                    },
                    child: ListView.builder(
                      physics:
                          const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        20,
                        10,
                        20,
                        24,
                      ),
                      itemCount: listings.length,
                      itemBuilder: (context, index) {
                        return Padding(
                          padding:
                              const EdgeInsets.only(bottom: 12),
                          child: _DonationCard(
                            listing: listings[index],
                            onEdit: () => openEditListing(
                              context,
                              ref,
                              listings[index],
                            ),
                            onDelete: () => confirmDeleteListing(
                              context,
                              ref,
                              listings[index],
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _shortError(Object error) {
    final text = error.toString().replaceFirst('Exception: ', '');

    return text.length > 140 ? '${text.substring(0, 140)}...' : text;
  }
}

class _DonationCard extends StatelessWidget {
  const _DonationCard({
    required this.listing,
    required this.onEdit,
    required this.onDelete,
  });

  final ListingModel listing;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ListingImage(
              imageUrls: listing.imageUrls,
              width: 84,
              height: 84,
              borderRadius: 14,
              cacheWidth: 168,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                          letterSpacing: -0.2,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ListingStatusBadge(status: listing.status),
                    if (canManageListing(listing))
                      PopupMenuButton<String>(
                        tooltip: 'Manage donation',
                        padding: EdgeInsets.zero,
                        iconSize: 20,
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          color: AppColors.muted,
                        ),
                        onSelected: (value) {
                          if (value == 'edit') {
                            onEdit();
                          } else if (value == 'delete') {
                            onDelete();
                          }
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem<String>(
                            value: 'edit',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.edit_outlined),
                              title: Text('Edit donation'),
                            ),
                          ),
                          PopupMenuItem<String>(
                            value: 'delete',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                Icons.delete_outline_rounded,
                                color: AppColors.danger,
                              ),
                              title: Text(
                                'Delete donation',
                                style: TextStyle(
                                  color: AppColors.danger,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  '${_quantityLabel(listing.quantityKg)} kg · '
                  '${formatCategoryLabel(listing.category)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: 14,
                      color: AppColors.muted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        listing.pickupAddress,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                if (listing.claimCount > 0) ...[
                  const SizedBox(height: 8),
                  ClaimsCountPill(count: listing.claimCount),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _quantityLabel(double quantity) {
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }
}
