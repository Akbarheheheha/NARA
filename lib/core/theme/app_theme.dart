import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_typography.dart';

/// NARA theme builder.
/// Supports Light Luxury Editorial (default: #F7F6F2 warm ivory, #171717 ink)
/// and Dark mode (#090909 obsidian, #F4F4F0 ivory).
abstract final class AppTheme {
  static ThemeData light() {
    AppColors.setDark(false);
    return _build(Brightness.light);
  }

  static ThemeData dark() {
    AppColors.setDark(true);
    return _build(Brightness.dark);
  }

  static ThemeData forMode(ThemeMode mode) {
    final isDark = mode == ThemeMode.dark;
    AppColors.setDark(isDark);
    return _build(isDark ? Brightness.dark : Brightness.light);
  }

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: AppColors.ivory,
      onPrimary: AppColors.obsidian,
      secondary: AppColors.secondary,
      onSecondary: AppColors.obsidian,
      surface: AppColors.obsidian,
      onSurface: AppColors.ivory,
      surfaceContainerHighest: AppColors.surface,
      outline: AppColors.hairline,
      error: AppColors.ivory,
      onError: AppColors.obsidian,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.obsidian,
      canvasColor: AppColors.obsidian,
      textTheme: AppTypography.textTheme(),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      dividerColor: AppColors.hairline,
      dividerTheme: DividerThemeData(
        color: AppColors.hairline,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.obsidian,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTypography.headingMedium,
        iconTheme: IconThemeData(color: AppColors.ivory),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: isDark ? AppColors.obsidian : AppColors.lightSurface,
        selectedItemColor: AppColors.ivory,
        unselectedItemColor: AppColors.secondary,
        showSelectedLabels: true,
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        selectedLabelStyle: AppTypography.metaStrong.copyWith(
          color: AppColors.ivory,
        ),
        unselectedLabelStyle: AppTypography.meta,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        hintStyle: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: AppColors.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: AppColors.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: AppColors.ivory),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 2,
        activeTrackColor: AppColors.ivory,
        inactiveTrackColor: AppColors.hairline,
        thumbColor: AppColors.ivory,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.ivory,
        contentTextStyle: AppTypography.bodyMedium.copyWith(
          color: AppColors.obsidian,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
      ),
    );
  }
}
