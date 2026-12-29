// File: test/theme_contrast_test.dart
// Purpose: WCAG 2.1 contrast ratio tests for light and dark VEAYOS theme tokens.

import 'dart:math' as math;

import 'package:allopathy_veayos/core/theme/veayos_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Computes WCAG 2.1 relative luminance for an sRGB [Color].
double _relativeLuminance(Color color) {
  double linearize(double channel) {
    return channel <= 0.03928
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linearize(color.r);
  final g = linearize(color.g);
  final b = linearize(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// Computes WCAG 2.1 contrast ratio between [fg] and [bg].
double _contrastRatio(Color fg, Color bg) {
  final l1 = _relativeLuminance(fg);
  final l2 = _relativeLuminance(bg);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

/// Verifies all key foreground/background token pairs against WCAG AA (4.5:1).
List<String> _checkPalette(String themeName, VeayosColors c) {
  final pairs = <(String, Color, Color)>[
    ('textPrimary on surfaceCanvas', c.textPrimary, c.surfaceCanvas),
    ('textPrimary on surfaceDefault', c.textPrimary, c.surfaceDefault),
    ('textSecondary on surfaceDefault', c.textSecondary, c.surfaceDefault),
    ('textAccent on surfaceDefault', c.textAccent, c.surfaceDefault),
    ('textCritical on statusCriticalBg', c.textCritical, c.statusCriticalBg),
    ('textWarning on statusWarningBg', c.textWarning, c.statusWarningBg),
    ('textSuccess on statusSuccessBg', c.textSuccess, c.statusSuccessBg),
    ('textOnBrand on surfaceBrand', c.textOnBrand, c.surfaceBrand),
    ('textInverse on actionPrimary', c.textInverse, c.actionPrimary),
    ('textInverse on actionAccent', c.textInverse, c.actionAccent),
    ('textInverse on actionCritical', c.textInverse, c.actionCritical),
  ];

  final failures = <String>[];
  for (final (label, fg, bg) in pairs) {
    final ratio = _contrastRatio(fg, bg);
    if (ratio < 4.5) {
      failures.add(
        '$themeName | $label: ${ratio.toStringAsFixed(2)}:1 (< 4.5:1)',
      );
    }
  }
  return failures;
}

void main() {
  test('Light theme tokens meet WCAG AA (4.5:1) contrast', () {
    final failures = _checkPalette('Light', VeayosColors.light());
    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  test('Dark theme tokens meet WCAG AA (4.5:1) contrast', () {
    final failures = _checkPalette('Dark', VeayosColors.dark());
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}
