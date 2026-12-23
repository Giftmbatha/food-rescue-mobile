import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/ngo_model.dart';
import '../../providers/ngo_provider.dart';
import '../../providers/sync_provider.dart';
import '../../widgets/logout_button.dart';
import '../../widgets/ngo_ui.dart';
import '../../widgets/rating_stars.dart';

class NgoProfileScreen extends ConsumerStatefulWidget {
  const NgoProfileScreen({super.key});

  @override
  ConsumerState<NgoProfileScreen> createState() =>
      _NgoProfileScreenState();
}

class _NgoProfileScreenState
    extends ConsumerState<NgoProfileScreen> {
  @override
  void initState() {
    super.initState();

    Future.microtask(() {
      ref
          .read(ngoProvider.notifier)
          .loadProfileAndStats();
    });
  }

  Future<void> _refresh() async {
    await ref
        .read(ngoProvider.notifier)
        .loadProfileAndStats();
  }

  Future<void> _openEditProfile() async {
    final updated = await context.push<bool>('/ngo/profile/edit');

    if (updated == true) {
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ngoProvider);
    final syncState = ref.watch(syncQueueProvider);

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
              NgoTabHeader(
                title: 'Profile',
                subtitle: 'Your organisation at a glance.',
                trailing: [
                  IconButton(
                    tooltip: 'Edit profile',
                    onPressed: state.profile == null
                        ? null
                        : _openEditProfile,
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: AppColors.ink,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sync queue',
                    onPressed: () =>
                        context.push('/ngo/sync'),
                    icon: const Icon(
                      Icons.cloud_sync_outlined,
                      color: AppColors.ink,
                    ),
                  ),
                  const LogoutIconButton(),
                ],
              ),
              const SizedBox(height: 18),
              ..._buildBody(state, syncState),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBody(
    NgoState state,
    SyncQueueState syncState,
  ) {
    if (state.isLoading && state.profile == null) {
      return const [_ProfileLoadingCard()];
    }

    if (state.profile == null) {
      return [
        NgoEmptyState(
          icon: Icons.person_off_outlined,
          title: 'Unable to load profile',
          message:
              state.error ??
              'Something went wrong while loading your profile.',
          iconColor: AppColors.danger,
          iconBackground: AppColors.dangerSoft,
          action: FilledButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ),
      ];
    }

    final profile = state.profile!;

    return [
      _buildProfileHeader(profile),
      const SizedBox(height: 16),
      if (state.stats != null) ...[
        _buildStats(state),
        const SizedBox(height: 16),
      ],
      _buildSection(profile),
      const SizedBox(height: 16),
      _buildEditButton(),
      const SizedBox(height: 16),
      _buildSyncCard(syncState),
      const SizedBox(height: 24),
      const LogoutButton(),
    ];
  }

  Widget _buildProfileHeader(NgoModel profile) {
    final initial = profile.orgName.isNotEmpty
        ? profile.orgName[0].toUpperCase()
        : 'N';

    return NgoSectionCard(
      children: [
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.brandGreen,
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.orgName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                      letterSpacing: -0.4,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const NgoPill(
                    label: 'NGO Partner',
                    icon: Icons.verified_rounded,
                    background: AppColors.leafSoft,
                    foreground: AppColors.brandGreen,
                  ),
                ],
              ),
            ),
          ],
        ),
        if ((profile.contactPerson ?? '')
            .trim()
            .isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(
                Icons.person_outline_rounded,
                size: 16,
                color: AppColors.muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  profile.contactPerson ?? '',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildStats(NgoState state) {
    final stats = state.stats!;

    return NgoSectionCard(
      title: 'Impact',
      children: [
        Row(
          children: [
            Expanded(
              child: _statTile(
                Icons.assignment_outlined,
                'Claims',
                stats.totalClaims.toString(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _statTile(
                Icons.task_alt_rounded,
                'Completed',
                stats.completedPickups.toString(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _statTile(
                Icons.eco_outlined,
                'Kg received',
                _kgLabel(stats.totalKgReceived),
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
  }

  Widget _statTile(
    IconData icon,
    String label,
    String value,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: AppColors.mint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Icon(icon, size: 18, color: AppColors.brandGreen),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: AppColors.brandGreen,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 10.5,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(NgoModel profile) {
    return NgoSectionCard(
      title: 'Organization Information',
      children: [
        NgoInfoRow(
          icon: Icons.business_outlined,
          label: 'Organization',
          value: profile.orgName,
        ),
        NgoInfoRow(
          icon: Icons.badge_outlined,
          label: 'Registration',
          value: profile.regNumber,
        ),
        NgoInfoRow(
          icon: Icons.phone_outlined,
          label: 'Phone',
          value: profile.phone ?? '',
        ),
        NgoInfoRow(
          icon: Icons.person_outline,
          label: 'Contact',
          value: profile.contactPerson ?? '',
        ),
        NgoInfoRow(
          icon: Icons.location_on_outlined,
          label: 'Address',
          value: profile.address,
        ),
        NgoInfoRow(
          icon: Icons.map_outlined,
          label: 'Service Area',
          value: profile.serviceArea ?? '',
          padding: EdgeInsets.zero,
        ),
      ],
    );
  }

  Widget _buildEditButton() {
    return SizedBox(
      height: 52,
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: _openEditProfile,
        icon: const Icon(Icons.edit_outlined, size: 19),
        label: const Text('Edit profile'),
      ),
    );
  }

  Widget _buildSyncCard(SyncQueueState syncState) {
    final queued = syncState.totalCount;
    final failed = syncState.failedCount;

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/ngo/sync'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              NgoIconTile(
                icon: Icons.cloud_sync_outlined,
                background: queued == 0
                    ? AppColors.leafSoft
                    : AppColors.warningSoft,
                foreground: queued == 0
                    ? AppColors.brandGreen
                    : failed > 0
                        ? AppColors.danger
                        : AppColors.amber,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sync Queue',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      queued == 0
                          ? 'Nothing waiting to sync'
                          : failed > 0
                              ? '$queued actions need attention'
                              : '$queued actions pending sync',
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

  String _kgLabel(double value) {
    return value % 1 == 0
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }
}

class _ProfileLoadingCard extends StatelessWidget {
  const _ProfileLoadingCard();

  @override
  Widget build(BuildContext context) {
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
            'Loading your profile...',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}
