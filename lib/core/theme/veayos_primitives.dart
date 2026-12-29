// File: lib/core/theme/veayos_primitives.dart
// Purpose: Raw colour primitive constants converted directly from design/variables.css.

import 'package:flutter/material.dart';

/// Raw colour primitives from `design/variables.css`.
/// Screens must use semantic tokens via `VeayosColors`, never these raw values.
abstract final class VeayosPrimitives {
  // Light primitives
  static const Color navy900 = Color(0xFF011C43);
  static const Color navy800 = Color(0xFF04215A);
  static const Color navy700 = Color(0xFF0A2E6B);
  static const Color navy600 = Color(0xFF143C80);

  static const Color blue900 = Color(0xFF034291);
  static const Color blue700 = Color(0xFF0D59B5);
  static const Color blue600 = Color(0xFF0E64AE);
  static const Color blue500 = Color(0xFF2E7FD4);
  static const Color blue300 = Color(0xFF8FB9E6);
  static const Color blue100 = Color(0xFFDCEAF8);
  static const Color blue50 = Color(0xFFEEF5FB);

  static const Color teal800 = Color(0xFF0A556E);
  static const Color teal700 = Color(0xFF0B7A73);
  static const Color teal600 = Color(0xFF119E95);
  static const Color teal500 = Color(0xFF129E8A);
  static const Color teal300 = Color(0xFF7FD0C4);
  static const Color teal100 = Color(0xFFD6F0EB);
  static const Color teal50 = Color(0xFFEFF9F7);

  static const Color slate900 = Color(0xFF0F1B2D);
  static const Color slate800 = Color(0xFF1E2D42);
  static const Color slate700 = Color(0xFF33455E);
  static const Color slate600 = Color(0xFF4A5D78);
  static const Color slate500 = Color(0xFF6B7D96);
  static const Color slate400 = Color(0xFF94A3B8);
  static const Color slate300 = Color(0xFFC3CDDA);
  static const Color slate200 = Color(0xFFDEE5EE);
  static const Color slate100 = Color(0xFFEDF1F6);
  static const Color slate50 = Color(0xFFF6F8FB);

  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);

  static const Color red700 = Color(0xFFB3261E);
  static const Color red600 = Color(0xFFD13B30);
  static const Color red500 = Color(0xFFE5484D);
  static const Color red100 = Color(0xFFFDE7E6);

  static const Color amber700 = Color(0xFF8A5A00);
  static const Color amber600 = Color(0xFFC98A00);
  static const Color amber100 = Color(0xFFFDF2D9);

  static const Color green700 = Color(0xFF0E7A4D);
  static const Color green600 = Color(0xFF16A163);
  static const Color green100 = Color(0xFFDCF5E8);

  static const Color ai700 = Color(0xFF453BA8);
  static const Color ai600 = Color(0xFF5A4FCF);
  static const Color ai100 = Color(0xFFE8E6FB);
  static const Color ai50 = Color(0xFFF4F3FD);

  // Dark primitives
  static const Color darkCanvas = Color(0xFF0A1220);
  static const Color darkSurface = Color(0xFF121C2B);
  static const Color darkRaised = Color(0xFF18253A);
  static const Color darkSunken = Color(0xFF0E1826);
  static const Color darkBorder = Color(0xFF26344A);
  static const Color darkBorderStrong = Color(0xFF354660);
  static const Color darkChrome = Color(0xFF060D18);
  static const Color darkSlate50 = Color(0xFFE8EEF6);
  static const Color darkSlate200 = Color(0xFFCFDAEA);
  static const Color darkSlate300 = Color(0xFF9BAAC0);
  static const Color darkSlate400 = Color(0xFF71829B);
  static const Color darkSlate600 = Color(0xFF4E5E76);
  static const Color darkSlate800 = Color(0xFF1C2738);
  static const Color darkBlue400 = Color(0xFF4D94E8);
  static const Color darkBlue900 = Color(0xFF10243E);
  static const Color darkTeal400 = Color(0xFF2CBFB2);
  static const Color darkTeal900 = Color(0xFF0F2A28);
  static const Color darkRed400 = Color(0xFFFF8079);
  static const Color darkRed900 = Color(0xFF2E1A1A);
  static const Color darkAmber400 = Color(0xFFE8AE3C);
  static const Color darkAmber900 = Color(0xFF2B2112);
  static const Color darkGreen400 = Color(0xFF3FC98A);
  static const Color darkGreen900 = Color(0xFF11291F);
  static const Color darkAi400 = Color(0xFF9A91F0);
  static const Color darkAi900 = Color(0xFF1A1733);
}
