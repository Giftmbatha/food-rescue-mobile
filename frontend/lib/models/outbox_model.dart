/// Outbox operation names stored in the encrypted local database.
class OutboxOperation {
  const OutboxOperation._();

  static const listingCreate = 'listing_create';
  static const listingUpdate = 'listing_update';
  static const listingDelete = 'listing_delete';

  static const claimCreate = 'claim_create';
  static const claimCancel = 'claim_cancel';
  static const claimApprove = 'claim_approve';
  static const claimReject = 'claim_reject';
  static const claimComplete = 'claim_complete';

  static const ratingCreate = 'rating_create';

  static const donorProfileUpdate = 'donor_profile_update';
  static const ngoProfileUpdate = 'ngo_profile_update';

  static const notificationRead = 'notification_read';
  static const notificationReadAll = 'notification_read_all';
}

/// Lifecycle states for a queued operation.
class OutboxStatus {
  const OutboxStatus._();

  /// Waiting for its next sync attempt.
  static const pending = 'pending';

  /// Currently being sent by the sync coordinator.
  static const syncing = 'syncing';

  /// Permanently rejected (4xx) or stale conflict; awaits user action.
  static const failed = 'failed';
}

/// Machine-readable error codes understood by the sync coordinator/UI.
class OutboxErrorCode {
  const OutboxErrorCode._();

  static const staleWrite = 'STALE_WRITE';
  static const preconditionRequired = 'PRECONDITION_REQUIRED';
  static const network = 'NETWORK_ERROR';
  static const server = 'SERVER_ERROR';
  static const dependency = 'DEPENDENCY_NOT_SYNCED';
  static const unknown = 'UNKNOWN_ERROR';
}

/// A persisted outbox entry as exposed to the app layer.
class OutboxItem {
  final String id;
  final String operation;
  final String? entityId;
  final String? tempId;
  final String label;
  final Map<String, dynamic> payload;
  final String idempotencyKey;
  final String status;
  final int attempts;
  final String? lastError;
  final String? errorCode;
  final Map<String, dynamic>? conflictPayload;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? attemptedAt;
  final DateTime? nextAttemptAt;

  const OutboxItem({
    required this.id,
    required this.operation,
    this.entityId,
    this.tempId,
    required this.label,
    required this.payload,
    required this.idempotencyKey,
    required this.status,
    required this.attempts,
    this.lastError,
    this.errorCode,
    this.conflictPayload,
    required this.createdAt,
    required this.updatedAt,
    this.attemptedAt,
    this.nextAttemptAt,
  });

  bool get isPending => status == OutboxStatus.pending;

  bool get isSyncing => status == OutboxStatus.syncing;

  bool get isFailed => status == OutboxStatus.failed;

  /// A 409 stale write that kept the server version for review.
  bool get isConflict =>
      isFailed && errorCode == OutboxErrorCode.staleWrite;

  /// UI grouping used for the leading icon.
  String get category {
    if (operation.startsWith('listing_')) {
      return 'listing';
    }
    if (operation.startsWith('claim_')) {
      return 'claim';
    }
    if (operation.startsWith('notification_')) {
      return 'notification';
    }
    if (operation.startsWith('rating_')) {
      return 'rating';
    }
    return 'profile';
  }

  Map<String, dynamic> get body {
    final value = payload['body'];
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  Map<String, String> get query {
    final value = payload['query'];
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item.toString()),
      );
    }
    return <String, String>{};
  }

  List<String> get localImages {
    final value = payload['localImages'];
    if (value is List) {
      return value.map((item) => item.toString()).toList();
    }
    return const [];
  }

  List<String> get imageCaptions {
    final value = payload['imageCaptions'];
    if (value is List) {
      return value.map((item) => item.toString()).toList();
    }
    return const [];
  }

  bool get preconditionRetried => payload['preconditionRetried'] == true;

  OutboxItem copyWith({
    String? entityId,
    Map<String, dynamic>? payload,
    String? status,
    int? attempts,
    String? lastError,
    String? errorCode,
    Map<String, dynamic>? conflictPayload,
    DateTime? updatedAt,
    DateTime? attemptedAt,
    DateTime? nextAttemptAt,
    bool clearError = false,
    bool clearConflict = false,
    bool clearNextAttemptAt = false,
  }) {
    return OutboxItem(
      id: id,
      operation: operation,
      entityId: entityId ?? this.entityId,
      tempId: tempId,
      label: label,
      payload: payload ?? this.payload,
      idempotencyKey: idempotencyKey,
      status: status ?? this.status,
      attempts: attempts ?? this.attempts,
      lastError: clearError ? null : (lastError ?? this.lastError),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      conflictPayload: clearConflict
          ? null
          : (conflictPayload ?? this.conflictPayload),
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      attemptedAt: attemptedAt ?? this.attemptedAt,
      nextAttemptAt: clearNextAttemptAt
          ? null
          : (nextAttemptAt ?? this.nextAttemptAt),
    );
  }
}
