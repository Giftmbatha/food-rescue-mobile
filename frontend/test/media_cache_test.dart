import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/services/media_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('media cache uses bounded age and size limits', () {
    expect(MediaCache.cacheKey, 'foodRescueMediaCache');
    expect(MediaCache.stalePeriod, const Duration(days: 14));
    expect(MediaCache.maxCacheObjects, 200);
  });

  test('stores, reads and removes cached media files', () async {
    await MediaCache.clear();

    final url = 'https://cdn.example.com/listings/bread-1.jpg';
    final bytes = Uint8List.fromList([1, 2, 3, 4, 5, 6]);

    expect(
      await MediaCache.instance.getFileFromCache(url, ignoreMemCache: true),
      isNull,
    );

    final stored = await MediaCache.instance.putFile(
      url,
      bytes,
      key: url,
      fileExtension: 'jpg',
    );

    expect(await stored.exists(), isTrue);

    final cached =
        await MediaCache.instance.getFileFromCache(url, ignoreMemCache: true);
    expect(cached, isNotNull);
    expect(await cached!.file.readAsBytes(), bytes);

    await MediaCache.instance.removeFile(url);
    expect(
      await MediaCache.instance.getFileFromCache(url, ignoreMemCache: true),
      isNull,
    );
    expect(await stored.exists(), isFalse);
  });

  test('clear empties every cached media file', () async {
    await MediaCache.clear();

    final first = await MediaCache.instance.putFile(
      'https://cdn.example.com/listings/bread-2.jpg',
      Uint8List.fromList([9, 8, 7]),
      key: 'https://cdn.example.com/listings/bread-2.jpg',
      fileExtension: 'jpg',
    );
    final second = await MediaCache.instance.putFile(
      'https://cdn.example.com/listings/bread-3.jpg',
      Uint8List.fromList([6, 5, 4]),
      key: 'https://cdn.example.com/listings/bread-3.jpg',
      fileExtension: 'jpg',
    );

    expect(await first.exists(), isTrue);
    expect(await second.exists(), isTrue);

    await MediaCache.clear();

    expect(await first.exists(), isFalse);
    expect(await second.exists(), isFalse);
    expect(
      await MediaCache.instance.getFileFromCache(
        'https://cdn.example.com/listings/bread-2.jpg',
        ignoreMemCache: true,
      ),
      isNull,
    );
  });
}
