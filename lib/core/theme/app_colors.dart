import 'package:material_ui/material_ui.dart';

/// NARA color tokens.
/// Default mode: Light Luxury Editorial (Warm Ivory background, deep charcoal ink).
/// Dark mode remains available through Appearance settings.
abstract final class AppColors {
  static bool _isDark = false;

  static bool get isDark => _isDark;

  static void setDark(bool value) {
    _isDark = value;
  }

  // Light Luxury Editorial palette
  static const Color lightBackground = Color(0xFFF7F6F2);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightElevated = Color(0xFFF0EEE9);
  static const Color lightPrimaryText = Color(0xFF171717);
  static const Color lightSecondaryText = Color(0xFF858078);
  static const Color lightMutedText = Color(0xFFA39E95);
  static const Color lightDivider = Color(0xFFE8E6E0);

  // Dark Obsidian Editorial palette
  static const Color darkBackground = Color(0xFF090909);
  static const Color darkElevated = Color(0xFF141414);
  static const Color darkSurface = Color(0xFF222222);
  static const Color darkPrimaryText = Color(0xFFF4F4F0);
  static const Color darkSecondaryText = Color(0xFFA0A0A0);
  static const Color darkMutedText = Color(0xFF686868);
  static const Color darkDivider = Color(0x33555555);

  /// App background (#F7F6F2 in Light Luxury Editorial, #090909 in Dark).
  static Color get obsidian => _isDark ? darkBackground : lightBackground;

  /// Raised / card / sheet surface (#FFFFFF in Light, #141414 in Dark).
  static Color get elevated => _isDark ? darkElevated : lightSurface;

  /// Inputs, chips, subtle containers (#FFFFFF in Light, #222222 in Dark).
  static Color get surface => _isDark ? darkSurface : lightSurface;

  /// Soft warm accent container (#F0EEE9 in Light, #1C1C1C in Dark).
  static Color get subtleSurface => _isDark ? const Color(0xFF1C1C1C) : lightElevated;

  /// Primary text & primary ink actions (#171717 in Light, #F4F4F0 in Dark).
  static Color get ivory => _isDark ? darkPrimaryText : lightPrimaryText;

  /// Secondary text (#858078 in Light, #A0A0A0 in Dark).
  static Color get secondary => _isDark ? darkSecondaryText : lightSecondaryText;

  /// Metadata, eyebrows, subtle labels (#858078 in Light, #686868 in Dark).
  static Color get muted => _isDark ? darkMutedText : lightSecondaryText;

  /// Hairline divider (#E8E6E0 in Light, #33555555 in Dark).
  static Color get hairline => _isDark ? darkDivider : lightDivider;
}
