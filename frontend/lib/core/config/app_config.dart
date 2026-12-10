class AppConfig {
  const AppConfig._();

  // Android emulator -> host machine.
  // Change this for a physical device or deployed backend.
  // Override at build time with:
  //   flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8080/api/v1
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://192.168.8.253:8080/api/v1',
  );

  static const Duration connectTimeout =
      Duration(seconds: 15);

  static const Duration receiveTimeout =
      Duration(seconds: 30);

  /// Backend origin without the `/api/v1` suffix.
  static String get apiOrigin => Uri.parse(baseUrl).origin;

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
