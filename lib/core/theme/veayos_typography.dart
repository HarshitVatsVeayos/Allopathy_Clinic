// File: lib/core/theme/veayos_typography.dart
// Purpose: Offline-bundled typography scale from design/variables.css and design/foundations.html.

import 'package:flutter/material.dart';

/// Typography styles using bundled offline fonts:
/// Poppins (headings), Roboto (body), RobotoMono (numeric data), NotoSansDevanagari (Hindi/Marathi).
abstract final class VeayosTypography {
  static const String fontHeading = 'Poppins';
  static const String fontBody = 'Roboto';
  static const String fontData = 'RobotoMono';
  static const String fontDevanagari = 'NotoSansDevanagari';

  /// Display H1 — 32/40 Poppins SemiBold.
  static const TextStyle displayH1 = TextStyle(
    fontFamily: fontHeading,
    fontWeight: FontWeight.w600,
    fontSize: 32,
    height: 40 / 32,
  );

  /// Heading H2 — 24/32 Poppins SemiBold.
  static const TextStyle headingH2 = TextStyle(
    fontFamily: fontHeading,
    fontWeight: FontWeight.w600,
    fontSize: 24,
    height: 32 / 24,
  );

  /// Heading H3 — 20/28 Poppins SemiBold.
  static const TextStyle headingH3 = TextStyle(
    fontFamily: fontHeading,
    fontWeight: FontWeight.w600,
    fontSize: 20,
    height: 28 / 20,
  );

  /// Heading H4 — 16/24 Poppins Medium.
  static const TextStyle headingH4 = TextStyle(
    fontFamily: fontHeading,
    fontWeight: FontWeight.w500,
    fontSize: 16,
    height: 24 / 16,
  );

  /// Body Large — 16/24 Roboto Regular.
  static const TextStyle bodyLarge = TextStyle(
    fontFamily: fontBody,
    fontWeight: FontWeight.w400,
    fontSize: 16,
    height: 24 / 16,
  );

  /// Body Default — 14/20 Roboto Regular.
  static const TextStyle bodyDefault = TextStyle(
    fontFamily: fontBody,
    fontWeight: FontWeight.w400,
    fontSize: 14,
    height: 20 / 14,
  );

  /// Body Default Strong — 14/20 Roboto Medium.
  static const TextStyle bodyDefaultStrong = TextStyle(
    fontFamily: fontBody,
    fontWeight: FontWeight.w500,
    fontSize: 14,
    height: 20 / 14,
  );

  /// Body Small — 13/18 Roboto Regular.
  static const TextStyle bodySmall = TextStyle(
    fontFamily: fontBody,
    fontWeight: FontWeight.w400,
    fontSize: 13,
    height: 18 / 13,
  );

  /// Label — 12/16 Roboto Medium +0.2 tracking.
  static const TextStyle label = TextStyle(
    fontFamily: fontBody,
    fontWeight: FontWeight.w500,
    fontSize: 12,
    height: 16 / 12,
    letterSpacing: 0.2,
  );

  /// Label Allcaps — 11/14 Roboto Bold +0.6 tracking.
  static const TextStyle labelAllcaps = TextStyle(
    fontFamily: fontBody,
    fontWeight: FontWeight.w700,
    fontSize: 11,
    height: 14 / 11,
    letterSpacing: 0.6,
  );

  /// Caption — 11/14 Roboto Regular.
  static const TextStyle caption = TextStyle(
    fontFamily: fontBody,
    fontWeight: FontWeight.w400,
    fontSize: 11,
    height: 14 / 11,
  );

  /// Data Default — 14/20 RobotoMono Medium for vitals, doses, amounts, tokens.
  static const TextStyle dataDefault = TextStyle(
    fontFamily: fontData,
    fontWeight: FontWeight.w500,
    fontSize: 14,
    height: 20 / 14,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Data Small — 12/16 RobotoMono Regular for dense numeric cells.
  static const TextStyle dataSmall = TextStyle(
    fontFamily: fontData,
    fontWeight: FontWeight.w400,
    fontSize: 12,
    height: 16 / 12,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Rx Devanagari — 14/22 NotoSansDevanagari Regular for Hindi and Marathi.
  static const TextStyle rxDevanagari = TextStyle(
    fontFamily: fontDevanagari,
    fontWeight: FontWeight.w400,
    fontSize: 14,
    height: 22 / 14,
  );

  /// Rx Devanagari Strong — 14/22 NotoSansDevanagari Medium.
  static const TextStyle rxDevanagariStrong = TextStyle(
    fontFamily: fontDevanagari,
    fontWeight: FontWeight.w500,
    fontSize: 14,
    height: 22 / 14,
  );
}
