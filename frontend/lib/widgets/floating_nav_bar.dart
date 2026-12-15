import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// One destination shown in the [FloatingNavBar].
@immutable
class FloatingNavItem {
  const FloatingNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badgeCount;

  bool get hasBadge => badgeCount > 0;

  String get semanticLabel => hasBadge ? '$label, $badgeCount unread' : label;
}

/// Floating capsule navigation used by the donor and NGO shells.
///
/// Icons only: the selected destination sits in a filled circular pill while
/// the other destinations stay as plain circular icon targets. Labels are
/// exposed through tooltips and screen-reader semantics.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  })  : assert(items.length > 1),
        assert(
          selectedIndex >= 0 && selectedIndex < items.length,
          'selectedIndex must point at an existing destination',
        );

  final List<FloatingNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const double _barHeight = 64;
  static const double _sideMargin = 12;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        _sideMargin,
        4,
        _sideMargin,
        12 + bottomInset,
      ),
      // A bottomNavigationBar slot receives loose height constraints. The
      // explicit height keeps the bar from expanding over the whole screen.
      child: SizedBox(
        height: _barHeight,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(_barHeight / 2),
                border: Border.all(color: AppColors.outline),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1F14201A),
                    blurRadius: 22,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var index = 0; index < items.length; index++)
                      Expanded(
                        child: _NavDestination(
                          item: items[index],
                          index: index,
                          selected: selectedIndex == index,
                          duration: duration,
                          onTap: () => onSelected(index),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavDestination extends StatelessWidget {
  const _NavDestination({
    required this.item,
    required this.index,
    required this.selected,
    required this.duration,
    required this.onTap,
  });

  final FloatingNavItem item;
  final int index;
  final bool selected;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? Colors.white : AppColors.muted;

    return Semantics(
      button: true,
      selected: selected,
      label: item.semanticLabel,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        child: InkWell(
          key: ValueKey('floating-nav-item-$index'),
          onTap: onTap,
          child: Center(
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: selected ? AppColors.brandGreen : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: _NavIcon(
                  item: item,
                  selected: selected,
                  foreground: foreground,
                  duration: duration,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavIcon extends StatelessWidget {
  const _NavIcon({
    required this.item,
    required this.selected,
    required this.foreground,
    required this.duration,
  });

  final FloatingNavItem item;
  final bool selected;
  final Color foreground;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final icon = AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: Icon(
        selected ? item.selectedIcon : item.icon,
        key: ValueKey(selected),
        size: 22,
        color: foreground,
      ),
    );

    if (!item.hasBadge) {
      return icon;
    }

    return Badge(
      backgroundColor: selected ? Colors.white : AppColors.brandGreen,
      textColor: selected ? AppColors.brandGreen : Colors.white,
      label: Text(
        item.badgeCount > 99 ? '99+' : '${item.badgeCount}',
      ),
      child: icon,
    );
  }
}

/// Whether the floating navigation should be visible at [location].
///
/// It is shown only on the root page of each shell branch. Detail, claim,
/// create, edit, and sync screens get the full height instead.
bool shouldShowFloatingNav({
  required String location,
  required Set<String> rootLocations,
}) {
  final path = Uri.tryParse(location)?.path ?? location;
  final normalized = path.length > 1 && path.endsWith('/')
      ? path.substring(0, path.length - 1)
      : path;

  return rootLocations.contains(normalized);
}
