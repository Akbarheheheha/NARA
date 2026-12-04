import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// NARA type system.
/// Space Grotesk: brand + display. Manrope: headings. Inter: body.
/// JetBrains Mono: metadata and timestamps.
/// Uses dynamic getters so switching between Light Luxury Editorial and Dark mode
/// updates all text hierarchies seamlessly.
abstract final class AppTypography {
  // Brand / display
  static TextStyle get brand => GoogleFonts.spaceGrotesk(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: 6,
        color: AppColors.ivory,
      );

  static TextStyle get displayLarge => GoogleFonts.spaceGrotesk(
        fontSize: 40,
        height: 1.06,
        fontWeight: FontWeight.w500,
        letterSpacing: -1.1,
        color: AppColors.ivory,
      );

  static TextStyle get displayMedium => GoogleFonts.spaceGrotesk(
        fontSize: 28,
        height: 1.12,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.7,
        color: AppColors.ivory,
      );

  // Headings
  static TextStyle get headingLarge => GoogleFonts.manrope(
        fontSize: 20,
        height: 1.22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: AppColors.ivory,
      );

  static TextStyle get headingMedium => GoogleFonts.manrope(
        fontSize: 16,
        height: 1.25,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: AppColors.ivory,
      );

  // Body
  static TextStyle get bodyLarge => GoogleFonts.inter(
        fontSize: 15,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: AppColors.ivory,
      );

  static TextStyle get bodyMedium => GoogleFonts.inter(
        fontSize: 13,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: AppColors.secondary,
      );

  // Metadata / timestamps
  static TextStyle get meta => GoogleFonts.jetBrainsMono(
        fontSize: 10.5,
        height: 1.3,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.6,
        color: AppColors.muted,
      );

  static TextStyle get metaStrong => GoogleFonts.jetBrainsMono(
        fontSize: 10.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.9,
        color: AppColors.secondary,
      );

  /// Material text theme mapped onto the NARA scale.
  static TextTheme textTheme() => TextTheme(
        displayLarge: displayLarge,
        displayMedium: displayMedium,
        headlineLarge: headingLarge,
        headlineMedium: headingMedium,
        titleLarge: headingLarge,
        titleMedium: headingMedium,
        bodyLarge: bodyLarge,
        bodyMedium: bodyMedium,
        labelSmall: meta,
      );
}
