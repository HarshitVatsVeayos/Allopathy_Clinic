// File: lib/core/theme/veayos_theme.dart
// Purpose: Light and dark ThemeData builders and BuildContext helper for VEAYOS tokens.

import 'package:flutter/material.dart';

import 'veayos_colors.dart';
import 'veayos_tokens.dart';
import 'veayos_typography.dart';

/// Builds Material [ThemeData] configured with VEAYOS light and dark tokens.
abstract final class VeayosTheme {
  /// Returns the light [ThemeData] using `VeayosColors.light()`.
  static ThemeData light() => _build(Brightness.light, VeayosColors.light());

  /// Returns the dark [ThemeData] using `VeayosColors.dark()`.
  static ThemeData dark() => _build(Brightness.dark, VeayosColors.dark());

  static ThemeData _build(Brightness brightness, VeayosColors colors) {
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: VeayosTypography.fontBody,
      scaffoldBackgroundColor: colors.surfaceCanvas,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: colors.actionPrimary,
        onPrimary: colors.textInverse,
        secondary: colors.actionAccent,
        onSecondary: colors.textInverse,
        error: colors.actionCritical,
        onError: colors.textInverse,
        surface: colors.surfaceDefault,
        onSurface: colors.textPrimary,
      ),
      dividerColor: colors.borderDefault,
      cardColor: colors.surfaceDefault,
      datePickerTheme: DatePickerThemeData(
        backgroundColor: colors.surfaceDefault,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: colors.surfaceBrand,
        headerForegroundColor: colors.textOnBrand,
        todayBorder: BorderSide(color: colors.actionPrimary, width: 1.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VeayosRadius.xl),
          side: BorderSide(color: colors.borderDefault),
        ),
        dayShape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VeayosRadius.md),
          ),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: colors.surfaceDefault,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VeayosRadius.xl),
          side: BorderSide(color: colors.borderDefault),
        ),
      ),
      textTheme: TextTheme(
        displaySmall: VeayosTypography.displayH1.copyWith(
          color: colors.textPrimary,
        ),
        headlineMedium: VeayosTypography.headingH2.copyWith(
          color: colors.textPrimary,
        ),
        headlineSmall: VeayosTypography.headingH3.copyWith(
          color: colors.textPrimary,
        ),
        titleMedium: VeayosTypography.headingH4.copyWith(
          color: colors.textPrimary,
        ),
        bodyLarge: VeayosTypography.bodyLarge.copyWith(
          color: colors.textPrimary,
        ),
        bodyMedium: VeayosTypography.bodyDefault.copyWith(
          color: colors.textPrimary,
        ),
        bodySmall: VeayosTypography.bodySmall.copyWith(
          color: colors.textSecondary,
        ),
        labelLarge: VeayosTypography.bodyDefaultStrong.copyWith(
          color: colors.textPrimary,
        ),
        labelMedium: VeayosTypography.label.copyWith(
          color: colors.textSecondary,
        ),
        labelSmall: VeayosTypography.caption.copyWith(
          color: colors.textTertiary,
        ),
      ),
      iconTheme: IconThemeData(
        color: isDark ? colors.textSecondary : colors.textPrimary,
      ),
      extensions: <ThemeExtension<dynamic>>[colors],
    );
  }
}

/// Convenience accessor for `VeayosColors` on [BuildContext].
extension VeayosThemeContext on BuildContext {
  /// Returns the active [VeayosColors] extension from the nearest [Theme].
  VeayosColors get veayosColors =>
      Theme.of(this).extension<VeayosColors>() ?? VeayosColors.light();
}
