import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../providers/sync_provider.dart';
import 'ngo_ui.dart';

/// Shared offline queue UI used by both the donor and NGO sides.
///
/// The queue is a local prototype until the offline persistence layer and
/// backend sync endpoint are added. Each role passes its own provider so the
/// seeded prototype actions stay relevant.
class SyncQueueView extends ConsumerWidget {
  const SyncQueueView({
    super.key,
    required this.provider,
    required this.title,
    required this.emptyTitle,
    required this.emptyMessage,
  });

  final NotifierProvider<SyncQueueNotifier, SyncQueueState> provider;
  final String title;
  final String emptyTitle;
  final String emptyMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: Text(title),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Sync options',
            onSelected: (value) {
              if (value == 'clear') {
                notifier.clear();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'clear',
                enabled: state.items.isNotEmpty,
                child: const Text('Clear queue'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            _buildStatusBanner(state),
            const SizedBox(height: 20),
            if (state.items.isEmpty)
              NgoEmptyState(
                icon: Icons.cloud_done_outlined,
                title: emptyTitle,
                message: emptyMessage,
              )
            else
              for (final action in state.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _SyncActionCard(
                    action: action,
                    online: !state.isOffline,
                  ),
                ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomBar(
        context,
        state,
        notifier,
      ),
    );
  }

  Widget _buildStatusBanner(SyncQueueState state) {
    final offline = state.isOffline;
    final count = state.pendingCount;

    if (count == 0) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.leafSoft,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const NgoIconTile(
              icon: Icons.cloud_done_outlined,
              foreground: AppColors.brandGreen,
              background: Colors.white,
              size: 42,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offline ? "You're offline" : "You're online",
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Everything is synced.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: offline
            ? AppColors.warningSoft
            : AppColors.leafSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: offline
                  ? AppColors.gold
                  : AppColors.brandGreen,
              shape: BoxShape.circle,
            ),
            child: Icon(
              offline
                  ? Icons.wifi_off_rounded
                  : Icons.wifi_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  offline ? "You're offline" : "You're back online",
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  offline
                      ? '$count actions pending sync.'
                      : '$count actions ready to sync.',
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
    );
  }

  Widget _buildBottomBar(
    BuildContext context,
    SyncQueueState state,
    SyncQueueNotifier notifier,
  ) {
    final canSync =
        !state.isOffline && state.items.isNotEmpty;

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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 50,
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: state.isSyncing || !canSync
                    ? null
                    : () async {
                        final synced =
                            await notifier.syncAll();

                        if (!context.mounted) return;

                        if (synced) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(
                            const SnackBar(
                              content: Text(
                                'All pending actions synced.',
                              ),
                            ),
                          );
                        }
                      },
                style: FilledButton.styleFrom(
                  disabledBackgroundColor:
                      const Color(0xFFE8ECE8),
                  disabledForegroundColor: AppColors.muted,
                ),
                icon: state.isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 19),
                label: const Text('Sync All'),
              ),
            ),
            if (state.isOffline) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 50,
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: state.isSyncing
                      ? null
                      : () async {
                          await notifier.retryConnection();

                          if (!context.mounted) return;

                          ScaffoldMessenger.of(context)
                              .showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Connection restored. You can sync now.',
                              ),
                            ),
                          );
                        },
                  icon: const Icon(Icons.wifi_rounded, size: 19),
                  label: const Text('Retry Connection'),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'LAST ATTEMPT: ${state.lastAttempt}',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SyncActionCard extends StatelessWidget {
  const _SyncActionCard({
    required this.action,
    required this.online,
  });

  final SyncAction action;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final (icon, background, foreground) = switch (action.type) {
      SyncActionType.claim => (
          Icons.shopping_bag_outlined,
          AppColors.leafSoft,
          AppColors.brandGreen,
        ),
      SyncActionType.listing => (
          Icons.inventory_2_outlined,
          AppColors.warningSoft,
          AppColors.amber,
        ),
      SyncActionType.profile => (
          Icons.person_outline_rounded,
          AppColors.mist,
          AppColors.muted,
        ),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outline),
      ),
      child: Row(
        children: [
          NgoIconTile(
            icon: icon,
            background: background,
            foreground: foreground,
            size: 42,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  action.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  action.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            online
                ? Icons.cloud_sync_outlined
                : Icons.cloud_upload_outlined,
            size: 21,
            color: online
                ? AppColors.brandGreen
                : AppColors.amber,
          ),
        ],
      ),
    );
  }
}
