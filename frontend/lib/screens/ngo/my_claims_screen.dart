import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/claim_model.dart';
import '../../providers/claim_provider.dart';
import '../../widgets/ngo_ui.dart';

class MyClaimsScreen extends ConsumerStatefulWidget {
  const MyClaimsScreen({super.key});

  @override
  ConsumerState<MyClaimsScreen> createState() =>
      _MyClaimsScreenState();
}

class _MyClaimsScreenState
    extends ConsumerState<MyClaimsScreen> {
  @override
  void initState() {
    super.initState();

    Future.microtask(() {
      ref.read(claimProvider.notifier).loadMyClaims();
    });
  }

  Future<void> _refresh() async {
    await ref.read(claimProvider.notifier).loadMyClaims();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(claimProvider);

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
                title: 'My Claims',
                subtitle:
                    'Track every rescue you have claimed.',
                trailing: [
                  if (state.claims.isNotEmpty)
                    NgoPill(
                      label: '${state.claims.length} total',
                      background: AppColors.surface,
                      foreground: AppColors.muted,
                      borderColor: AppColors.outline,
                    ),
                ],
              ),
              const SizedBox(height: 20),
              ..._buildContent(state),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent(ClaimState state) {
    if (state.isLoading && state.claims.isEmpty) {
      return const [_LoadingCard()];
    }

    if (state.error != null && state.claims.isEmpty) {
      return [
        NgoEmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Unable to load claims',
          message:
              'Check your connection and try again.\n'
              '${_shortError(state.error!)}',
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

    if (state.claims.isEmpty) {
      return [
        NgoEmptyState(
          icon: Icons.assignment_outlined,
          title: 'No claims yet',
          message:
              'Food you claim from donors will appear here so '
              'you can follow each pickup.',
          action: FilledButton.icon(
            onPressed: () => context.go('/ngo/discover'),
            icon: const Icon(Icons.explore_outlined),
            label: const Text('Discover Food'),
          ),
        ),
      ];
    }

    return [
      for (final claim in state.claims)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _ClaimCard(
            claim: claim,
            onTap: () {
              context.push(
                '/ngo/claim/${claim.id}',
                extra: claim,
              );
            },
          ),
        ),
    ];
  }

  String _shortError(String error) {
    final text = error.replaceFirst('Exception: ', '');

    return text.length > 120 ? '${text.substring(0, 120)}...' : text;
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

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
            'Loading your claims...',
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

class _ClaimCard extends StatelessWidget {
  const _ClaimCard({
    required this.claim,
    required this.onTap,
  });

  final ClaimModel claim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final listingTitle = claim.listingTitle ?? 'Food Listing';
    final organizationName =
        claim.ngoOrgName ?? 'Organization';

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  const NgoIconTile(
                    icon: Icons.volunteer_activism_outlined,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.start,
                      children: [
                        Text(
                          listingTitle,
                          maxLines: 2,
                          overflow:
                              TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                            letterSpacing: -0.2,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          organizationName,
                          maxLines: 1,
                          overflow:
                              TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ClaimStatusBadge(status: claim.status),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(
                    Icons.calendar_month_outlined,
                    size: 15,
                    color: AppColors.muted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _formatDateTime(
                      claim.proposedPickupTime,
                    ),
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
              if (claim.message != null &&
                  claim.message!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  claim.message!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: AppColors.muted,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment:
                    MainAxisAlignment.end,
                children: const [
                  Text(
                    'View details',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.brandGreen,
                    ),
                  ),
                  SizedBox(width: 4),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: AppColors.brandGreen,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatDateTime(DateTime? dateTime) {
    if (dateTime == null) {
      return 'Pickup time not specified';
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
