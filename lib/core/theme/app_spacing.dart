import 'package:material_ui/material_ui.dart';

/// NARA spacing, radius and motion tokens.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
  static const double huge = 72;

  /// Horizontal page margin. Generous, editorial.
  static const double pageMargin = 24;

  static const EdgeInsets pageInsets =
      EdgeInsets.symmetric(horizontal: pageMargin);
}

abstract final class AppRadius {
  /// Artwork is nearly square-cornered to feel like printed sleeves.
  static const double artwork = 4;
  static const double control = 12;
  static const double pill = 999;
}

abstract final class AppMotion {
  static const Duration micro = Duration(milliseconds: 180);
  static const Duration screen = Duration(milliseconds: 300);
  static const Duration artwork = Duration(milliseconds: 500);

  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Curves.easeInOutCubic;
}
