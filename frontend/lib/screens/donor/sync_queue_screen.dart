import 'package:flutter/material.dart';

import '../../providers/sync_provider.dart';
import '../../widgets/sync_queue_view.dart';

/// Donor-facing offline queue backed by the encrypted outbox.
class DonorSyncQueueScreen extends StatelessWidget {
  const DonorSyncQueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SyncQueueView(
      provider: donorSyncQueueProvider,
      title: 'Offline & Sync',
      emptyTitle: 'All caught up',
      emptyMessage:
          'Donation changes you make offline will wait here until you are '
          'back online.',
    );
  }
}
