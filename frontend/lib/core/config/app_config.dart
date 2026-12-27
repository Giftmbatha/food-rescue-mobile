import 'package:flutter/foundation.dart';

/// Backend environment the app talks to, selected at build time with
/// `--dart-define=APP_ENV=dev|staging|prod`.
enum AppEnvironment {
  dev,
  staging,
  prod,
}

class AppConfig {
  const AppConfig._();

  /// Environment selected at build time:
  ///   flutter run --dart-define=APP_ENV=staging
  static const String _environmentName = String.fromEnvironment('APP_ENV');

  /// Optional full base URL override (including the `/api/v1` suffix):
  ///   flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080/api/v1
  static const String _baseUrlOverride = String.fromEnvironment('API_BASE_URL');

  /// Android emulator -> host machine loopback. Only valid in debug builds.
  static const String devBaseUrl = 'http://10.0.2.2:8080/api/v1';

  /// Staging API. Keep in sync with the staging deployment's `DOMAIN` and the
  /// domain once it is purchased; override with `API_BASE_URL` until then.
  static const String stagingBaseUrl =
      'https://api.staging.foodrescue.co.za/api/v1';

  /// Production API. Keep in sync with the production deployment's `DOMAIN`
  /// and the domain once it is purchased; override with `API_BASE_URL` until
  /// then.
  static const String prodBaseUrl = 'https://api.foodrescue.co.za/api/v1';

  /// Profile and release builds are compiled builds: they default to prod,
  /// require HTTPS and never target the dev environment or a local address.
  /// Debug builds (`flutter run`, `flutter test`) default to dev.
  static const bool _isReleaseBuild = !kDebugMode;

  /// The environment this build targets.
  static final AppEnvironment environment = resolveEnvironment(
    _environmentName,
    isReleaseBuild: _isReleaseBuild,
  );

  /// Base URL of the backend API, without a trailing slash.
  static final String baseUrl = resolveBaseUrl(
    environment: environment,
    override: _baseUrlOverride,
    isReleaseBuild: _isReleaseBuild,
  );

  static const Duration connectTimeout = Duration(seconds: 15);

  static const Duration receiveTimeout = Duration(seconds: 30);

  /// Backend origin without the `/api/v1` suffix.
  static String get apiOrigin => Uri.parse(baseUrl).origin;

  /// Default backend base URL for [environment].
  static String defaultBaseUrl(AppEnvironment environment) {
    return switch (environment) {
      AppEnvironment.dev => devBaseUrl,
      AppEnvironment.staging => stagingBaseUrl,
      AppEnvironment.prod => prodBaseUrl,
    };
  }

  /// Resolves the `APP_ENV` define.
  ///
  /// Unset means [AppEnvironment.dev] in debug builds and
  /// [AppEnvironment.prod] in profile/release builds. Release builds may not
  /// target [AppEnvironment.dev].
  static AppEnvironment resolveEnvironment(
    String name, {
    required bool isReleaseBuild,
  }) {
    final value = name.trim().toLowerCase();
    if (value.isEmpty) {
      return isReleaseBuild ? AppEnvironment.prod : AppEnvironment.dev;
    }

    final environment = switch (value) {
      'dev' => AppEnvironment.dev,
      'staging' => AppEnvironment.staging,
      'prod' => AppEnvironment.prod,
      _ => throw ArgumentError.value(
          name,
          'APP_ENV',
          'Expected dev, staging or prod',
        ),
    };

    if (isReleaseBuild && environment == AppEnvironment.dev) {
      throw StateError(
        'APP_ENV=dev is not allowed in a release build. '
        'Use APP_ENV=staging or APP_ENV=prod.',
      );
    }

    return environment;
  }

  /// Resolves the API base URL from the environment default or [override].
  ///
  /// Release builds require an absolute HTTPS URL on a non-local host.
  static String resolveBaseUrl({
    required AppEnvironment environment,
    required String override,
    required bool isReleaseBuild,
  }) {
    if (isReleaseBuild && environment == AppEnvironment.dev) {
      throw StateError(
        'Dev environment is not allowed in a release build.',
      );
    }

    final raw = override.trim().isNotEmpty
        ? override.trim()
        : defaultBaseUrl(environment);
    final uri = Uri.tryParse(raw);

    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError.value(
        raw,
        'API_BASE_URL',
        'Expected an absolute http(s) URL such as https://api.foodrescue.co.za/api/v1',
      );
    }

    if (isReleaseBuild) {
      if (uri.scheme != 'https') {
        throw StateError(
          'Release builds require an HTTPS API_BASE_URL (got $raw).',
        );
      }
      if (_isLocalHost(uri.host)) {
        throw StateError(
          'Release builds cannot use a local API_BASE_URL (got $raw).',
        );
      }
    }

    return raw.replaceFirst(RegExp(r'/+$'), '');
  }

  /// Whether [host] refers to loopback, a LAN address, or an Android emulator
  /// host alias.
  static bool _isLocalHost(String host) {
    final value = host.toLowerCase();
    if (value == 'localhost' ||
        value == '::1' ||
        value == '0.0.0.0' ||
        value.endsWith('.local')) {
      return true;
    }

    final parts = value.split('.');
    if (parts.length != 4) {
      return false;
    }
    final octets = [for (final part in parts) int.tryParse(part)];
    if (octets.any((octet) => octet == null)) {
      return false;
    }

    final first = octets[0]!;
    final second = octets[1]!;
    return first == 0 ||
        first == 10 ||
        first == 127 ||
        (first == 169 && second == 254) ||
        (first == 192 && second == 168) ||
        (first == 172 && second >= 16 && second <= 31);
  }

  /// Build the public backend URL for a stored image object key.
  static String imageUrlForObjectKey(String objectKey) {
    final encoded = objectKey
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');

    return '$apiOrigin/api/v1/images/view/$encoded';
  }

  /// Resolve an image reference returned by the API.
  ///
  /// Supports absolute URLs, root-relative paths such as
  /// `/api/v1/images/view/listings/abc.jpg`, and raw storage keys.
  static String resolveMediaUrl(String value) {
    final trimmed = value.trim();

    if (trimmed.isEmpty) {
      return '';
    }

    final uri = Uri.tryParse(trimmed);

    if (uri != null && uri.hasScheme) {
      return trimmed;
    }

    if (trimmed.startsWith('/')) {
      return '$apiOrigin$trimmed';
    }

    return imageUrlForObjectKey(trimmed);
  }
}
