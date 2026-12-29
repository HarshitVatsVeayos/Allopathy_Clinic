// File: lib/core/theme/veayos_colors.dart
// Purpose: Semantic colour ThemeExtension for light and dark themes from design/variables.css.

import 'package:flutter/material.dart';

import 'veayos_primitives.dart';

/// Semantic colour tokens for VEAYOS Allopathy ClinicalOS.
/// Directly maps the 48 semantic tokens in `design/variables.css` for light and dark modes.
@immutable
class VeayosColors extends ThemeExtension<VeayosColors> {
  /// Creates a complete semantic colour palette.
  const VeayosColors({
    required this.surfaceCanvas,
    required this.surfaceDefault,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.surfaceBrand,
    required this.surfaceBrandSubtle,
    required this.surfaceAccentSubtle,
    required this.surfaceAi,
    required this.surfaceDisabled,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textInverse,
    required this.textOnBrand,
    required this.textBrand,
    required this.textAccent,
    required this.textCritical,
    required this.textWarning,
    required this.textSuccess,
    required this.textDisabled,
    required this.textAi,
    required this.borderDefault,
    required this.borderStrong,
    required this.borderFocus,
    required this.borderCritical,
    required this.borderAi,
    required this.actionPrimary,
    required this.actionPrimaryHover,
    required this.actionAccent,
    required this.actionCritical,
    required this.actionNeutral,
    required this.statusCriticalBg,
    required this.statusWarningBg,
    required this.statusSuccessBg,
    required this.statusInfoBg,
    required this.stateOfflineBg,
    required this.stateOfflineFg,
    required this.stateSyncBg,
    required this.stateSyncFg,
    required this.stateMaskedBg,
    required this.stateMaskedFg,
    required this.queueWaitingBg,
    required this.queueWaitingFg,
    required this.queueInConsultBg,
    required this.queueInConsultFg,
    required this.queueDoneBg,
    required this.queueDoneFg,
    required this.queueNoshowBg,
    required this.queueNoshowFg,
  });

  /// Light theme semantic tokens matching `:root` in `design/variables.css`.
  factory VeayosColors.light() => const VeayosColors(
    surfaceCanvas: VeayosPrimitives.slate50,
    surfaceDefault: VeayosPrimitives.white,
    surfaceRaised: VeayosPrimitives.white,
    surfaceSunken: VeayosPrimitives.slate100,
    surfaceBrand: VeayosPrimitives.navy800,
    surfaceBrandSubtle: VeayosPrimitives.blue50,
    surfaceAccentSubtle: VeayosPrimitives.teal50,
    surfaceAi: VeayosPrimitives.ai50,
    surfaceDisabled: VeayosPrimitives.slate100,
    textPrimary: VeayosPrimitives.navy800,
    textSecondary: VeayosPrimitives.slate600,
    textTertiary: VeayosPrimitives.slate500,
    textInverse: VeayosPrimitives.white,
    textOnBrand: VeayosPrimitives.white,
    textBrand: VeayosPrimitives.blue700,
    textAccent: VeayosPrimitives.teal700,
    textCritical: VeayosPrimitives.red700,
    textWarning: VeayosPrimitives.amber700,
    textSuccess: VeayosPrimitives.green700,
    textDisabled: VeayosPrimitives.slate400,
    textAi: VeayosPrimitives.ai700,
    borderDefault: VeayosPrimitives.slate200,
    borderStrong: VeayosPrimitives.slate300,
    borderFocus: VeayosPrimitives.blue700,
    borderCritical: VeayosPrimitives.red600,
    borderAi: VeayosPrimitives.ai600,
    actionPrimary: VeayosPrimitives.blue700,
    actionPrimaryHover: VeayosPrimitives.blue900,
    actionAccent: VeayosPrimitives.teal700,
    actionCritical: VeayosPrimitives.red600,
    actionNeutral: VeayosPrimitives.slate100,
    statusCriticalBg: VeayosPrimitives.red100,
    statusWarningBg: VeayosPrimitives.amber100,
    statusSuccessBg: VeayosPrimitives.green100,
    statusInfoBg: VeayosPrimitives.blue100,
    stateOfflineBg: VeayosPrimitives.slate200,
    stateOfflineFg: VeayosPrimitives.slate600,
    stateSyncBg: VeayosPrimitives.blue100,
    stateSyncFg: VeayosPrimitives.blue700,
    stateMaskedBg: VeayosPrimitives.slate200,
    stateMaskedFg: VeayosPrimitives.slate500,
    queueWaitingBg: VeayosPrimitives.amber100,
    queueWaitingFg: VeayosPrimitives.amber700,
    queueInConsultBg: VeayosPrimitives.blue100,
    queueInConsultFg: VeayosPrimitives.blue700,
    queueDoneBg: VeayosPrimitives.green100,
    queueDoneFg: VeayosPrimitives.green700,
    queueNoshowBg: VeayosPrimitives.slate200,
    queueNoshowFg: VeayosPrimitives.slate600,
  );

  /// Dark theme semantic tokens matching `[data-theme="dark"]` in `design/variables.css`.
  factory VeayosColors.dark() => const VeayosColors(
    surfaceCanvas: VeayosPrimitives.darkCanvas,
    surfaceDefault: VeayosPrimitives.darkSurface,
    surfaceRaised: VeayosPrimitives.darkRaised,
    surfaceSunken: VeayosPrimitives.darkSunken,
    surfaceBrand: VeayosPrimitives.darkChrome,
    surfaceBrandSubtle: VeayosPrimitives.darkBlue900,
    surfaceAccentSubtle: VeayosPrimitives.darkTeal900,
    surfaceAi: VeayosPrimitives.darkAi900,
    surfaceDisabled: VeayosPrimitives.darkSlate800,
    textPrimary: VeayosPrimitives.darkSlate50,
    textSecondary: VeayosPrimitives.darkSlate300,
    textTertiary: VeayosPrimitives.darkSlate400,
    textInverse: VeayosPrimitives.darkCanvas,
    textOnBrand: VeayosPrimitives.darkSlate50,
    textBrand: VeayosPrimitives.darkBlue400,
    textAccent: VeayosPrimitives.darkTeal400,
    textCritical: VeayosPrimitives.darkRed400,
    textWarning: VeayosPrimitives.darkAmber400,
    textSuccess: VeayosPrimitives.darkGreen400,
    textDisabled: VeayosPrimitives.darkSlate600,
    textAi: VeayosPrimitives.darkAi400,
    borderDefault: VeayosPrimitives.darkBorder,
    borderStrong: VeayosPrimitives.darkBorderStrong,
    borderFocus: VeayosPrimitives.darkBlue400,
    borderCritical: VeayosPrimitives.darkRed400,
    borderAi: VeayosPrimitives.darkAi400,
    actionPrimary: VeayosPrimitives.darkBlue400,
    actionPrimaryHover: VeayosPrimitives.darkBlue900,
    actionAccent: VeayosPrimitives.darkTeal400,
    actionCritical: VeayosPrimitives.darkRed400,
    actionNeutral: VeayosPrimitives.darkSlate800,
    statusCriticalBg: VeayosPrimitives.darkRed900,
    statusWarningBg: VeayosPrimitives.darkAmber900,
    statusSuccessBg: VeayosPrimitives.darkGreen900,
    statusInfoBg: VeayosPrimitives.darkBlue900,
    stateOfflineBg: VeayosPrimitives.darkSlate800,
    stateOfflineFg: VeayosPrimitives.darkSlate300,
    stateSyncBg: VeayosPrimitives.darkBlue900,
    stateSyncFg: VeayosPrimitives.darkBlue400,
    stateMaskedBg: VeayosPrimitives.darkSlate800,
    stateMaskedFg: VeayosPrimitives.darkSlate400,
    queueWaitingBg: VeayosPrimitives.darkAmber900,
    queueWaitingFg: VeayosPrimitives.darkAmber400,
    queueInConsultBg: VeayosPrimitives.darkBlue900,
    queueInConsultFg: VeayosPrimitives.darkBlue400,
    queueDoneBg: VeayosPrimitives.darkGreen900,
    queueDoneFg: VeayosPrimitives.darkGreen400,
    queueNoshowBg: VeayosPrimitives.darkSlate800,
    queueNoshowFg: VeayosPrimitives.darkSlate300,
  );

  final Color surfaceCanvas;
  final Color surfaceDefault;
  final Color surfaceRaised;
  final Color surfaceSunken;
  final Color surfaceBrand;
  final Color surfaceBrandSubtle;
  final Color surfaceAccentSubtle;
  final Color surfaceAi;
  final Color surfaceDisabled;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color textInverse;
  final Color textOnBrand;
  final Color textBrand;
  final Color textAccent;
  final Color textCritical;
  final Color textWarning;
  final Color textSuccess;
  final Color textDisabled;
  final Color textAi;

  final Color borderDefault;
  final Color borderStrong;
  final Color borderFocus;
  final Color borderCritical;
  final Color borderAi;

  final Color actionPrimary;
  final Color actionPrimaryHover;
  final Color actionAccent;
  final Color actionCritical;
  final Color actionNeutral;

  final Color statusCriticalBg;
  final Color statusWarningBg;
  final Color statusSuccessBg;
  final Color statusInfoBg;

  final Color stateOfflineBg;
  final Color stateOfflineFg;
  final Color stateSyncBg;
  final Color stateSyncFg;
  final Color stateMaskedBg;
  final Color stateMaskedFg;

  final Color queueWaitingBg;
  final Color queueWaitingFg;
  final Color queueInConsultBg;
  final Color queueInConsultFg;
  final Color queueDoneBg;
  final Color queueDoneFg;
  final Color queueNoshowBg;
  final Color queueNoshowFg;

  @override
  VeayosColors copyWith({
    Color? surfaceCanvas,
    Color? surfaceDefault,
    Color? surfaceRaised,
    Color? surfaceSunken,
    Color? surfaceBrand,
    Color? surfaceBrandSubtle,
    Color? surfaceAccentSubtle,
    Color? surfaceAi,
    Color? surfaceDisabled,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? textInverse,
    Color? textOnBrand,
    Color? textBrand,
    Color? textAccent,
    Color? textCritical,
    Color? textWarning,
    Color? textSuccess,
    Color? textDisabled,
    Color? textAi,
    Color? borderDefault,
    Color? borderStrong,
    Color? borderFocus,
    Color? borderCritical,
    Color? borderAi,
    Color? actionPrimary,
    Color? actionPrimaryHover,
    Color? actionAccent,
    Color? actionCritical,
    Color? actionNeutral,
    Color? statusCriticalBg,
    Color? statusWarningBg,
    Color? statusSuccessBg,
    Color? statusInfoBg,
    Color? stateOfflineBg,
    Color? stateOfflineFg,
    Color? stateSyncBg,
    Color? stateSyncFg,
    Color? stateMaskedBg,
    Color? stateMaskedFg,
    Color? queueWaitingBg,
    Color? queueWaitingFg,
    Color? queueInConsultBg,
    Color? queueInConsultFg,
    Color? queueDoneBg,
    Color? queueDoneFg,
    Color? queueNoshowBg,
    Color? queueNoshowFg,
  }) {
    return VeayosColors(
      surfaceCanvas: surfaceCanvas ?? this.surfaceCanvas,
      surfaceDefault: surfaceDefault ?? this.surfaceDefault,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceSunken: surfaceSunken ?? this.surfaceSunken,
      surfaceBrand: surfaceBrand ?? this.surfaceBrand,
      surfaceBrandSubtle: surfaceBrandSubtle ?? this.surfaceBrandSubtle,
      surfaceAccentSubtle: surfaceAccentSubtle ?? this.surfaceAccentSubtle,
      surfaceAi: surfaceAi ?? this.surfaceAi,
      surfaceDisabled: surfaceDisabled ?? this.surfaceDisabled,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      textInverse: textInverse ?? this.textInverse,
      textOnBrand: textOnBrand ?? this.textOnBrand,
      textBrand: textBrand ?? this.textBrand,
      textAccent: textAccent ?? this.textAccent,
      textCritical: textCritical ?? this.textCritical,
      textWarning: textWarning ?? this.textWarning,
      textSuccess: textSuccess ?? this.textSuccess,
      textDisabled: textDisabled ?? this.textDisabled,
      textAi: textAi ?? this.textAi,
      borderDefault: borderDefault ?? this.borderDefault,
      borderStrong: borderStrong ?? this.borderStrong,
      borderFocus: borderFocus ?? this.borderFocus,
      borderCritical: borderCritical ?? this.borderCritical,
      borderAi: borderAi ?? this.borderAi,
      actionPrimary: actionPrimary ?? this.actionPrimary,
      actionPrimaryHover: actionPrimaryHover ?? this.actionPrimaryHover,
      actionAccent: actionAccent ?? this.actionAccent,
      actionCritical: actionCritical ?? this.actionCritical,
      actionNeutral: actionNeutral ?? this.actionNeutral,
      statusCriticalBg: statusCriticalBg ?? this.statusCriticalBg,
      statusWarningBg: statusWarningBg ?? this.statusWarningBg,
      statusSuccessBg: statusSuccessBg ?? this.statusSuccessBg,
      statusInfoBg: statusInfoBg ?? this.statusInfoBg,
      stateOfflineBg: stateOfflineBg ?? this.stateOfflineBg,
      stateOfflineFg: stateOfflineFg ?? this.stateOfflineFg,
      stateSyncBg: stateSyncBg ?? this.stateSyncBg,
      stateSyncFg: stateSyncFg ?? this.stateSyncFg,
      stateMaskedBg: stateMaskedBg ?? this.stateMaskedBg,
      stateMaskedFg: stateMaskedFg ?? this.stateMaskedFg,
      queueWaitingBg: queueWaitingBg ?? this.queueWaitingBg,
      queueWaitingFg: queueWaitingFg ?? this.queueWaitingFg,
      queueInConsultBg: queueInConsultBg ?? this.queueInConsultBg,
      queueInConsultFg: queueInConsultFg ?? this.queueInConsultFg,
      queueDoneBg: queueDoneBg ?? this.queueDoneBg,
      queueDoneFg: queueDoneFg ?? this.queueDoneFg,
      queueNoshowBg: queueNoshowBg ?? this.queueNoshowBg,
      queueNoshowFg: queueNoshowFg ?? this.queueNoshowFg,
    );
  }

  @override
  VeayosColors lerp(ThemeExtension<VeayosColors>? other, double t) {
    if (other is! VeayosColors) return this;
    return VeayosColors(
      surfaceCanvas: Color.lerp(surfaceCanvas, other.surfaceCanvas, t)!,
      surfaceDefault: Color.lerp(surfaceDefault, other.surfaceDefault, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      surfaceSunken: Color.lerp(surfaceSunken, other.surfaceSunken, t)!,
      surfaceBrand: Color.lerp(surfaceBrand, other.surfaceBrand, t)!,
      surfaceBrandSubtle: Color.lerp(
        surfaceBrandSubtle,
        other.surfaceBrandSubtle,
        t,
      )!,
      surfaceAccentSubtle: Color.lerp(
        surfaceAccentSubtle,
        other.surfaceAccentSubtle,
        t,
      )!,
      surfaceAi: Color.lerp(surfaceAi, other.surfaceAi, t)!,
      surfaceDisabled: Color.lerp(surfaceDisabled, other.surfaceDisabled, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      textInverse: Color.lerp(textInverse, other.textInverse, t)!,
      textOnBrand: Color.lerp(textOnBrand, other.textOnBrand, t)!,
      textBrand: Color.lerp(textBrand, other.textBrand, t)!,
      textAccent: Color.lerp(textAccent, other.textAccent, t)!,
      textCritical: Color.lerp(textCritical, other.textCritical, t)!,
      textWarning: Color.lerp(textWarning, other.textWarning, t)!,
      textSuccess: Color.lerp(textSuccess, other.textSuccess, t)!,
      textDisabled: Color.lerp(textDisabled, other.textDisabled, t)!,
      textAi: Color.lerp(textAi, other.textAi, t)!,
      borderDefault: Color.lerp(borderDefault, other.borderDefault, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      borderFocus: Color.lerp(borderFocus, other.borderFocus, t)!,
      borderCritical: Color.lerp(borderCritical, other.borderCritical, t)!,
      borderAi: Color.lerp(borderAi, other.borderAi, t)!,
      actionPrimary: Color.lerp(actionPrimary, other.actionPrimary, t)!,
      actionPrimaryHover: Color.lerp(
        actionPrimaryHover,
        other.actionPrimaryHover,
        t,
      )!,
      actionAccent: Color.lerp(actionAccent, other.actionAccent, t)!,
      actionCritical: Color.lerp(actionCritical, other.actionCritical, t)!,
      actionNeutral: Color.lerp(actionNeutral, other.actionNeutral, t)!,
      statusCriticalBg: Color.lerp(
        statusCriticalBg,
        other.statusCriticalBg,
        t,
      )!,
      statusWarningBg: Color.lerp(statusWarningBg, other.statusWarningBg, t)!,
      statusSuccessBg: Color.lerp(statusSuccessBg, other.statusSuccessBg, t)!,
      statusInfoBg: Color.lerp(statusInfoBg, other.statusInfoBg, t)!,
      stateOfflineBg: Color.lerp(stateOfflineBg, other.stateOfflineBg, t)!,
      stateOfflineFg: Color.lerp(stateOfflineFg, other.stateOfflineFg, t)!,
      stateSyncBg: Color.lerp(stateSyncBg, other.stateSyncBg, t)!,
      stateSyncFg: Color.lerp(stateSyncFg, other.stateSyncFg, t)!,
      stateMaskedBg: Color.lerp(stateMaskedBg, other.stateMaskedBg, t)!,
      stateMaskedFg: Color.lerp(stateMaskedFg, other.stateMaskedFg, t)!,
      queueWaitingBg: Color.lerp(queueWaitingBg, other.queueWaitingBg, t)!,
      queueWaitingFg: Color.lerp(queueWaitingFg, other.queueWaitingFg, t)!,
      queueInConsultBg: Color.lerp(
        queueInConsultBg,
        other.queueInConsultBg,
        t,
      )!,
      queueInConsultFg: Color.lerp(
        queueInConsultFg,
        other.queueInConsultFg,
        t,
      )!,
      queueDoneBg: Color.lerp(queueDoneBg, other.queueDoneBg, t)!,
      queueDoneFg: Color.lerp(queueDoneFg, other.queueDoneFg, t)!,
      queueNoshowBg: Color.lerp(queueNoshowBg, other.queueNoshowBg, t)!,
      queueNoshowFg: Color.lerp(queueNoshowFg, other.queueNoshowFg, t)!,
    );
  }
}
