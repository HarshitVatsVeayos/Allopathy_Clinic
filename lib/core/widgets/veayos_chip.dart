// File: lib/core/widgets/veayos_chip.dart
// Purpose: Design-system Chip component with 7 semantic tones.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';

/// Semantic tones for [VeayosChip].
enum VeayosChipTone {
  /// Neutral metadata chip.
  neutral,

  /// Brand / role chip.
  brand,

  /// Accent chip.
  accent,

  /// Critical / allergy chip.
  critical,

  /// Warning / expiring chip.
  warning,

  /// Success / synced chip.
  success,

  /// AI reference chip only — never use on clinical record data.
  ai,
}

/// Compact pill chip bound to VEAYOS semantic colour tokens.
class VeayosChip extends StatelessWidget {
  /// Creates a [VeayosChip].
  const VeayosChip({
    super.key,
    required this.label,
    this.tone = VeayosChipTone.neutral,
    this.icon,
    this.showDot = false,
  });

  final String label;
  final VeayosChipTone tone;
  final IconData? icon;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    final (Color bg, Color fg, Color? border) = switch (tone) {
      VeayosChipTone.neutral => (c.surfaceSunken, c.textSecondary, null),
      VeayosChipTone.brand => (c.surfaceBrandSubtle, c.textBrand, null),
      VeayosChipTone.accent => (c.surfaceAccentSubtle, c.textAccent, null),
      VeayosChipTone.critical => (c.statusCriticalBg, c.textCritical, null),
      VeayosChipTone.warning => (c.statusWarningBg, c.textWarning, null),
      VeayosChipTone.success => (c.statusSuccessBg, c.textSuccess, null),
      VeayosChipTone.ai => (c.surfaceAi, c.textAi, c.borderAi),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: VeayosSpace.s3,
        vertical: VeayosSpace.s1,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(VeayosRadius.pill),
        border: border != null
            ? Border.all(color: border, width: VeayosStroke.hairline)
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: VeayosSpace.s2,
              height: VeayosSpace.s2,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: VeayosSpace.s2),
          ],
          if (icon != null) ...[
            Icon(icon, size: VeayosSize.iconSm, color: fg),
            const SizedBox(width: VeayosSpace.s1),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: VeayosTypography.label.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
