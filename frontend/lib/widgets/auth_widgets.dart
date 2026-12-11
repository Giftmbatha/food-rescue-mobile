import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

enum AuthBannerTone { neutral, amber, green }

/// Small informational card used across onboarding, login and registration.
class AuthInfoBanner extends StatelessWidget {
  const AuthInfoBanner({
    super.key,
    required this.message,
    this.title,
    this.icon = Icons.info_outline_rounded,
    this.tone = AuthBannerTone.neutral,
  });

  final String message;
  final String? title;
  final IconData icon;
  final AuthBannerTone tone;

  @override
  Widget build(BuildContext context) {
    final background = switch (tone) {
      AuthBannerTone.neutral => const Color(0xFFF4F7F4),
      AuthBannerTone.amber => AppColors.warningSoft,
      AuthBannerTone.green => AppColors.leafSoft,
    };

    final iconColor = switch (tone) {
      AuthBannerTone.neutral => AppColors.muted,
      AuthBannerTone.amber => AppColors.amber,
      AuthBannerTone.green => AppColors.brandGreen,
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  message,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Registration progress header from the designs.
class AuthStepProgress extends StatelessWidget {
  const AuthStepProgress({
    super.key,
    required this.step,
    required this.totalSteps,
  });

  final int step;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    final percent = (step / totalSteps * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              'REGISTRATION',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
                color: AppColors.brandGreen,
              ),
            ),
            const Spacer(),
            Text(
              '$percent% Complete',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: step / totalSteps,
            minHeight: 6,
            backgroundColor: const Color(0xFFE3E9E3),
            valueColor: const AlwaysStoppedAnimation<Color>(
              AppColors.brandGreen,
            ),
          ),
        ),
      ],
    );
  }
}

/// Selectable card used for the donor / NGO choice and the NGO team role.
class AuthOptionCard extends StatelessWidget {
  const AuthOptionCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.title,
    required this.subtitle,
    this.selected = false,
    this.showChevron = true,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String title;
  final String subtitle;
  final bool selected;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? AppColors.brandGreen
        : const Color(0xFFE4EAE4);

    return Material(
      color: selected
          ? AppColors.leafSoft.withValues(alpha: 0.55)
          : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: borderColor,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: iconBackground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (showChevron)
                Icon(
                  Icons.chevron_right_rounded,
                  color: selected
                      ? AppColors.brandGreen
                      : const Color(0xFF9AA69D),
                )
              else
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: selected
                      ? AppColors.brandGreen
                      : const Color(0xFFB5C0B8),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Label above a form field, matching the designs.
class AuthFieldLabel extends StatelessWidget {
  const AuthFieldLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
      ),
    );
  }
}

/// Green illustration panel with the "Use current location" action.
class AuthLocationBanner extends StatelessWidget {
  const AuthLocationBanner({
    super.key,
    required this.onUseCurrentLocation,
    this.locating = false,
    this.latitude,
    this.longitude,
  });

  final VoidCallback onUseCurrentLocation;
  final bool locating;
  final double? latitude;
  final double? longitude;

  bool get _hasLocation => latitude != null && longitude != null;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: const Color(0xFFDCEBD9),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Icon(
            Icons.location_on_rounded,
            size: 72,
            color: AppColors.brandGreen,
          ),
          Positioned(
            bottom: 14,
            child: Material(
              color: Colors.white,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: locating ? null : onUseCurrentLocation,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (locating)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      else
                        Icon(
                          _hasLocation
                              ? Icons.check_circle_outline_rounded
                              : Icons.my_location_rounded,
                          size: 18,
                          color: AppColors.brandGreen,
                        ),
                      const SizedBox(width: 8),
                      Text(
                        locating
                            ? 'Locating...'
                            : _hasLocation
                                ? 'Location pinned'
                                : 'Use current location',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.brandGreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
