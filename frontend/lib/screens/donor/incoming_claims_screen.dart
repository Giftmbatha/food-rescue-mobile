import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/claim_model.dart';
import '../../providers/claim_provider.dart';
import '../../widgets/ngo_ui.dart';

enum _ClaimFilter { all, pending, approved, completed }

class IncomingClaimsScreen extends ConsumerStatefulWidget {
  const IncomingClaimsScreen({super.key});

  @override
  ConsumerState<IncomingClaimsScreen> createState() =>
      _IncomingClaimsScreenState();
}

class _IncomingClaimsScreenState
    extends ConsumerState<IncomingClaimsScreen> {
  _ClaimFilter _filter = _ClaimFilter.all;

  @override
  void initState() {
    super.initState();

    Future.microtask(() {
      if (!mounted) return;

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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Incoming Claims',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: AppColors.ink,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Review requests from NGOs and approve pickups.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: _refresh,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildFilters(),
              const SizedBox(height: 18),
              ..._buildContent(state),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _filterPill(_ClaimFilter.all, 'All'),
          const SizedBox(width: 8),
          _filterPill(_ClaimFilter.pending, 'Pending'),
          const SizedBox(width: 8),
          _filterPill(_ClaimFilter.approved, 'Approved'),
          const SizedBox(width: 8),
          _filterPill(_ClaimFilter.completed, 'Completed'),
        ],
      ),
    );
  }

  Widget _filterPill(_ClaimFilter filter, String label) {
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
            horizontal: 16,
            vertical: 8,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent(ClaimState state) {
    if (state.isLoading && state.claims.isEmpty) {
      return const [_ClaimsLoadingCard()];
    }

    if (state.error != null && state.claims.isEmpty) {
      return [
        NgoEmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load claims',
          message: _shortError(state.error!),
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
      return const [
        NgoEmptyState(
          icon: Icons.inbox_outlined,
          title: 'No incoming claims',
          message:
              'When NGOs request your donated food, their claims will '
              'appear here for you to review.',
        ),
      ];
    }

    final visible = state.claims.where(_matchesFilter).toList();

    if (visible.isEmpty) {
      return [
        NgoEmptyState(
          icon: Icons.filter_alt_off_outlined,
          title: 'Nothing in this view',
          message:
              'You have no ${_filterLabel().toLowerCase()} claims right '
              'now. Try another filter.',
          iconBackground: AppColors.mist,
          iconColor: AppColors.muted,
          action: OutlinedButton(
            onPressed: () =>
                setState(() => _filter = _ClaimFilter.all),
            child: const Text('Show all claims'),
          ),
        ),
      ];
    }

    return [
      for (final claim in visible)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _ClaimCard(
            claim: claim,
            onTap: () => _openClaim(claim),
          ),
        ),
    ];
  }

  bool _matchesFilter(ClaimModel claim) {
    final status = claim.status.toUpperCase();

    switch (_filter) {
      case _ClaimFilter.pending:
        return status == 'PENDING';
      case _ClaimFilter.approved:
        return status == 'APPROVED';
      case _ClaimFilter.completed:
        return status == 'COMPLETED';
      case _ClaimFilter.all:
        return true;
    }
  }

  String _filterLabel() {
    switch (_filter) {
      case _ClaimFilter.pending:
        return 'Pending';
      case _ClaimFilter.approved:
        return 'Approved';
      case _ClaimFilter.completed:
        return 'Completed';
      case _ClaimFilter.all:
        return 'Incoming';
    }
  }

  String _shortError(String error) {
    final text = error.replaceFirst('Exception: ', '');

    return text.length > 160 ? '${text.substring(0, 160)}...' : text;
  }

  void _openClaim(ClaimModel claim) {
    final claimId = claim.id;

    if (claimId == null || claimId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This claim is missing an ID and cannot be opened.'),
        ),
      );
      return;
    }

    context.push(
      '/donor/claim/$claimId',
      extra: claim,
    );
  }
}

class _ClaimsLoadingCard extends StatelessWidget {
  const _ClaimsLoadingCard();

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
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          SizedBox(height: 12),
          Text(
            'Loading incoming claims...',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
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
    final ngoName = claim.ngoOrgName ?? 'NGO';
    final initial = ngoName.isEmpty ? 'N' : ngoName[0].toUpperCase();

    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.outline),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AppColors.leafSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initial,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.brandGreen,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          claim.listingTitle ?? 'Food Listing',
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
                        const SizedBox(height: 3),
                        Text(
                          ngoName,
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
                  const SizedBox(width: 8),
                  ClaimStatusBadge(status: claim.status),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (claim.quantityKg != null)
                    NgoPill(
                      label:
                          '${_quantityLabel(claim.quantityKg!)} kg',
                      icon: Icons.scale_outlined,
                      background: AppColors.mint,
                      foreground: AppColors.brandGreen,
                    ),
                  if (claim.proposedPickupTime != null)
                    NgoPill(
                      label: _formatDateTime(
                        claim.proposedPickupTime!,
                      ),
                      icon: Icons.schedule_rounded,
                      background: AppColors.mist,
                      foreground: AppColors.muted,
                    ),
                ],
              ),
              if (claim.message != null &&
                  claim.message!.trim().isNotEmpty) ...[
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
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    claim.status.toUpperCase() == 'PENDING'
                        ? 'Review claim'
                        : 'View details',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.brandGreen,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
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

  String _quantityLabel(double quantity) {
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();

    final date =
        '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}';

    final time =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';

    return '$date · $time';
  }
}
