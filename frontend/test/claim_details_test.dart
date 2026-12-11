import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/models/claim_model.dart';
import 'package:food_rescue_mobile/screens/ngo/claim_details_screen.dart';

void main() {
  testWidgets(
    'NGO claim details shows the pickup location and navigation action',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: ClaimDetailsScreen(
              claim: const ClaimModel(
                id: 'claim-1',
                listingTitle: 'Fresh Bread',
                status: 'APPROVED',
                pickupAddress: '12 Main Road, Johannesburg',
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.text('Pickup Location'), findsOneWidget);
      expect(
        find.text('12 Main Road, Johannesburg'),
        findsOneWidget,
      );
      expect(find.text('Navigate'), findsOneWidget);
    },
  );
}
