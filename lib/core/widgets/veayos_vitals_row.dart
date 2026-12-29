// File: lib/core/widgets/veayos_vitals_row.dart
// Purpose: VitalsRow with default, out-of-range, and not-recorded states in tabular mono font.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import 'veayos_chip.dart';

/// Display states for [VeayosVitalsRow].
enum VeayosVitalsState {
  /// Recorded within expected range.
  normal,

  /// Recorded out of range — shows a non-alarming warning flag rather than a red input.
  outOfRange,

  /// Not recorded yet.
  notRecorded,
}

/// Single vital-sign row with aligned `RobotoMono` numeric value and optional flag.
class VeayosVitalsRow extends StatelessWidget {
  /// Creates a [VeayosVitalsRow].
  const VeayosVitalsRow({
    super.key,
    required this.label,
    this.value,
    this.unit = '',
    this.state = VeayosVitalsState.normal,
    this.flagText = 'Out of range',
  });

  final String label;
  final String? value;
  final String unit;
  final VeayosVitalsState state;
  final String flagText;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final notRecorded =
        state == VeayosVitalsState.notRecorded ||
        value == null ||
        value!.isEmpty;

    return Container(
      constraints: const BoxConstraints(minHeight: VeayosSize.rowDefault),
      padding: const EdgeInsets.symmetric(
        horizontal: VeayosSpace.s3,
        vertical: VeayosSpace.s2,
      ),
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        border: Border(
          bottom: BorderSide(
            color: c.borderDefault,
            width: VeayosStroke.hairline,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: VeayosTypography.bodySmall.copyWith(
                color: c.textSecondary,
              ),
            ),
          ),
          if (state == VeayosVitalsState.outOfRange) ...[
            VeayosChip(label: flagText, tone: VeayosChipTone.warning),
            const SizedBox(width: VeayosSpace.s3),
          ],
          Text(
            notRecorded ? '—' : value!,
            style: VeayosTypography.dataDefault.copyWith(
              color: notRecorded ? c.textTertiary : c.textPrimary,
            ),
          ),
          if (!notRecorded && unit.isNotEmpty) ...[
            const SizedBox(width: VeayosSpace.s1),
            Text(
              unit,
              style: VeayosTypography.caption.copyWith(color: c.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}
