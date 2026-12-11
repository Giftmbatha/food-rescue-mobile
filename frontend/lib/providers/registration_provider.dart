import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Set while the 4-step registration has just finished so the success screen
/// can be shown without the router immediately redirecting to the dashboard.
class RegistrationCompleted extends Notifier<bool> {
  @override
  bool build() => false;

  void markComplete() {
    state = true;
  }

  void reset() {
    state = false;
  }
}

final registrationCompletedProvider =
    NotifierProvider<RegistrationCompleted, bool>(
  RegistrationCompleted.new,
);
