import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/models/listing_model.dart';
import 'package:food_rescue_mobile/screens/ngo/listing_details_screen.dart';

void main() {
  testWidgets('NGO listing details show the donor contact person and phone',
      (tester) async {
    final listing = ListingModel(
      id: 'listing-1',
      donorOrgName: 'E2E Bakery',
      donorOrgType: 'BAKERY',
      donorContactPerson: 'Thabo Mokoena',
      donorPhone: '+27 11 555 0199',
      title: 'Fresh Artisan Bread',
      category: 'BAKERY',
      quantityKg: 5,
      expiryDate: DateTime.now().add(const Duration(hours: 8)),
      pickupAddress: '12 Main Road, Johannesburg',
      pickupWindow: '09:00 - 12:00',
      status: 'AVAILABLE',
      imageUrls: const [],
      allowPartialClaims: false,
      claimCount: 0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ListingDetailsScreen(listing: listing),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Donor contact'), findsOneWidget);
    expect(find.text('Thabo Mokoena'), findsOneWidget);
    expect(find.text('+27 11 555 0199'), findsOneWidget);
    expect(find.byTooltip('Call donor'), findsOneWidget);
  });
}
