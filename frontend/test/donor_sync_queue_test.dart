import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/core/theme/app_theme.dart';
import 'package:food_rescue_mobile/screens/donor/sync_queue_screen.dart';

void main() {
  testWidgets('donor offline queue shows donor-specific queued changes',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const DonorSyncQueueScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Offline & Sync'), findsOneWidget);
    expect(find.text('Update: Fresh Artisan Bread'), findsOneWidget);
    expect(find.text('List: 10kg Apples'), findsOneWidget);
    expect(find.text('Retry Connection'), findsOneWidget);
  });
}
