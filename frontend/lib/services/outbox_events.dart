import 'dart:async';

/// Broadcast signal fired whenever the durable outbox changes.
///
/// Repositories enqueue writes and the sync coordinator drains them; both are
/// plain services, so a lightweight event stream keeps the Riverpod sync UI in
/// step without coupling the services to the widget tree.
class OutboxEvents {
  OutboxEvents._();

  static final StreamController<void> _controller =
      StreamController<void>.broadcast();

  static Stream<void> get changes => _controller.stream;

  static void notifyChanged() {
    if (!_controller.isClosed) {
      _controller.add(null);
    }
  }
}
