import 'package:drift/drift.dart';

part 'app_database.g.dart';

/// Cached listing rows, keyed by cache bucket (`available`, `mine`, `nearby`).
///
/// [payload] holds the raw JSON object returned by the API so models can be
/// reconstructed exactly. The scalar columns exist for offline filtering and
/// ordering without decoding every payload.
class CachedListings extends Table {
  TextColumn get bucket => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  TextColumn get status => text().withDefault(const Constant('AVAILABLE'))();
  TextColumn get category => text().withDefault(const Constant(''))();
  IntColumn get expiryAt => integer().nullable()();
  IntColumn get createdAt => integer().nullable()();
  IntColumn get updatedAt => integer().nullable()();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();

  @override
  Set<Column> get primaryKey => {bucket, id};
}

/// Cached claims belonging to the signed-in user.
class CachedClaims extends Table {
  TextColumn get id => text()();
  TextColumn get payload => text()();
  TextColumn get status => text().withDefault(const Constant('PENDING'))();
  IntColumn get createdAt => integer().nullable()();
  IntColumn get updatedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Cached notification history and read state.
class CachedNotifications extends Table {
  TextColumn get id => text()();
  TextColumn get payload => text()();
  BoolColumn get isRead => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer().nullable()();
  IntColumn get updatedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Cached profile/stat payloads (`donor_profile`, `donor_stats`,
/// `ngo_profile`, `ngo_stats`, `user`).
class CachedProfiles extends Table {
  TextColumn get kind => text()();
  TextColumn get payload => text().nullable()();
  IntColumn get updatedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {kind};
}

/// Key/value cache metadata: last sync time, snapshot version, nearby query,
/// per-dataset cache timestamps and unread count.
class SyncMetadataRows extends Table {
  TextColumn get key => text()();
  TextColumn get value => text().nullable()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Durable offline write queue (outbox).
///
/// Rows are processed oldest-first by [position]. [idempotencyKey] is generated
/// once when the user action is queued and reused on every retry so the server
/// can de-duplicate requests that actually succeeded before a timeout.
class OutboxQueueRows extends Table {
  TextColumn get id => text()();
  IntColumn get position => integer()();
  TextColumn get operation => text()();
  TextColumn get entityId => text().nullable()();
  TextColumn get tempId => text().nullable()();
  TextColumn get label => text()();
  TextColumn get payload => text()();
  TextColumn get idempotencyKey => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  TextColumn get errorCode => text().nullable()();
  TextColumn get conflictPayload => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get attemptedAt => integer().nullable()();
  IntColumn get nextAttemptAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    CachedListings,
    CachedClaims,
    CachedNotifications,
    CachedProfiles,
    SyncMetadataRows,
    OutboxQueueRows,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
        },
        onUpgrade: (m, from, to) async {
          // Version 2 adds the durable outbox queue. Existing read-cache tables
          // are unchanged, and outbox data must survive upgrades.
          if (from < 2) {
            await m.createTable(outboxQueueRows);
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}
