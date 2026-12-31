// File: lib/core/widgets/veayos_button.dart
// Purpose: Design-system Button component with strict teal accent usage rules.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';

/// Visual variants for [VeayosButton].
enum VeayosButtonVariant {
  /// Standard primary action.
  primary,

  /// Secondary outlined action.
  secondary,

  /// Subtle surface action.
  ghost,

  /// Destructive or critical action.
  critical,

  /// Teal accent action — reserved ONLY for "Sign & print" and "Complete consultation".
  accent,
}

/// Height presets for [VeayosButton].
enum VeayosButtonSize {
  /// Compact 28px control.
  sm,

  /// Standard 36px control.
  md,

  /// Large 44px control.
  lg,
}

/// Standardized button using VEAYOS colour, radius, and size tokens.
class VeayosButton extends StatelessWidget {
  /// Creates a [VeayosButton].
  /// Use [VeayosButtonVariant.accent] ONLY for "Sign & print" and "Complete consultation".
  const VeayosButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = VeayosButtonVariant.primary,
    this.size = VeayosButtonSize.md,
    this.icon,
    this.shortcutHint,
  });

  final String label;
  final VoidCallback? onPressed;
  final VeayosButtonVariant variant;
  final VeayosButtonSize size;
  final IconData? icon;
  final String? shortcutHint;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final enabled = onPressed != null;

    final double height = switch (size) {
      VeayosButtonSize.sm => VeayosSize.controlSm,
      VeayosButtonSize.md => VeayosSize.controlMd,
      VeayosButtonSize.lg => VeayosSize.controlLg,
    };

    final Color bg = !enabled
        ? c.surfaceDisabled
        : switch (variant) {
            VeayosButtonVariant.primary => c.actionPrimary,
            VeayosButtonVariant.secondary => c.surfaceDefault,
            VeayosButtonVariant.ghost => c.actionNeutral,
            VeayosButtonVariant.critical => c.actionCritical,
            VeayosButtonVariant.accent => c.actionAccent,
          };

    final Color fg = !enabled
        ? c.textDisabled
        : switch (variant) {
            VeayosButtonVariant.primary ||
            VeayosButtonVariant.critical ||
            VeayosButtonVariant.accent => c.textInverse,
            VeayosButtonVariant.secondary ||
            VeayosButtonVariant.ghost => c.textPrimary,
          };

    final BorderSide border = switch (variant) {
      VeayosButtonVariant.secondary => BorderSide(
        color: enabled ? c.borderStrong : c.borderDefault,
        width: VeayosStroke.hairline,
      ),
      _ => BorderSide.none,
    };

    return SizedBox(
      height: height,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VeayosRadius.lg),
          side: border,
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(VeayosRadius.lg),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: VeayosSpace.s4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: VeayosSize.iconSm, color: fg),
                  const SizedBox(width: VeayosSpace.s2),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VeayosTypography.bodyDefaultStrong.copyWith(
                      color: fg,
                    ),
                  ),
                ),
                if (shortcutHint != null) ...[
                  const SizedBox(width: VeayosSpace.s2),
                  Text(
                    shortcutHint!,
                    style: VeayosTypography.dataSmall.copyWith(color: fg),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
