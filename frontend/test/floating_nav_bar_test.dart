import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_rescue_mobile/core/theme/app_theme.dart';
import 'package:food_rescue_mobile/widgets/floating_nav_bar.dart';

const _items = [
  FloatingNavItem(
    icon: Icons.storefront_outlined,
    selectedIcon: Icons.storefront,
    label: 'Listings',
  ),
  FloatingNavItem(
    icon: Icons.volunteer_activism_outlined,
    selectedIcon: Icons.volunteer_activism,
    label: 'Donations',
  ),
  FloatingNavItem(
    icon: Icons.inbox_outlined,
    selectedIcon: Icons.inbox,
    label: 'Claims',
  ),
  FloatingNavItem(
    icon: Icons.notifications_outlined,
    selectedIcon: Icons.notifications,
    label: 'Alerts',
    badgeCount: 3,
  ),
  FloatingNavItem(
    icon: Icons.person_outline,
    selectedIcon: Icons.person,
    label: 'Profile',
  ),
];

Widget _app({
  int selectedIndex = 0,
  List<FloatingNavItem> items = _items,
  ValueChanged<int>? onSelected,
  double textScale = 1,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: Builder(
      builder: (context) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: const SizedBox.expand(),
            bottomNavigationBar: FloatingNavBar(
              items: items,
              selectedIndex: selectedIndex,
              onSelected: onSelected ?? (_) {},
            ),
          ),
        );
      },
    ),
  );
}

void main() {
  testWidgets('renders one destination per item', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey('floating-nav-item-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('floating-nav-item-4')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.storefront), findsOneWidget);
    expect(find.byIcon(Icons.volunteer_activism_outlined), findsOneWidget);
  });

  testWidgets('shows icons only and fills the selected one', (tester) async {
    await tester.pumpWidget(_app(selectedIndex: 2));
    await tester.pumpAndSettle();

    expect(find.text('Claims'), findsNothing);
    expect(find.text('Listings'), findsNothing);
    expect(find.byIcon(Icons.inbox), findsOneWidget);
    expect(find.byIcon(Icons.inbox_outlined), findsNothing);
  });

  testWidgets('tapping a destination reports its index', (tester) async {
    final tapped = <int>[];

    await tester.pumpWidget(
      _app(onSelected: tapped.add),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('floating-nav-item-3')),
    );
    await tester.pumpAndSettle();

    expect(tapped, [3]);
  });

  testWidgets('shows the unread badge and caps large counts', (tester) async {
    await tester.pumpWidget(
      _app(
        items: [
          _items[0],
          _items[1],
          _items[2],
          const FloatingNavItem(
            icon: Icons.notifications_outlined,
            selectedIcon: Icons.notifications,
            label: 'Alerts',
            badgeCount: 120,
          ),
          _items[4],
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('keeps the bar compact instead of filling the screen',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(FloatingNavBar)).height,
      lessThan(120),
    );
  });

  testWidgets('marks the selected destination as selected for a11y',
      (tester) async {
    await tester.pumpWidget(_app(selectedIndex: 1));
    await tester.pumpAndSettle();

    final semantics = tester.widget<Semantics>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Donations' &&
            widget.properties.selected == true,
      ),
    );

    expect(semantics.properties.button, isTrue);
    expect(semantics.properties.selected, isTrue);
  });

  testWidgets('announces the unread count for the alerts destination',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final semantics = tester.widget<Semantics>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Alerts, 3 unread',
      ),
    );

    expect(semantics.properties.label, 'Alerts, 3 unread');
  });

  testWidgets('does not overflow on a 320dp screen with large text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _app(selectedIndex: 1, textScale: 1.3),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.volunteer_activism), findsOneWidget);
  });

  group('shouldShowFloatingNav', () {
    const roots = {
      '/donor/home',
      '/donor/profile',
    };

    test('shows on root destinations', () {
      expect(
        shouldShowFloatingNav(
          location: '/donor/home',
          rootLocations: roots,
        ),
        isTrue,
      );
    });

    test('tolerates a trailing slash', () {
      expect(
        shouldShowFloatingNav(
          location: '/donor/profile/',
          rootLocations: roots,
        ),
        isTrue,
      );
    });

    test('hides on detail and edit screens', () {
      expect(
        shouldShowFloatingNav(
          location: '/donor/profile/edit',
          rootLocations: roots,
        ),
        isFalse,
      );
      expect(
        shouldShowFloatingNav(
          location: '/donor/claim/c1',
          rootLocations: roots,
        ),
        isFalse,
      );
    });

    test('ignores query parameters', () {
      expect(
        shouldShowFloatingNav(
          location: '/donor/home?tab=2',
          rootLocations: roots,
        ),
        isTrue,
      );
    });
  });
}
