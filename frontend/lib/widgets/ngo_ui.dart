import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Shared branding pieces for the NGO screens.
///
/// The NGO designs use white cards on a mint background, soft icon tiles and
/// pill-shaped chips. Keeping those pieces here stops the individual screens
/// from drifting apart.

String formatCategoryLabel(String value) {
  return value
      .replaceAll('_', ' ')
      .split(' ')
      .where((word) => word.isNotEmpty)
      .map(
        (word) =>
            word[0].toUpperCase() +
            word.substring(1).toLowerCase(),
      )
      .join(' ');
}

String formatClaimStatus(String status) {
  switch (status.toUpperCase()) {
    case 'PENDING':
      return 'Pending';
    case 'APPROVED':
      return 'Approved';
    case 'REJECTED':
      return 'Rejected';
    case 'COMPLETED':
      return 'Completed';
    case 'CANCELLED':
      return 'Cancelled';
    default:
      return formatCategoryLabel(status);
  }
}

Color claimStatusColor(String status) {
  switch (status.toUpperCase()) {
    case 'APPROVED':
    case 'COMPLETED':
      return AppColors.brandGreen;
    case 'PENDING':
      return AppColors.amber;
    case 'REJECTED':
      return AppColors.danger;
    case 'CANCELLED':
    default:
      return AppColors.muted;
  }
}

Color claimStatusBackground(String status) {
  switch (status.toUpperCase()) {
    case 'APPROVED':
    case 'COMPLETED':
      return AppColors.leafSoft;
    case 'PENDING':
      return AppColors.warningSoft;
    case 'REJECTED':
      return AppColors.dangerSoft;
    case 'CANCELLED':
    default:
      return AppColors.mist;
  }
}

IconData claimStatusIcon(String status) {
  switch (status.toUpperCase()) {
    case 'APPROVED':
      return Icons.check_circle_outline_rounded;
    case 'COMPLETED':
      return Icons.task_alt_rounded;
    case 'REJECTED':
      return Icons.cancel_outlined;
    case 'CANCELLED':
      return Icons.block_outlined;
    case 'PENDING':
    default:
      return Icons.hourglass_empty_rounded;
  }
}

/// Expiry / urgency information derived from a listing's expiry date.
class ListingUrgency {
  const ListingUrgency._({
    required this.remaining,
    required this.label,
    required this.progress,
    required this.color,
  });

  factory ListingUrgency.from(DateTime expiry) {
    final remaining = expiry.difference(DateTime.now());
    final expired = remaining.isNegative;

    if (expired) {
      return const ListingUrgency._(
        remaining: Duration.zero,
        label: 'Expired',
        progress: 0,
        color: AppColors.danger,
      );
    }

    final hours = remaining.inMinutes / 60;
    final urgent = hours <= 6;

    final label = switch (hours) {
      < 1 => 'Expires in ${remaining.inMinutes}m',
      < 24 => 'Expires in ${remaining.inHours}h',
      _ => 'Expires in ${remaining.inDays}d',
    };

    // Short-lived listings read as urgent with a partially filled amber bar,
    // while healthier listings show a full leaf-green bar.
    return ListingUrgency._(
      remaining: remaining,
      label: label,
      progress: urgent ? 0.7 : 1,
      color: urgent ? AppColors.gold : AppColors.leaf,
    );
  }

  final Duration remaining;
  final String label;
  final double progress;
  final Color color;

  bool get isUrgent =>
      !remaining.isNegative && remaining.inHours < 6;

  String get freshnessLabel => isUrgent ? 'Urgent' : 'Good';
}

class ExpiryPill extends StatelessWidget {
  const ExpiryPill({super.key, required this.urgency});

  final ListingUrgency urgency;

  @override
  Widget build(BuildContext context) {
    final expired = urgency.remaining == Duration.zero;
    final foreground =
        expired ? Colors.white : AppColors.brandGreenDark;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: expired ? AppColors.danger : AppColors.gold,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: 14,
            color: foreground,
          ),
          const SizedBox(width: 5),
          Text(
            urgency.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class FreshnessBar extends StatelessWidget {
  const FreshnessBar({super.key, required this.urgency});

  final ListingUrgency urgency;

  @override
  Widget build(BuildContext context) {
    final statusColor = urgency.remaining == Duration.zero
        ? AppColors.danger
        : urgency.isUrgent
            ? AppColors.amber
            : AppColors.brandGreen;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              'Freshness Level',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.muted,
              ),
            ),
            const Spacer(),
            Text(
              urgency.freshnessLabel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: statusColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            value: urgency.progress,
            minHeight: 6,
            backgroundColor: const Color(0xFFE7EDE7),
            valueColor: AlwaysStoppedAnimation<Color>(
              urgency.color,
            ),
          ),
        ),
      ],
    );
  }
}

class ClaimStatusBadge extends StatelessWidget {
  const ClaimStatusBadge({
    super.key,
    required this.status,
    this.large = false,
  });

  final String status;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final color = claimStatusColor(status);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: large ? 14 : 10,
        vertical: large ? 8 : 6,
      ),
      decoration: BoxDecoration(
        color: claimStatusBackground(status),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            claimStatusIcon(status),
            size: large ? 16 : 14,
            color: color,
          ),
          const SizedBox(width: 5),
          Text(
            formatClaimStatus(status),
            style: TextStyle(
              fontSize: large ? 13 : 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// White, hairline-bordered card used for grouped content.
class NgoSectionCard extends StatelessWidget {
  const NgoSectionCard({
    super.key,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(16),
    required this.children,
  });

  final String? title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.outline),
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    title!,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 14),
          ],
          ...children,
        ],
      ),
    );
  }
}

/// Icon tile + label + value, used inside [NgoSectionCard].
class NgoInfoRow extends StatelessWidget {
  const NgoInfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.iconColor = AppColors.brandGreen,
    this.iconBackground = AppColors.mint,
    this.note,
    this.noteColor = AppColors.amber,
    this.trailing,
    this.padding = const EdgeInsets.only(bottom: 14),
  });

  final IconData icon;
  final String label;
  final String value;
  final Color iconColor;
  final Color iconBackground;
  final String? note;
  final Color noteColor;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: iconBackground,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value.isEmpty ? 'Not provided' : value,
                  style: const TextStyle(
                    fontSize: 14.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: AppColors.ink,
                  ),
                ),
                if (note != null && note!.trim().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    note!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: noteColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Small rounded label used for categories and hints.
class NgoPill extends StatelessWidget {
  const NgoPill({
    super.key,
    required this.label,
    this.icon,
    this.background = AppColors.mist,
    this.foreground = AppColors.ink,
    this.borderColor,
  });

  final String label;
  final IconData? icon;
  final Color background;
  final Color foreground;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 7,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
        border: borderColor == null
            ? null
            : Border.all(color: borderColor!),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

/// Rounded square icon used in list rows and stat tiles.
class NgoIconTile extends StatelessWidget {
  const NgoIconTile({
    super.key,
    required this.icon,
    this.size = 44,
    this.foreground = AppColors.brandGreen,
    this.background = AppColors.leafSoft,
  });

  final IconData icon;
  final double size;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(icon, size: size * 0.5, color: foreground),
    );
  }
}

/// Shared empty / error state for the NGO lists.
class NgoEmptyState extends StatelessWidget {
  const NgoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.iconColor = AppColors.brandGreen,
    this.iconBackground = AppColors.leafSoft,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final Color iconColor;
  final Color iconBackground;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 32,
      ),
      child: Column(
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: iconBackground,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 34, color: iconColor),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: AppColors.muted,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 20),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Page header used by the NGO tab screens.
class NgoTabHeader extends StatelessWidget {
  const NgoTabHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing = const [],
  });

  final String title;
  final String subtitle;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
        ...trailing,
      ],
    );
  }
}
