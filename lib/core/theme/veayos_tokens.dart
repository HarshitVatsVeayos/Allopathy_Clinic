// File: lib/core/theme/veayos_tokens.dart
// Purpose: Spacing, radius, size, and stroke tokens from design/variables.css.

/// Spacing scale tokens on a 4px grid from `design/variables.css`.
abstract final class VeayosSpace {
  static const double s0 = 0;
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s8 = 32;
  static const double s10 = 40;
  static const double s12 = 48;
  static const double s16 = 64;
}

/// Border radius tokens from `design/variables.css`.
abstract final class VeayosRadius {
  static const double none = 0;
  static const double sm = 4;
  static const double md = 8;
  static const double lg = 10;
  static const double xl = 16;
  static const double pill = 999;
}

/// Component and layout size tokens from `design/variables.css`.
abstract final class VeayosSize {
  static const double controlSm = 28;
  static const double controlMd = 36;
  static const double controlLg = 44;
  static const double rowDense = 36;
  static const double rowDefault = 48;
  static const double iconSm = 16;
  static const double iconMd = 20;
  static const double iconLg = 24;
  static const double railPatient = 286;
  static const double railAi = 326;
  static const double nav = 76;
  static const double topbar = 64;
}

/// Stroke width tokens from `design/variables.css`.
abstract final class VeayosStroke {
  static const double hairline = 1;
  static const double emphasis = 2;
  static const double focus = 2;
  static const double aiRule = 3;
}
