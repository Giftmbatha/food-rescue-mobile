import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/repositories/auth_repository.dart';
import 'package:food_rescue_mobile/services/api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'logout discards both tokens without calling the backend',
    () async {
      SharedPreferences.setMockInitialValues({
        'access_token': 'access-token-value',
        'refresh_token': 'refresh-token-value',
      });

      var requestCount = 0;

      final api = ApiService(
        client: MockClient((request) async {
          requestCount++;
          return http.Response('{}', 200);
        }),
        tokenStorage: TokenStorage(),
      );

      await AuthRepository(api).logout();

      expect(requestCount, 0);
      expect(await api.accessToken, isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('refresh_token'), isNull);
    },
  );
}
