import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/core/storage/session_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('saves, reads and clears a session snapshot', () async {
    final store = SessionStore();

    expect(await store.read(), isNull);

    await store.save(
      user: {
        'id': 'user-1',
        'email': 'donor@example.com',
        'fullName': 'Thandi Mokoena',
        'role': 'DONOR',
      },
      hasOrganizationProfile: true,
    );

    final snapshot = await store.read();

    expect(snapshot, isNotNull);
    expect(snapshot!.user['id'], 'user-1');
    expect(snapshot.user['role'], 'DONOR');
    expect(snapshot.hasOrganizationProfile, isTrue);

    await store.clear();

    expect(await store.read(), isNull);
  });

  test('ignores a malformed or incompatible snapshot', () async {
    FlutterSecureStorage.setMockInitialValues({
      'session_snapshot': 'not-json',
    });

    expect(await SessionStore().read(), isNull);

    FlutterSecureStorage.setMockInitialValues({
      'session_snapshot': '{"version":99,"user":{"id":"user-1"},'
          '"hasOrganizationProfile":true}',
    });

    expect(await SessionStore().read(), isNull);

    FlutterSecureStorage.setMockInitialValues({
      'session_snapshot':
          '{"version":1,"user":{},"hasOrganizationProfile":true}',
    });

    expect(await SessionStore().read(), isNull);
  });

  test('a snapshot without a profile keeps the setup-required state', () async {
    final store = SessionStore();

    await store.save(
      user: {
        'id': 'user-2',
        'fullName': 'Hope Kitchen',
        'role': 'NGO',
      },
      hasOrganizationProfile: false,
    );

    final snapshot = await store.read();

    expect(snapshot, isNotNull);
    expect(snapshot!.hasOrganizationProfile, isFalse);
  });
}
