import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../models/outbox_model.dart';
import '../providers/sync_provider.dart';
import 'ngo_ui.dart';

/// Shared offline queue UI used by both the donor and NGO sides.
///
/// The queue is backed by the encrypted outbox: each card shows the real
/// queued operation, its sync status/error, and lets the user retry or
/// discard it. Conflict cards (409 STALE_WRITE) keep the server version and
/// offer "Keep server" / "Retry my change".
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
                enabled: state.hasItems,
                child: const Text('Discard all queued changes'),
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
            if (!state.hasItems)
              NgoEmptyState(
                icon: Icons.cloud_done_outlined,
                title: emptyTitle,
                message: emptyMessage,
              )
            else
              for (final item in state.items)
                Padding(
                  key: ValueKey(item.id),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _SyncItemCard(
                    item: item,
                    busy: state.isSyncing,
                    onRetry: () => notifier.retryItem(item.id),
                    onDiscard: () => notifier.discardItem(item.id),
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
    final pending = state.pendingCount;
    final failed = state.failedCount;
    final total = state.totalCount;

    if (total == 0) {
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

    final needsAttention = failed > 0;
    final background = offline || needsAttention
        ? AppColors.warningSoft
        : AppColors.leafSoft;
    final foreground = offline || needsAttention
        ? AppColors.amber
        : AppColors.brandGreen;

    final headline = offline
        ? "You're offline"
        : needsAttention
            ? 'Some changes need attention'
            : "You're back online";

    final parts = <String>[
      if (pending > 0)
        offline
            ? '$pending actions pending sync.'
            : '$pending actions ready to sync.',
      if (failed > 0)
        '$failed failed ${failed == 1 ? 'action needs' : 'actions need'} '
            'review.',
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: offline || needsAttention
                  ? AppColors.gold
                  : AppColors.brandGreen,
              shape: BoxShape.circle,
            ),
            child: Icon(
              offline
                  ? Icons.wifi_off_rounded
                  : needsAttention
                      ? Icons.warning_amber_rounded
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
                  headline,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  parts.isEmpty ? 'Waiting to sync.' : parts.join(' '),
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (foreground == AppColors.brandGreen)
            const Icon(
              Icons.cloud_sync_outlined,
              color: AppColors.brandGreen,
              size: 21,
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
        !state.isOffline && state.pendingCount > 0 && !state.isSyncing;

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
                onPressed: canSync
                    ? () async {
                        final result = await notifier.runSync();

                        if (!context.mounted) return;

                        final message = result.pending == 0 &&
                                result.failed == 0
                            ? 'All pending actions synced.'
                            : result.failed > 0
                                ? '${result.synced} synced, '
                                    '${result.failed} need attention.'
                                : 'Some actions could not sync yet. '
                                    'Check your connection and try again.';

                        ScaffoldMessenger.of(context)
                            .showSnackBar(
                          SnackBar(
                            content: Text(message),
                          ),
                        );
                      }
                    : null,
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
                label: Text(
                  state.isSyncing
                      ? 'Syncing...'
                      : state.hasItems
                          ? 'Sync All'
                          : 'Nothing to sync',
                ),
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
                          final backOnline =
                              await notifier.recheckConnection();

                          if (!context.mounted) return;

                          ScaffoldMessenger.of(context)
                              .showSnackBar(
                            SnackBar(
                              content: Text(
                                backOnline
                                    ? 'Connection restored. Syncing now.'
                                    : 'Still offline. Check your connection.',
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
              'LAST ATTEMPT: '
              '${formatSyncAttempt(state.latestAttemptAt)}',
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

class _SyncItemCard extends StatelessWidget {
  const _SyncItemCard({
    required this.item,
    required this.busy,
    required this.onRetry,
    required this.onDiscard,
  });

  final OutboxItem item;
  final bool busy;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final (icon, background, foreground) = switch (item.category) {
      'claim' => (
          Icons.shopping_bag_outlined,
          AppColors.leafSoft,
          AppColors.brandGreen,
        ),
      'listing' => (
          Icons.inventory_2_outlined,
          AppColors.warningSoft,
          AppColors.amber,
        ),
      'notification' => (
          Icons.notifications_none_rounded,
          AppColors.mist,
          AppColors.muted,
        ),
      'rating' => (
          Icons.star_outline_rounded,
          AppColors.warningSoft,
          AppColors.amber,
        ),
      _ => (
          Icons.person_outline_rounded,
          AppColors.mist,
          AppColors.muted,
        ),
    };

    final failed = item.isFailed;
    final borderColor = failed
        ? AppColors.amber.withValues(alpha: 0.45)
        : AppColors.outline;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
                      item.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _statusLine(item),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: failed
                            ? AppColors.danger
                            : AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _trailingStatus(item),
            ],
          ),
          if (item.isConflict) ...[
            const SizedBox(height: 12),
            _ConflictPanel(
              item: item,
              busy: busy,
              onKeepServer: onDiscard,
              onRetry: onRetry,
            ),
          ] else if (failed) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: busy ? null : onDiscard,
                  child: const Text('Discard'),
                ),
                const SizedBox(width: 4),
                FilledButton.tonalIcon(
                  onPressed: busy ? null : onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ] else if (!item.isSyncing) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: busy ? null : onDiscard,
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('Discard'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _statusLine(OutboxItem item) {
    if (item.isSyncing) {
      return 'Syncing now...';
    }
    if (item.isConflict) {
      return 'Changed on the server since you started editing.';
    }
    if (item.isFailed) {
      final error = item.lastError;
      return error == null || error.isEmpty
          ? 'Could not sync. Review and try again.'
          : error;
    }
    final error = item.lastError;
    if (error != null && error.isNotEmpty) {
      return 'Waiting to retry: $error';
    }
    return item.attempts > 0
        ? 'Waiting to retry (attempt ${item.attempts})'
        : 'Waiting to sync';
  }

  Widget _trailingStatus(OutboxItem item) {
    if (item.isSyncing) {
      return const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (item.isFailed) {
      return const Icon(
        Icons.error_outline_rounded,
        size: 21,
        color: AppColors.danger,
      );
    }
    return const Icon(
      Icons.cloud_upload_outlined,
      size: 21,
      color: AppColors.amber,
    );
  }
}

class _ConflictPanel extends StatelessWidget {
  const _ConflictPanel({
    required this.item,
    required this.busy,
    required this.onKeepServer,
    required this.onRetry,
  });

  final OutboxItem item;
  final bool busy;
  final VoidCallback onKeepServer;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final server = item.conflictPayload;
    final serverTitle = server?['title']?.toString();
    final updatedAt = _shortTimestamp(server?['updatedAt']?.toString());
    final quantity = server?['quantityKg'];
    final summaryParts = <String>[
      if (serverTitle != null && serverTitle.isNotEmpty) '"$serverTitle"',
      if (quantity != null) '${_formatKg(quantity)} kg',
      if (updatedAt != null) 'updated $updatedAt',
    ];
    final summary =
        summaryParts.isEmpty ? 'The latest server copy is cached.' : summaryParts.join(' · ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Conflict: keeping the server version',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton.tonal(
                onPressed: busy ? null : onKeepServer,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Keep server version'),
              ),
              OutlinedButton(
                onPressed: busy ? null : onRetry,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Retry my change'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String? _shortTimestamp(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final normalized = raw.replaceFirst('T', ' ');
    return normalized.length > 19
        ? normalized.substring(0, 19)
        : normalized;
  }

  String _formatKg(Object value) {
    final number = value is num ? value.toDouble() : double.tryParse('$value');
    if (number == null) return value.toString();
    return number % 1 == 0
        ? number.toStringAsFixed(0)
        : number.toStringAsFixed(1);
  }
}
