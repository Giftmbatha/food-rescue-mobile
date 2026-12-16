import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Five-star display with half-star support.
///
/// Used by the claim rating card and the profile rating summary so the star
/// treatment stays identical everywhere.
class RatingStars extends StatelessWidget {
  const RatingStars({
    super.key,
    required this.rating,
    this.size = 18,
  });

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    final value = rating.clamp(0, 5).toDouble();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        final filled = value >= index + 1;
        final half =
            !filled && value > index && value - index >= 0.5;

        return Icon(
          filled
              ? Icons.star_rounded
              : half
                  ? Icons.star_half_rounded
                  : Icons.star_border_rounded,
          size: size,
          color: AppColors.gold,
        );
      }),
    );
  }
}

/// Compact stars + average/count line for profile screens.
class RatingSummary extends StatelessWidget {
  const RatingSummary({
    super.key,
    required this.average,
    required this.count,
  });

  final double average;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.outline),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          RatingStars(rating: average),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              count == 0
                  ? 'No ratings yet'
                  : '${average.toStringAsFixed(1)} from '
                      '$count rating${count == 1 ? '' : 's'}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
