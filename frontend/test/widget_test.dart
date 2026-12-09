import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/widgets/listing_image.dart';

void main() {
  testWidgets(
    'ListingImage shows a placeholder when there are no images',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ListingImage(
              imageUrls: [],
              width: 80,
              height: 80,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.fastfood_outlined), findsOneWidget);
    },
  );

  testWidgets(
    'ListingImage shows an error placeholder for a broken image',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListingImage(
              imageUrls: const ['http://127.0.0.1:1/does-not-exist.jpg'],
              width: 80,
              height: 80,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    },
  );
}
