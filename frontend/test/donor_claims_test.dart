import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:food_rescue_mobile/core/theme/app_theme.dart';
import 'package:food_rescue_mobile/models/claim_model.dart';
import 'package:food_rescue_mobile/providers/claim_provider.dart';
import 'package:food_rescue_mobile/repositories/claim_repository.dart';
import 'package:food_rescue_mobile/screens/donor/incoming_claim_details_screen.dart';
import 'package:food_rescue_mobile/screens/donor/incoming_claims_screen.dart';
import 'package:food_rescue_mobile/services/api_service.dart';

class _FakeClaimRepository extends ClaimRepository {
  _FakeClaimRepository() : super(ApiService());

  @override
  Future<List<ClaimModel>> getMyClaims({int page = 0, int size = 20}) async {
    return [
      ClaimModel(
        id: 'c1',
        listingTitle: 'Fresh Artisan Bread',
        ngoOrgName: 'Hope NGO',
        status: 'PENDING',
        quantityKg: 2.5,
        category: 'BAKERY',
        proposedPickupTime:
            DateTime.now().add(const Duration(hours: 2)),
        message: 'Can we collect this morning?',
      ),
    ];
  }
}

void main() {
  testWidgets('donor claims screen renders and opens claim details',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/donor/claims',
      routes: [
        GoRoute(
          path: '/donor/claims',
          builder: (_, __) => const IncomingClaimsScreen(),
        ),
        GoRoute(
          path: '/donor/claim/:id',
          builder: (_, state) => IncomingClaimDetailsScreen(
            claim: state.extra! as ClaimModel,
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          claimRepositoryProvider
              .overrideWithValue(_FakeClaimRepository()),
        ],
        child: MaterialApp.router(
          theme: buildAppTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Incoming Claims'), findsOneWidget);
    expect(find.text('Fresh Artisan Bread'), findsOneWidget);
    expect(find.text('Pending'), findsWidgets);

    await tester.tap(find.text('Fresh Artisan Bread'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Claim Details'), findsOneWidget);
    expect(find.text('NGO Request'), findsOneWidget);
    expect(find.text('Hope NGO'), findsWidgets);
  });
}
