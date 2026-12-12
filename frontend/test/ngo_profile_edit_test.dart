import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:food_rescue_mobile/core/theme/app_theme.dart';
import 'package:food_rescue_mobile/models/ngo_model.dart';
import 'package:food_rescue_mobile/providers/ngo_provider.dart';
import 'package:food_rescue_mobile/repositories/ngo_repository.dart';
import 'package:food_rescue_mobile/screens/ngo/edit_profile_screen.dart';
import 'package:food_rescue_mobile/services/api_service.dart';

class _FakeNgoRepository extends NgoRepository {
  _FakeNgoRepository() : super(ApiService());

  String? savedOrgName;
  int updateCalls = 0;

  final NgoModel profile = const NgoModel(
    id: 'ngo-1',
    userId: 'user-1',
    orgName: 'Hope NGO',
    regNumber: 'NGO-001',
    address: '12 Main Road, Johannesburg',
    phone: '+27 11 555 0100',
    contactPerson: 'Lerato Dlamini',
    serviceArea: 'Johannesburg South',
  );

  @override
  Future<NgoModel?> getMyProfile() async => profile;

  @override
  Future<NgoModel> updateProfile({
    required String id,
    required String orgName,
    required String regNumber,
    required String address,
    String? phone,
    String? contactPerson,
    String? serviceArea,
    double? latitude,
    double? longitude,
  }) async {
    updateCalls++;
    savedOrgName = orgName;

    return NgoModel(
      id: id,
      orgName: orgName,
      regNumber: regNumber,
      address: address,
      phone: phone,
      contactPerson: contactPerson,
      serviceArea: serviceArea,
      latitude: latitude,
      longitude: longitude,
    );
  }
}

void main() {
  testWidgets('NGO edits its organisation profile and sees the saved value',
      (tester) async {
    final repository = _FakeNgoRepository();
    final router = GoRouter(
      initialLocation: '/ngo/profile',
      routes: [
        GoRoute(
          path: '/ngo/profile',
          builder: (context, __) {
            return Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => context.push('/ngo/profile/edit'),
                  child: const Text('Open edit'),
                ),
              ),
            );
          },
          routes: [
            GoRoute(
              path: 'edit',
              builder: (_, __) => const NgoEditProfileScreen(),
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ngoRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp.router(
          theme: buildAppTheme(),
          routerConfig: router,
        ),
      ),
    );

    await tester.tap(find.text('Open edit'));
    await tester.pumpAndSettle();

    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Hope NGO'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).first,
      'Hope NGO Updated',
    );

    final saveButton = find.text('Save changes');
    await tester.dragUntilVisible(
      saveButton,
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(repository.updateCalls, 1);
    expect(repository.savedOrgName, 'Hope NGO Updated');
    expect(find.text('Open edit'), findsOneWidget);
  });
}
