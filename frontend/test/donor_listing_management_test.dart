import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:food_rescue_mobile/core/theme/app_theme.dart';
import 'package:food_rescue_mobile/models/listing_model.dart';
import 'package:food_rescue_mobile/providers/listing_provider.dart';
import 'package:food_rescue_mobile/repositories/listing_repository.dart';
import 'package:food_rescue_mobile/screens/donor/create_listing_screen.dart';
import 'package:food_rescue_mobile/screens/donor/my_donations_screen.dart';
import 'package:food_rescue_mobile/services/api_service.dart';

class _FakeListingRepository extends ListingRepository {
  _FakeListingRepository() : super(ApiService());

  final List<String> deletedIds = [];

  @override
  Future<void> deleteListing(
    String id, {
    String? expectedUpdatedAt,
  }) async {
    deletedIds.add(id);
  }
}

ListingModel _listing() {
  return ListingModel(
    id: 'listing-1',
    donorOrgName: 'E2E Bakery',
    donorOrgType: 'BAKERY',
    title: 'Fresh Artisan Bread',
    category: 'BAKERY',
    quantityKg: 5,
    expiryDate: DateTime.now().add(const Duration(hours: 8)),
    pickupAddress: '12 Main Road, Johannesburg',
    pickupWindow: '09:00 - 12:00',
    status: 'AVAILABLE',
    imageUrls: const [],
    allowPartialClaims: false,
    claimCount: 1,
  );
}

Widget _app({
  required _FakeListingRepository repository,
  required GoRouter router,
}) {
  return ProviderScope(
    overrides: [
      listingRepositoryProvider.overrideWithValue(repository),
      myListingsProvider.overrideWith((ref) => [_listing()]),
    ],
    child: MaterialApp.router(
      theme: buildAppTheme(),
      routerConfig: router,
    ),
  );
}

void main() {
  testWidgets('donor can delete a donation after confirming', (tester) async {
    final repository = _FakeListingRepository();
    final router = GoRouter(
      initialLocation: '/donor/donations',
      routes: [
        GoRoute(
          path: '/donor/donations',
          builder: (_, __) => const MyDonationsScreen(),
        ),
      ],
    );

    await tester.pumpWidget(
      _app(repository: repository, router: router),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fresh Artisan Bread'), findsOneWidget);

    await tester.tap(find.byTooltip('Manage donation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete donation'));
    await tester.pumpAndSettle();

    expect(find.text('Delete donation?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(repository.deletedIds, ['listing-1']);
    expect(find.text('Donation deleted.'), findsOneWidget);
  });

  testWidgets('donor edit action opens a prefilled listing wizard',
      (tester) async {
    final repository = _FakeListingRepository();
    final router = GoRouter(
      initialLocation: '/donor/donations',
      routes: [
        GoRoute(
          path: '/donor/donations',
          builder: (_, __) => const MyDonationsScreen(),
        ),
        GoRoute(
          path: '/donor/edit-listing',
          builder: (_, state) => CreateListingScreen(
            listing: state.extra! as ListingModel,
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      _app(repository: repository, router: router),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Manage donation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit donation'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Editing'), findsOneWidget);
    expect(find.text('Fresh Artisan Bread'), findsOneWidget);
    expect(find.text('Listing details'), findsOneWidget);
  });
}
