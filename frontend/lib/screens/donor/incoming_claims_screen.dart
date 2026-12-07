import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/claim_model.dart';
import '../../providers/claim_provider.dart';

class IncomingClaimsScreen extends ConsumerStatefulWidget {
  const IncomingClaimsScreen({super.key});

  @override
  ConsumerState<IncomingClaimsScreen> createState() =>
      _IncomingClaimsScreenState();
}

class _IncomingClaimsScreenState
    extends ConsumerState<IncomingClaimsScreen> {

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
      appBar: AppBar(
        title: const Text('Incoming Claims'),
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _buildBody(state),
      ),
    );
  }

  Widget _buildBody(ClaimState state) {
    if (state.isLoading && state.claims.isEmpty) {
      return ListView(
        physics: AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: 300),
          Center(
            child: CircularProgressIndicator(),
          ),
        ],
      );
    }

    if (state.error != null && state.claims.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 180),
          const Icon(
            Icons.error_outline,
            size: 56,
          ),
          const SizedBox(height: 16),
          const Center(
            child: Text(
              'Unable to load claims',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              state.error!,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: ElevatedButton(
              onPressed: _refresh,
              child: const Text('Try Again'),
            ),
          ),
        ],
      );
    }

    if (state.claims.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: const [
          SizedBox(height: 180),
          Icon(
            Icons.inbox_outlined,
            size: 64,
          ),
          SizedBox(height: 16),
          Center(
            child: Text(
              'No incoming claims',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          SizedBox(height: 8),
          Center(
            child: Text(
              'When NGOs request your donated food, '
                  'their claims will appear here.',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: state.claims.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final claim = state.claims[index];

        return _ClaimCard(
          claim: claim,
          onTap: () {
            final claimId = claim.id;

            if (claimId == null || claimId.isEmpty) {
              return;
            }

            context.push(
              '/donor/claim/$claimId',
              extra: claim,
            );
          },
        );
      },
    );
  }
}

class _ClaimCard extends StatelessWidget {
  final ClaimModel claim;
  final VoidCallback onTap;

  const _ClaimCard({
    required this.claim,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final status = claim.status.toUpperCase();

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      claim.listingTitle ?? 'Food Listing',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  _StatusChip(status: status),
                ],
              ),

              const SizedBox(height: 12),

              Row(
                children: [
                  const Icon(
                    Icons.business_outlined,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      claim.ngoOrgName ?? 'NGO',
                      style: const TextStyle(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),

              if (claim.quantityKg != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.scale_outlined,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${claim.quantityKg!.toStringAsFixed(1)} kg',
                    ),
                  ],
                ),
              ],

              if (claim.proposedPickupTime != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.schedule_outlined,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _formatDateTime(
                          claim.proposedPickupTime!,
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 12),

              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'View claim →',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();

    final date =
        '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/'
        '${local.year}';

    final time =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';

    return '$date at $time';
  }
}

class _StatusChip extends StatelessWidget {
  final String status;

  const _StatusChip({
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: _backgroundColor(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: _textColor(context),
        ),
      ),
    );
  }

  Color _backgroundColor(BuildContext context) {
    switch (status) {
      case 'APPROVED':
        return Colors.green.withValues(alpha: 0.12);
      case 'REJECTED':
        return Colors.red.withValues(alpha: 0.12);
      case 'COMPLETED':
        return Colors.blue.withValues(alpha: 0.12);
      case 'CANCELLED':
        return Colors.orange.withValues(alpha: 0.12);
      default:
        return Theme.of(context)
            .colorScheme
            .primary
            .withValues(alpha: 0.12);
    }
  }

  Color _textColor(BuildContext context) {
    switch (status) {
      case 'APPROVED':
        return Colors.green.shade700;
      case 'REJECTED':
        return Colors.red.shade700;
      case 'COMPLETED':
        return Colors.blue.shade700;
      case 'CANCELLED':
        return Colors.orange.shade700;
      default:
        return Theme.of(context).colorScheme.primary;
    }
  }
}