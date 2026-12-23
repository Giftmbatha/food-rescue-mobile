import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:food_rescue_mobile/core/storage/cache_key_storage.dart';
import 'package:food_rescue_mobile/services/local_cache_service.dart';

import 'support/cache_test_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('food_rescue_cache_test');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('opens an encrypted per-user database and reopens it with the key',
      () async {
    final service = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );
    addTearDown(service.close);

    await service.setActiveUser('user-1');
    final cache = await service.current;

    expect(cache, isNotNull);
    await cache!.replaceAvailableListings([
      listingJson(id: 'l-1', title: 'Secret Soup Kitchen'),
    ]);

    final file = File(
      p.join(tempDir.path, 'food_rescue_cache_user-1.sqlite'),
    );
    expect(await file.exists(), isTrue);

    // The database file must not contain plaintext cached content.
    final bytes = await file.readAsBytes();
    final asText = String.fromCharCodes(bytes);
    expect(asText.contains('Secret Soup Kitchen'), isFalse);
    expect(asText.contains('Fresh Bread'), isFalse);

    final key = await CacheKeyStorage().keyForUser('user-1');
    expect(CacheKeyStorage.isValidKey(key), isTrue);

    await service.close();
    expect(await service.current, isNull);

    // Reopening with the persisted key reads the cached data back.
    final reopened = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );
    addTearDown(reopened.close);

    await reopened.setActiveUser('user-1');
    final reopenedCache = await reopened.current;

    expect(reopenedCache, isNotNull);
    final listings = await reopenedCache!.getAvailableListings();
    expect(listings!.single.title, 'Secret Soup Kitchen');
    expect(listings.single.updatedAt, DateTime.parse('2026-12-20T10:05:00'));
  });

  test('persists the outbox inside the encrypted database', () async {
    final service = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );
    addTearDown(service.close);

    await service.setActiveUser('user-1');
    final cache = await service.current;
    await cache!.enqueueOutbox(
      operation: 'listing_create',
      entityId: 'local-listing-1',
      tempId: 'local-listing-1',
      label: 'Publish listing: Secret Outbox Kitchen',
      payload: {
        'body': {'title': 'Secret Outbox Kitchen'},
      },
      idempotencyKey: 'key-outbox',
    );

    final file = File(
      p.join(tempDir.path, 'food_rescue_cache_user-1.sqlite'),
    );
    final bytes = await file.readAsBytes();
    final asText = String.fromCharCodes(bytes);
    expect(asText.contains('Secret Outbox Kitchen'), isFalse);
    expect(asText.contains('key-outbox'), isFalse);

    await service.close();
    final reopened = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );
    addTearDown(reopened.close);

    await reopened.setActiveUser('user-1');
    final reopenedCache = await reopened.current;
    final items = await reopenedCache!.getOutboxItems();
    expect(items, hasLength(1));
    expect(items.single.label, 'Publish listing: Secret Outbox Kitchen');
    expect(items.single.tempId, 'local-listing-1');
    expect(items.single.idempotencyKey, 'key-outbox');
    expect(items.single.payload['body'], {'title': 'Secret Outbox Kitchen'});
  });

  test('refuses to open a database with the wrong key', () async {
    final service = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );

    await service.setActiveUser('user-1');
    final cache = await service.current;
    await cache!.replaceAvailableListings([listingJson(id: 'l-1')]);
    await service.close();

    // Simulate a lost/reset secure-storage key: a new key is generated.
    FlutterSecureStorage.setMockInitialValues({
      'cache_db_key_user-1': CacheKeyStorage.generateKey(),
    });

    final wrongKeyService = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );
    addTearDown(wrongKeyService.close);

    await expectLater(
      wrongKeyService.setActiveUser('user-1'),
      throwsA(anything),
    );
    expect(await wrongKeyService.current, isNull);
  });

  test('switching users opens separate encrypted databases', () async {
    final service = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );
    addTearDown(service.close);

    await service.setActiveUser('user-1');
    final firstCache = await service.current;
    await firstCache!.replaceAvailableListings([
      listingJson(id: 'l-1', title: 'User One Bread'),
    ]);

    await service.setActiveUser('user-2');
    final secondCache = await service.current;

    expect(secondCache, isNotNull);
    expect(await secondCache!.getAvailableListings(), isNull);

    await secondCache.replaceAvailableListings([
      listingJson(id: 'l-2', title: 'User Two Bread'),
    ]);

    expect(
      File(p.join(tempDir.path, 'food_rescue_cache_user-1.sqlite')).existsSync(),
      isTrue,
    );
    expect(
      File(p.join(tempDir.path, 'food_rescue_cache_user-2.sqlite')).existsSync(),
      isTrue,
    );

    await service.setActiveUser('user-1');
    final backToFirst = await service.current;
    expect(
      (await backToFirst!.getAvailableListings())!.single.title,
      'User One Bread',
    );

    await service.setActiveUser(null);
    expect(service.cache, isNull);
    expect(await service.current, isNull);
  });
}
