import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/core/storage/cache_key_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('generates and persists a 256-bit key per user', () async {
    final storage = CacheKeyStorage();

    final first = await storage.keyForUser('user-1');

    expect(CacheKeyStorage.isValidKey(first), isTrue);
    expect(first, hasLength(64));
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(first), isTrue);

    final repeated = await storage.keyForUser('user-1');
    expect(repeated, first);

    final otherUser = await storage.keyForUser('user-2');
    expect(otherUser, isNot(first));
    expect(CacheKeyStorage.isValidKey(otherUser), isTrue);

    const secure = FlutterSecureStorage();
    expect(await secure.read(key: 'cache_db_key_user-1'), first);
    expect(await secure.read(key: 'cache_db_key_user-2'), otherUser);
  });

  test('replaces a corrupted stored key with a fresh generated key', () async {
    FlutterSecureStorage.setMockInitialValues({
      'cache_db_key_user-1': 'not-a-valid-key',
    });

    final storage = CacheKeyStorage();
    final key = await storage.keyForUser('user-1');

    expect(CacheKeyStorage.isValidKey(key), isTrue);
    expect(key, isNot('not-a-valid-key'));

    const secure = FlutterSecureStorage();
    expect(await secure.read(key: 'cache_db_key_user-1'), key);
  });

  test('deleteKeyForUser and deleteAll only remove cache keys', () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'keep-me',
      'cache_db_key_user-1': CacheKeyStorage.generateKey(),
      'cache_db_key_user-2': CacheKeyStorage.generateKey(),
    });

    final storage = CacheKeyStorage();
    await storage.deleteKeyForUser('user-1');

    const secure = FlutterSecureStorage();
    expect(await secure.read(key: 'cache_db_key_user-1'), isNull);
    expect(await secure.read(key: 'cache_db_key_user-2'), isNotNull);
    expect(await secure.read(key: 'access_token'), 'keep-me');

    await storage.deleteAll();

    expect(await secure.read(key: 'cache_db_key_user-2'), isNull);
    expect(await secure.read(key: 'access_token'), 'keep-me');
  });

  test('generated keys are unique', () {
    final keys = {
      for (var i = 0; i < 25; i++) CacheKeyStorage.generateKey(),
    };

    expect(keys, hasLength(25));
    expect(keys.every(CacheKeyStorage.isValidKey), isTrue);
  });
}
