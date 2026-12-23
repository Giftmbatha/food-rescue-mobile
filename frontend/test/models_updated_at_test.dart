import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/models/claim_model.dart';
import 'package:food_rescue_mobile/models/donor_model.dart';
import 'package:food_rescue_mobile/models/listing_model.dart';
import 'package:food_rescue_mobile/models/ngo_model.dart';
import 'package:food_rescue_mobile/models/notification_model.dart';
import 'package:food_rescue_mobile/models/user_model.dart';

import 'support/cache_test_data.dart';

void main() {
  test('listing parses updatedAt and tolerates its absence', () {
    final listing = ListingModel.fromJson(listingJson());
    expect(listing.updatedAt, DateTime.parse('2026-12-20T10:05:00'));

    final legacy = ListingModel.fromJson(listingJson(updatedAt: null));
    expect(legacy.updatedAt, isNull);
  });

  test('claim parses updatedAt and tolerates its absence', () {
    final claim = ClaimModel.fromJson(claimJson());
    expect(claim.updatedAt, DateTime.parse('2026-12-21T09:05:00'));

    final legacy = ClaimModel.fromJson(claimJson(updatedAt: null));
    expect(legacy.updatedAt, isNull);
  });

  test('notification parses updatedAt and tolerates its absence', () {
    final notification = NotificationModel.fromJson(notificationJson());
    expect(
      notification.updatedAt,
      DateTime.parse('2026-12-21T09:00:00'),
    );

    final legacy =
        NotificationModel.fromJson(notificationJson(updatedAt: null));
    expect(legacy.updatedAt, isNull);
  });

  test('profiles and user parse updatedAt', () {
    final donor = DonorModel.fromJson(donorProfileJson());
    expect(donor.updatedAt, DateTime.parse('2026-12-20T10:05:00'));

    final ngo = NgoModel.fromJson(ngoProfileJson());
    expect(ngo.updatedAt, DateTime.parse('2026-12-20T11:05:00'));

    final user = UserModel.fromJson(userJson());
    expect(user.updatedAt, DateTime.parse('2026-12-20T10:05:00'));
  });
}
