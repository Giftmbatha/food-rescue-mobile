import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/storage/token_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  test('saves, reads and clears tokens in secure storage', () async {
    final storage = TokenStorage();

    await storage.saveTokens(
      accessToken: 'a1',
      refreshToken: 'r1',
    );

    expect(await storage.accessToken, 'a1');
    expect(await storage.refreshToken, 'r1');

    await storage.clear();

    expect(await storage.accessToken, isNull);
    expect(await storage.refreshToken, isNull);
  });

  test(
    'migrates tokens from shared prefs and removes the legacy copy',
    () async {
      SharedPreferences.setMockInitialValues({
        'access_token': 'legacy-access',
        'refresh_token': 'legacy-refresh',
      });

      final storage = TokenStorage();

      expect(await storage.accessToken, 'legacy-access');
      expect(await storage.refreshToken, 'legacy-refresh');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), isNull);
      expect(prefs.getString('refresh_token'), isNull);

      // Secure storage now owns them.
      const secure = FlutterSecureStorage();
      expect(
        await secure.read(key: 'access_token'),
        'legacy-access',
      );
      expect(
        await secure.read(key: 'refresh_token'),
        'legacy-refresh',
      );
    },
  );

  test(
    'migration does not overwrite tokens already in secure storage',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'access_token': 'secure-access',
        'refresh_token': 'secure-refresh',
      });
      SharedPreferences.setMockInitialValues({
        'access_token': 'legacy-access',
        'refresh_token': 'legacy-refresh',
      });

      final storage = TokenStorage();

      expect(await storage.accessToken, 'secure-access');
      expect(await storage.refreshToken, 'secure-refresh');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), isNull);
    },
  );

  test(
    'expireSession clears tokens and emits on sessionExpired',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'access_token': 'a1',
        'refresh_token': 'r1',
      });
      final storage = TokenStorage();

      final events = <void>[];
      final subscription = storage.sessionExpired.listen(events.add);

      await storage.expireSession();
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(await storage.accessToken, isNull);
      expect(await storage.refreshToken, isNull);

      await subscription.cancel();
    },
  );
}
