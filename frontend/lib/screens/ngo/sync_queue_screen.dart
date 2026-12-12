import 'package:flutter/material.dart';

import '../../providers/sync_provider.dart';
import '../../widgets/sync_queue_view.dart';

/// Offline actions waiting to be synced on the NGO side.
class SyncQueueScreen extends StatelessWidget {
  const SyncQueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SyncQueueView(
      provider: syncQueueProvider,
      title: 'Sync Queue',
      emptyTitle: 'Nothing waiting to sync',
      emptyMessage:
          'Actions you take offline will appear here until the connection '
          'is restored.',
    );
  }
}
