import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// The amber Food Rescue mark used on the onboarding, login and
/// registration screens.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.235;

    return Semantics(
      image: true,
      label: 'Food Rescue logo',
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius + 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Image.asset(
            'assets/images/food-rescue-logo.PNG',
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
          ),
        ),
      ),
    );
  }
}

/// Compact logo + wordmark used in the NGO app headers.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.logoSize = 30});

  final double logoSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(logoSize * 0.28),
          child: Image.asset(
            'assets/images/food-rescue-logo.PNG',
            width: logoSize,
            height: logoSize,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
          ),
        ),
        const SizedBox(width: 8),
        const Text(
          'Food Rescue',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: AppColors.brandGreen,
          ),
        ),
      ],
    );
  }
}
