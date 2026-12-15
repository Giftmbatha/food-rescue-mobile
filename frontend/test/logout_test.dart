import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/repositories/auth_repository.dart';
import 'package:food_rescue_mobile/services/api_service.dart';
import 'package:food_rescue_mobile/widgets/logout_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'logout discards both tokens without calling the backend',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({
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

      const secure = FlutterSecureStorage();
      expect(await secure.read(key: 'access_token'), isNull);
      expect(await secure.read(key: 'refresh_token'), isNull);
    },
  );

  testWidgets(
    'app bar logout action asks for confirmation first',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: LogoutIconButton(),
            ),
          ),
        ),
      );

      await tester.tap(find.byTooltip('Log out'));
      await tester.pumpAndSettle();

      expect(find.text('Log out?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Log out?'), findsNothing);
    },
  );
}
