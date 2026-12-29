// File: lib/core/widgets/veayos_medicine_line.dart
// Purpose: MedicineLine item for prescriptions with editing, allergy-flagged, and AI-traceable states.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import 'veayos_chip.dart';

/// Display states for [VeayosMedicineLine].
enum VeayosMedicineLineState {
  /// Standard saved prescription line.
  normal,

  /// Currently being edited.
  editing,

  /// Flagged for allergy or safety check.
  flagged,

  /// Inserted from an AI reference card — remains visually traceable.
  insertedFromAi,
}

/// Prescription line item showing medicine, dosage schedule, and safety/AI badges.
class VeayosMedicineLine extends StatelessWidget {
  /// Creates a [VeayosMedicineLine].
  const VeayosMedicineLine({
    super.key,
    required this.medicineName,
    required this.dosageSummary,
    required this.quantityText,
    this.state = VeayosMedicineLineState.normal,
    this.flagReason,
    this.onRemove,
  });

  final String medicineName;
  final String dosageSummary;
  final String quantityText;
  final VeayosMedicineLineState state;
  final String? flagReason;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    final Color bg = switch (state) {
      VeayosMedicineLineState.flagged => c.statusCriticalBg,
      VeayosMedicineLineState.insertedFromAi => c.surfaceAi,
      _ => c.surfaceDefault,
    };

    final Color borderColor = switch (state) {
      VeayosMedicineLineState.editing => c.borderFocus,
      VeayosMedicineLineState.flagged => c.borderCritical,
      VeayosMedicineLineState.insertedFromAi => c.borderAi,
      VeayosMedicineLineState.normal => c.borderDefault,
    };

    final double borderWidth = state == VeayosMedicineLineState.normal
        ? VeayosStroke.hairline
        : VeayosStroke.emphasis;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(VeayosRadius.md),
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: VeayosSpace.s3,
        vertical: VeayosSpace.s2,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: VeayosSpace.s2,
                  runSpacing: VeayosSpace.s1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      medicineName,
                      style: VeayosTypography.bodyDefaultStrong.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    if (state == VeayosMedicineLineState.insertedFromAi)
                      const VeayosChip(
                        label: 'Inserted from AI',
                        tone: VeayosChipTone.ai,
                      ),
                    if (state == VeayosMedicineLineState.flagged)
                      VeayosChip(
                        label: flagReason ?? 'Allergy warning',
                        tone: VeayosChipTone.critical,
                        showDot: true,
                      ),
                  ],
                ),
                const SizedBox(height: VeayosSpace.s1),
                Text(
                  dosageSummary,
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: VeayosSpace.s3),
          Text(
            quantityText,
            style: VeayosTypography.dataDefault.copyWith(color: c.textPrimary),
          ),
          if (onRemove != null) ...[
            const SizedBox(width: VeayosSpace.s2),
            IconButton(
              onPressed: onRemove,
              icon: const Icon(Icons.close),
              iconSize: VeayosSize.iconSm,
              color: c.textTertiary,
            ),
          ],
        ],
      ),
    );
  }
}
