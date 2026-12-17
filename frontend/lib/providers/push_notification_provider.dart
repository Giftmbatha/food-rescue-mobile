import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/push_notification_service.dart';

/// App-wide push notification service.
///
/// Kept independent of the router; the app widget calls [attachRouter] once
/// the router exists so taps can navigate.
final pushNotificationServiceProvider =
    Provider<PushNotificationService>((ref) {
  return PushNotificationService();
});
