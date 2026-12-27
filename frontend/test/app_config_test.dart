import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/core/config/app_config.dart';

void main() {
  group('AppConfig.resolveEnvironment', () {
    test('debug builds default to dev when APP_ENV is unset', () {
      expect(
        AppConfig.resolveEnvironment('', isReleaseBuild: false),
        AppEnvironment.dev,
      );
    });

    test('release builds default to prod when APP_ENV is unset', () {
      expect(
        AppConfig.resolveEnvironment('   ', isReleaseBuild: true),
        AppEnvironment.prod,
      );
    });

    test('accepts dev, staging and prod case-insensitively', () {
      expect(
        AppConfig.resolveEnvironment(' DEV ', isReleaseBuild: false),
        AppEnvironment.dev,
      );
      expect(
        AppConfig.resolveEnvironment('Staging', isReleaseBuild: false),
        AppEnvironment.staging,
      );
      expect(
        AppConfig.resolveEnvironment('prod', isReleaseBuild: false),
        AppEnvironment.prod,
      );
    });

    test('rejects unknown environment names', () {
      expect(
        () => AppConfig.resolveEnvironment('qa', isReleaseBuild: false),
        throwsArgumentError,
      );
    });

    test('release builds may target staging or prod', () {
      expect(
        AppConfig.resolveEnvironment('staging', isReleaseBuild: true),
        AppEnvironment.staging,
      );
      expect(
        AppConfig.resolveEnvironment('prod', isReleaseBuild: true),
        AppEnvironment.prod,
      );
    });

    test('release builds may not target dev', () {
      expect(
        () => AppConfig.resolveEnvironment('dev', isReleaseBuild: true),
        throwsStateError,
      );
    });
  });

  group('AppConfig.resolveBaseUrl', () {
    test('uses the environment defaults', () {
      expect(
        AppConfig.resolveBaseUrl(
          environment: AppEnvironment.dev,
          override: '',
          isReleaseBuild: false,
        ),
        'http://10.0.2.2:8080/api/v1',
      );
      expect(
        AppConfig.resolveBaseUrl(
          environment: AppEnvironment.staging,
          override: '',
          isReleaseBuild: true,
        ),
        'https://api.staging.foodrescue.co.za/api/v1',
      );
      expect(
        AppConfig.resolveBaseUrl(
          environment: AppEnvironment.prod,
          override: '',
          isReleaseBuild: true,
        ),
        'https://api.foodrescue.co.za/api/v1',
      );
    });

    test('API_BASE_URL overrides the environment default', () {
      expect(
        AppConfig.resolveBaseUrl(
          environment: AppEnvironment.prod,
          override: ' https://api.example.org/api/v1 ',
          isReleaseBuild: true,
        ),
        'https://api.example.org/api/v1',
      );
      expect(
        AppConfig.resolveBaseUrl(
          environment: AppEnvironment.dev,
          override: 'http://192.168.1.20:8080/api/v1/',
          isReleaseBuild: false,
        ),
        'http://192.168.1.20:8080/api/v1',
      );
    });

    test('rejects relative and non-http(s) URLs', () {
      for (final invalid in [
        '/api/v1',
        'api.example.org/api/v1',
        'ftp://api.example.org/api/v1',
        'https://',
      ]) {
        expect(
          () => AppConfig.resolveBaseUrl(
            environment: AppEnvironment.dev,
            override: invalid,
            isReleaseBuild: false,
          ),
          throwsA(anyOf(isA<ArgumentError>(), isA<StateError>())),
          reason: 'expected "$invalid" to be rejected',
        );
      }
    });

    test('debug builds allow plain HTTP on the emulator or LAN', () {
      expect(
        AppConfig.resolveBaseUrl(
          environment: AppEnvironment.dev,
          override: 'http://10.0.2.2:8080/api/v1',
          isReleaseBuild: false,
        ),
        'http://10.0.2.2:8080/api/v1',
      );
    });

    test('release builds reject plain HTTP overrides', () {
      expect(
        () => AppConfig.resolveBaseUrl(
          environment: AppEnvironment.prod,
          override: 'http://api.foodrescue.co.za/api/v1',
          isReleaseBuild: true,
        ),
        throwsStateError,
      );
    });

    test('release builds reject dev even with an HTTPS override', () {
      expect(
        () => AppConfig.resolveBaseUrl(
          environment: AppEnvironment.dev,
          override: 'https://api.foodrescue.co.za/api/v1',
          isReleaseBuild: true,
        ),
        throwsStateError,
      );
    });

    test('release builds reject local and private hosts over HTTPS', () {
      for (final host in [
        'localhost',
        '127.0.0.1',
        '10.0.2.2',
        '192.168.8.253',
        '172.16.0.5',
        '169.254.1.1',
        'printer.local',
        '[::1]',
      ]) {
        expect(
          () => AppConfig.resolveBaseUrl(
            environment: AppEnvironment.prod,
            override: 'https://$host:8443/api/v1',
            isReleaseBuild: true,
          ),
          throwsStateError,
          reason: 'expected "$host" to be rejected in release',
        );
      }
    });

    test('release builds accept public HTTPS hosts', () {
      expect(
        AppConfig.resolveBaseUrl(
          environment: AppEnvironment.prod,
          override: 'https://api.foodrescue.co.za/api/v1',
          isReleaseBuild: true,
        ),
        'https://api.foodrescue.co.za/api/v1',
      );
      expect(
        AppConfig.resolveBaseUrl(
          environment: AppEnvironment.staging,
          override: 'https://api.staging.foodrescue.co.za/api/v1',
          isReleaseBuild: true,
        ),
        'https://api.staging.foodrescue.co.za/api/v1',
      );
    });
  });

  group('AppConfig runtime values', () {
    test('baseUrl is normalised and apiOrigin has no API path', () {
      expect(AppConfig.baseUrl, isNot(endsWith('/')));
      expect(
        AppConfig.apiOrigin,
        Uri.parse(AppConfig.baseUrl).origin,
      );
      expect(AppConfig.apiOrigin, isNot(contains('/api/v1')));
    });
  });
}
