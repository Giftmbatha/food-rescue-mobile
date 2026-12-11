import 'package:flutter/material.dart';

/// Brand palette taken from the Food Rescue design references.
class AppColors {
  const AppColors._();

  /// Deep forest green used for the splash and primary actions.
  static const Color brandGreen = Color(0xFF11522F);

  /// Darker shade for pressed states and deep text on light accents.
  static const Color brandGreenDark = Color(0xFF0B3D22);

  /// Medium leaf green used for the splash arrow button and highlights.
  static const Color leaf = Color(0xFF6EAD51);

  /// Light leaf green used for the splash headline accent.
  static const Color leafAccent = Color(0xFF8CCB6E);

  /// Pale green used for selected chips and soft containers.
  static const Color leafSoft = Color(0xFFE1F1D4);

  /// Amber from the logo tile; used for warning-style cards.
  static const Color amber = Color(0xFF995408);

  /// Brighter amber used for expiry pills and urgency accents.
  static const Color gold = Color(0xFFF0A536);

  /// App background used by the design's auth and dashboard screens.
  static const Color mint = Color(0xFFEDF6EF);

  /// Soft neutral used for search fields and recessed rows.
  static const Color mist = Color(0xFFF3F6F3);

  static const Color surface = Color(0xFFFFFFFF);

  /// Primary text colour.
  static const Color ink = Color(0xFF14201A);

  /// Secondary text colour.
  static const Color muted = Color(0xFF5E6B62);

  /// Hairline borders on cards and text fields.
  static const Color outline = Color(0xFFDDE5DE);

  static const Color danger = Color(0xFFB3261E);

  /// Soft red background used by destructive and urgent notices.
  static const Color dangerSoft = Color(0xFFFCEBEA);

  /// Soft amber background used by informational notices.
  static const Color warningSoft = Color(0xFFFDF3E2);
}
