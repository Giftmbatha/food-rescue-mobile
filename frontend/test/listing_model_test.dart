import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/core/config/app_config.dart';
import 'package:food_rescue_mobile/models/listing_model.dart';

/// Payload shape returned by GET /api/v1/listings/active.
Map<String, dynamic> listingJson(Object? imageUrls) {
  return {
    'id': 'be33991c-a999-4314-87e6-02673c305c77',
    'donorOrgName': 'E2E Bakery',
    'donorOrgType': 'BAKERY',
    'title': 'E2E Fresh Bread',
    'description': 'Baked this morning',
    'category': 'BAKERY',
    'quantityKg': 5.0,
    'expiryDate': '2026-12-11T17:48:59',
    'pickupAddress': '12 Main Road, Johannesburg',
    'pickupLatitude': -26.2041,
    'pickupLongitude': 28.0473,
    'pickupWindow': '09:00 - 12:00',
    'status': 'AVAILABLE',
    'imageUrls': imageUrls,
    'pickupNotes': null,
    'allowPartialClaims': false,
    'createdAt': '2026-12-09T17:48:59',
    'claimCount': 0,
  };
}

const objectKey =
    'listings/e92ed066-d254-48c3-adb2-5c14991d117c.png';

void main() {
  group('ListingModel donor contact', () {
    test('reads the donor contact person and phone', () {
      final json = listingJson(const []);
      json['donorContactPerson'] = 'Thabo Mokoena';
      json['donorPhone'] = '+27 11 555 0199';

      final model = ListingModel.fromJson(json);

      expect(model.donorContactPerson, 'Thabo Mokoena');
      expect(model.donorPhone, '+27 11 555 0199');
    });

    test('treats missing or blank contact details as null', () {
      final json = listingJson(const []);
      json['donorContactPerson'] = '   ';

      final model = ListingModel.fromJson(json);

      expect(model.donorContactPerson, isNull);
      expect(model.donorPhone, isNull);
    });
  });

  group('ListingModel image URLs', () {
    test('uses the stable backend url and resolves it against the API', () {
      final model = ListingModel.fromJson(listingJson([
        {
          'objectKey': objectKey,
          'url': '/api/v1/images/view/$objectKey',
          'presignedUrl': 'http://localhost:9000/foodrescue-images/$objectKey',
          'caption': 'E2E photo',
          'displayOrder': 0,
        }
      ]));

      expect(
        model.imageUrls,
        ['${AppConfig.apiOrigin}/api/v1/images/view/$objectKey'],
      );
    });

    test('falls back to the presigned url when url is absent', () {
      final model = ListingModel.fromJson(listingJson([
        {
          'objectKey': objectKey,
          'presignedUrl': 'http://localhost:9000/foodrescue-images/$objectKey',
          'caption': null,
          'displayOrder': 0,
        }
      ]));

      expect(
        model.imageUrls,
        ['http://localhost:9000/foodrescue-images/$objectKey'],
      );
    });

    test('builds a proxy url from an object key when no url is present', () {
      final model = ListingModel.fromJson(listingJson([
        {
          'objectKey': objectKey,
          'caption': null,
          'displayOrder': 0,
        }
      ]));

      expect(
        model.imageUrls,
        ['${AppConfig.apiOrigin}/api/v1/images/view/$objectKey'],
      );
    });

    test('accepts plain string entries', () {
      final model = ListingModel.fromJson(
        listingJson(const ['http://example.com/photo.jpg']),
      );

      expect(model.imageUrls, ['http://example.com/photo.jpg']);
    });

    test('returns no images for a listing without photos', () {
      final model = ListingModel.fromJson(listingJson(const []));

      expect(model.imageUrls, isEmpty);
    });

    test('returns no images when imageUrls is missing', () {
      final model = ListingModel.fromJson(listingJson(null));

      expect(model.imageUrls, isEmpty);
    });

    test('drops duplicates and empty entries', () {
      final model = ListingModel.fromJson(listingJson([
        {
          'url': '/api/v1/images/view/$objectKey',
          'objectKey': objectKey,
        },
        {
          'url': '/api/v1/images/view/$objectKey',
          'objectKey': objectKey,
        },
        {'url': '   '},
      ]));

      expect(
        model.imageUrls,
        ['${AppConfig.apiOrigin}/api/v1/images/view/$objectKey'],
      );
    });
  });
}
