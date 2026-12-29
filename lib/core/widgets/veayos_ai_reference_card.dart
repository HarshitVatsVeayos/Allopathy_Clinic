// File: lib/core/widgets/veayos_ai_reference_card.dart
// Purpose: Subordinate AI reference card with explicit Insert/Dismiss actions and disclaimer.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import 'veayos_chip.dart';

/// Categories of Medicine AI reference cards.
enum VeayosAiCardType {
  /// Drug-drug interaction alert.
  interaction,

  /// Renal eGFR dose check.
  renal,

  /// Pregnancy safety flag.
  pregnancy,

  /// Record-aware medicine reference.
  reference,

  /// Visit summary.
  summary,
}

/// Off-brand AI reference card; nothing is ever auto-written into the prescription.
class VeayosAiReferenceCard extends StatelessWidget {
  /// Creates a [VeayosAiReferenceCard].
  const VeayosAiReferenceCard({
    super.key,
    required this.type,
    required this.title,
    required this.body,
    this.onInsert,
    this.onDismiss,
  });

  final VeayosAiCardType type;
  final String title;
  final String body;
  final VoidCallback? onInsert;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    final String typeLabel = switch (type) {
      VeayosAiCardType.interaction => 'Interaction alert',
      VeayosAiCardType.renal => 'Renal check',
      VeayosAiCardType.pregnancy => 'Pregnancy safety',
      VeayosAiCardType.reference => 'Medicine reference',
      VeayosAiCardType.summary => 'Visit summary',
    };

    final Color titleColor = switch (type) {
      VeayosAiCardType.interaction => c.textCritical,
      VeayosAiCardType.renal || VeayosAiCardType.pregnancy => c.textWarning,
      VeayosAiCardType.reference || VeayosAiCardType.summary => c.textPrimary,
    };

    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topRight: Radius.circular(VeayosRadius.lg),
        bottomRight: Radius.circular(VeayosRadius.lg),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: c.surfaceAi,
          border: Border(
            left: BorderSide(color: c.borderAi, width: VeayosStroke.aiRule),
            top: BorderSide(
              color: c.borderDefault,
              width: VeayosStroke.hairline,
            ),
            right: BorderSide(
              color: c.borderDefault,
              width: VeayosStroke.hairline,
            ),
            bottom: BorderSide(
              color: c.borderDefault,
              width: VeayosStroke.hairline,
            ),
          ),
        ),
        padding: const EdgeInsets.all(VeayosSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const VeayosChip(
                  label: 'AI reference',
                  tone: VeayosChipTone.ai,
                ),
                const SizedBox(width: VeayosSpace.s2),
                Text(
                  typeLabel.toUpperCase(),
                  style: VeayosTypography.caption.copyWith(color: c.textAi),
                ),
              ],
            ),
            const SizedBox(height: VeayosSpace.s2),
            Text(
              title,
              style: VeayosTypography.bodySmall.copyWith(
                color: titleColor,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: VeayosSpace.s1),
            Text(
              body,
              style: VeayosTypography.label.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: VeayosSpace.s3),
            Row(
              children: [
                if (onInsert != null)
                  OutlinedButton(
                    onPressed: onInsert,
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: c.borderAi),
                      foregroundColor: c.textAi,
                      padding: const EdgeInsets.symmetric(
                        horizontal: VeayosSpace.s3,
                        vertical: VeayosSpace.s1,
                      ),
                    ),
                    child: Text(
                      'Insert into Rx',
                      style: VeayosTypography.label.copyWith(color: c.textAi),
                    ),
                  ),
                if (onDismiss != null) ...[
                  const SizedBox(width: VeayosSpace.s2),
                  TextButton(
                    onPressed: onDismiss,
                    child: Text(
                      'Dismiss',
                      style: VeayosTypography.label.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: VeayosSpace.s2),
            Text(
              'Alerts assist. A missing alert does not mean a combination is safe.',
              style: VeayosTypography.caption.copyWith(color: c.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}
