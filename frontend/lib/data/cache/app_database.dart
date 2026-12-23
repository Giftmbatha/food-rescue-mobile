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

@DriftDatabase(
  tables: [
    CachedListings,
    CachedClaims,
    CachedNotifications,
    CachedProfiles,
    SyncMetadataRows,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
        },
        onUpgrade: (m, from, to) async {
          // Cache data is replaceable, so future cache schema versions can
          // recreate tables here instead of writing data migrations.
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}

