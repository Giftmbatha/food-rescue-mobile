import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/donor_model.dart';
import '../../models/donor_stats_model.dart';
import '../../providers/profile_provider.dart';
import '../../providers/sync_provider.dart';
import '../../widgets/logout_button.dart';
import '../../widgets/ngo_ui.dart';
import '../../widgets/rating_stars.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({
    super.key,
  });

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
  ) {
    final profileAsync = ref.watch(donorProfileProvider);

    final statsAsync = ref.watch(donorStatsProvider);
    final syncState = ref.watch(donorSyncQueueProvider);

    return Scaffold(
      backgroundColor: AppColors.mint,
      body: SafeArea(
        bottom: false,
        child: profileAsync.when(
          loading: _loadingState,
          error: (error, _) => _errorState(
            context,
            ref,
            error,
          ),
          data: (profile) {
            if (profile == null) {
              return const Center(
                child: Text(
                  'Donor profile not found.',
                ),
              );
            }

            return RefreshIndicator(
              color: AppColors.brandGreen,
              onRefresh: () async {
                ref.invalidate(donorProfileProvider);

                ref.invalidate(donorStatsProvider);

                await ref.read(donorProfileProvider.future);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
                children: [
                  NgoTabHeader(
                    title: 'Profile',
                    subtitle:
                        'Manage your organisation and contact details.',
                    trailing: [
                      IconButton(
                        tooltip: 'Offline and sync',
                        onPressed: () =>
                            context.push('/donor/sync'),
                        icon: const Icon(
                          Icons.cloud_sync_outlined,
                          color: AppColors.ink,
                        ),
                      ),
                      const LogoutIconButton(),
                    ],
                  ),
                  const SizedBox(height: 22),
                  _profileHeader(profile),
                  const SizedBox(height: 20),
                  _statsSection(statsAsync),
                  const SizedBox(height: 22),
                  NgoSectionCard(
                    title: 'Organisation',
                    children: [
                      NgoInfoRow(
                        icon: Icons.business_outlined,
                        label: 'Organisation',
                        value: profile.orgName,
                      ),
                      NgoInfoRow(
                        icon: Icons.category_outlined,
                        label: 'Organisation type',
                        value: _formatOrgType(
                          profile.orgType,
                        ),
                      ),
                      NgoInfoRow(
                        icon: Icons.location_on_outlined,
                        label: 'Address',
                        value: profile.address,
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  NgoSectionCard(
                    title: 'Contact',
                    children: [
                      NgoInfoRow(
                        icon: Icons.person_outline_rounded,
                        label: 'Contact person',
                        value: profile.contactPerson,
                      ),
                      NgoInfoRow(
                        icon: Icons.phone_outlined,
                        label: 'Phone',
                        value: profile.phone ?? 'Not provided',
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final updated = await context.push(
                          '/donor/profile/edit',
                        );

                        if (updated == true) {
                          ref.invalidate(
                            donorProfileProvider,
                          );

                          ref.invalidate(
                            donorStatsProvider,
                          );
                        }
                      },
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 19,
                      ),
                      label: const Text('Edit Profile'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _syncCard(context, syncState),
                  const SizedBox(height: 12),
                  const LogoutButton(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _loadingState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
      children: [
        const NgoTabHeader(
          title: 'Profile',
          subtitle: 'Manage your organisation and contact details.',
        ),
        const SizedBox(height: 22),
        Container(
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
                'Loading your profile...',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _syncCard(
    BuildContext context,
    SyncQueueState syncState,
  ) {
    final pending = syncState.pendingCount;

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/donor/sync'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              NgoIconTile(
                icon: Icons.cloud_sync_outlined,
                background: pending == 0
                    ? AppColors.leafSoft
                    : AppColors.warningSoft,
                foreground: pending == 0
                    ? AppColors.brandGreen
                    : AppColors.amber,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Offline & Sync',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      pending == 0
                          ? 'Everything is synced'
                          : '$pending changes waiting to sync',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileHeader(DonorModel profile) {
    final initial = profile.orgName.isNotEmpty
        ? profile.orgName[0].toUpperCase()
        : 'D';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.outline),
      ),
      child: Row(
        children: [
          Container(
            width: 66,
            height: 66,
            decoration: const BoxDecoration(
              color: AppColors.brandGreen,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.orgName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                    letterSpacing: -0.4,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _formatOrgType(profile.orgType),
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 8),
                NgoPill(
                  label:
                      '${(profile.ratingAvg ?? 0).toStringAsFixed(1)} rating',
                  icon: Icons.star_rounded,
                  background: AppColors.warningSoft,
                  foreground: AppColors.amber,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statsSection(
    AsyncValue<DonorStatsModel> statsAsync,
  ) {
    return statsAsync.when(
      loading: () {
        return const SizedBox(
          height: 100,
          child: Center(
            child: CircularProgressIndicator(),
          ),
        );
      },
      error: (_, __) {
        return const SizedBox.shrink();
      },
      data: (stats) {
        return Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _statCard(
                    Icons.inventory_2_outlined,
                    stats.totalListings.toString(),
                    'Listings',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _statCard(
                    Icons.volunteer_activism_outlined,
                    stats.completedClaims.toString(),
                    'Completed',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _statCard(
                    Icons.scale_outlined,
                    '${stats.totalKgDonated.toStringAsFixed(1)} kg',
                    'Rescued',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            RatingSummary(
              average: stats.averageRating,
              count: stats.ratingCount,
            ),
          ],
        );
      },
    );
  }

  Widget _statCard(
    IconData icon,
    String value,
    String label,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        vertical: 16,
        horizontal: 8,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.outline),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            size: 21,
            color: AppColors.brandGreen,
          ),
          const SizedBox(height: 8),
          Text(
            value,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15.5,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorState(
    BuildContext context,
    WidgetRef ref,
    Object error,
  ) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      children: [
        NgoEmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Unable to load profile',
          message: _shortError(error),
          iconColor: AppColors.danger,
          iconBackground: AppColors.dangerSoft,
          action: FilledButton.icon(
            onPressed: () {
              ref.invalidate(donorProfileProvider);

              ref.invalidate(donorStatsProvider);
            },
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ),
      ],
    );
  }

  String _shortError(Object error) {
    final text = error.toString().replaceFirst('Exception: ', '');

    return text.length > 140 ? '${text.substring(0, 140)}...' : text;
  }

  String _formatOrgType(String value) {
    return formatCategoryLabel(value).isEmpty
        ? 'Not provided'
        : formatCategoryLabel(value);
  }
}
