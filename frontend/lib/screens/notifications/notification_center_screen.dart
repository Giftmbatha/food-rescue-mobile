import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../models/notification_model.dart';
import '../../providers/notification_provider.dart';

/// In-app notification centre shared by donors and NGOs.
class NotificationCenterScreen extends ConsumerWidget {
  const NotificationCenterScreen({super.key});

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
  ) {
    final notificationsAsync =
        ref.watch(notificationsProvider);

    final hasUnread = notificationsAsync
            .value
            ?.any((n) => !n.isRead) ??
        false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => _refresh(ref),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Mark all as read',
            onPressed: hasUnread
                ? () => _markAllAsRead(context, ref)
                : null,
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: notificationsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(),
        ),
        error: (error, _) => _buildError(
          context,
          ref,
          error,
        ),
        data: (notifications) {
          return RefreshIndicator(
            onRefresh: () => _refresh(ref),
            child: notifications.isEmpty
                ? _buildEmpty(context)
                : ListView.separated(
                    padding:
                        const EdgeInsets.fromLTRB(
                      16,
                      12,
                      16,
                      24,
                    ),
                    physics:
                        const AlwaysScrollableScrollPhysics(),
                    itemCount: notifications.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      return _NotificationCard(
                        notification:
                            notifications[index],
                        onTap: () => _markAsRead(
                          context,
                          ref,
                          notifications[index],
                        ),
                      );
                    },
                  ),
          );
        },
      ),
    );
  }

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(unreadNotificationCountProvider);

    await ref
        .read(notificationsProvider.notifier)
        .refresh();
  }

  Future<void> _markAsRead(
    BuildContext context,
    WidgetRef ref,
    NotificationModel notification,
  ) async {
    try {
      await ref
          .read(notificationsProvider.notifier)
          .markAsRead(notification.id);
    } catch (error) {
      if (!context.mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not mark notification as read: $error',
          ),
        ),
      );
    }
  }

  Future<void> _markAllAsRead(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Mark all as read?'),
          content: const Text(
            'All notifications will be marked as read.',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(true),
              child: const Text('Mark all'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    try {
      await ref
          .read(notificationsProvider.notifier)
          .markAllAsRead();

      if (!context.mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'All notifications marked as read.',
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not mark notifications as read: $error',
          ),
        ),
      );
    }
  }

  Widget _buildEmpty(BuildContext context) {
    final theme = Theme.of(context);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.24,
        ),
        Icon(
          Icons.notifications_none,
          size: 56,
          color: theme.colorScheme.outline,
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            'No notifications yet',
            style: theme.textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 40,
          ),
          child: Text(
            'Updates about your donations and claims will appear here.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildError(
    BuildContext context,
    WidgetRef ref,
    Object error,
  ) {
    final theme = Theme.of(context);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.24,
        ),
        Icon(
          Icons.cloud_off_outlined,
          size: 56,
          color: theme.colorScheme.error,
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            'Could not load notifications',
            style: theme.textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 40,
          ),
          child: Text(
            error.toString(),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: () => _refresh(ref),
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ),
      ],
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.notification,
    required this.onTap,
  });

  final NotificationModel notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unread = !notification.isRead;

    return Card(
      margin: EdgeInsets.zero,
      color: unread
          ? theme.colorScheme.primaryContainer
              .withValues(alpha: 0.35)
          : theme.colorScheme.surfaceContainerLow,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: _iconColor(
                  theme,
                  notification.type,
                ).withValues(alpha: 0.14),
                child: Icon(
                  _iconFor(notification.type),
                  size: 20,
                  color: _iconColor(
                    theme,
                    notification.type,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment:
                          CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            notification.title,
                            style: theme
                                .textTheme.titleSmall
                                ?.copyWith(
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (unread) ...[
                          const SizedBox(width: 8),
                          Padding(
                            padding:
                                const EdgeInsets.only(
                              top: 5,
                            ),
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration:
                                  BoxDecoration(
                                shape:
                                    BoxShape.circle,
                                color: theme
                                    .colorScheme
                                    .primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notification.body,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _formatTimestamp(
                        notification.createdAt,
                      ),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(
                        color:
                            theme.colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _iconFor(String? type) {
    switch (type) {
      case 'CLAIM_RECEIVED':
        return Icons.volunteer_activism;
      case 'CLAIM_APPROVED':
        return Icons.check_circle_outline;
      case 'CLAIM_REJECTED':
        return Icons.cancel_outlined;
      case 'PICKUP_REMINDER':
        return Icons.schedule;
      case 'LISTING_EXPIRED':
        return Icons.timer_off_outlined;
      case 'NEW_LISTING':
        return Icons.campaign_outlined;
      default:
        return Icons.notifications_outlined;
    }
  }

  static Color _iconColor(
    ThemeData theme,
    String? type,
  ) {
    switch (type) {
      case 'CLAIM_APPROVED':
        return Colors.green.shade700;
      case 'CLAIM_REJECTED':
        return theme.colorScheme.error;
      case 'PICKUP_REMINDER':
        return Colors.orange.shade800;
      default:
        return theme.colorScheme.primary;
    }
  }

  static String _formatTimestamp(
    DateTime? createdAt,
  ) {
    if (createdAt == null) {
      return '';
    }

    final local = createdAt.toLocal();
    final difference =
        DateTime.now().difference(local);

    if (difference.inMinutes < 1) {
      return 'Just now';
    }

    if (difference.inHours < 1) {
      return '${difference.inMinutes}m ago';
    }

    if (difference.inDays < 1) {
      return '${difference.inHours}h ago';
    }

    if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    }

    return DateFormat('d MMM, HH:mm').format(local);
  }
}
