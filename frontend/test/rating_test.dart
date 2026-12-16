import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/models/claim_model.dart';
import 'package:food_rescue_mobile/widgets/rating_stars.dart';

void main() {
  test('ClaimModel parses the rating fields', () {
    final claim = ClaimModel.fromJson({
      'id': 'claim-1',
      'status': 'COMPLETED',
      'canRate': true,
      'myRatingScore': 4,
      'myRatingComment': 'Great pickup',
    });

    expect(claim.canRate, isTrue);
    expect(claim.myRatingScore, 4);
    expect(claim.myRatingComment, 'Great pickup');
  });

  test('ClaimModel defaults to not rateable when fields are absent', () {
    final claim = ClaimModel.fromJson({'id': 'claim-1'});

    expect(claim.canRate, isFalse);
    expect(claim.myRatingScore, isNull);
    expect(claim.myRatingComment, isNull);
  });

  testWidgets('RatingStars fills whole and half stars', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RatingStars(rating: 4.5),
        ),
      ),
    );

    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    expect(find.byIcon(Icons.star_half_rounded), findsOneWidget);
    expect(find.byIcon(Icons.star_border_rounded), findsNothing);
  });
}
