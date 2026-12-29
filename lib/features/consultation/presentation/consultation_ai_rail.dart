// File: lib/features/consultation/presentation/consultation_ai_rail.dart
// Purpose: 326px Medicine AI rail (collapses to 48px edge tab at 1366px) matching design rules.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';

/// Subordinate Medicine AI rail; never auto-writes to prescription.
class ConsultationAiRail extends StatelessWidget {
  /// Creates a [ConsultationAiRail].
  const ConsultationAiRail({
    super.key,
    required this.isEnabled,
    required this.isOffline,
    required this.onToggleEnabled,
    this.onCloseOverlay,
  });

  final bool isEnabled;
  final bool isOffline;
  final ValueChanged<bool> onToggleEnabled;
  final VoidCallback? onCloseOverlay;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: VeayosSpace.s2,
              height: VeayosSpace.s2,
              decoration: BoxDecoration(
                color: c.textAi,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: VeayosSpace.s2),
            Text(
              'MEDICINE AI',
              style: VeayosTypography.labelAllcaps.copyWith(color: c.textAi),
            ),
            const Spacer(),
            if (onCloseOverlay != null)
              IconButton(
                onPressed: onCloseOverlay,
                icon: const Icon(Icons.close),
                iconSize: VeayosSize.iconSm,
              ),
            Switch(value: isEnabled, onChanged: onToggleEnabled),
          ],
        ),
        const SizedBox(height: VeayosSpace.s3),
        VeayosSectionCard(
          title: isEnabled
              ? 'Medicine AI unavailable'
              : 'Medicine AI turned off',
          state: VeayosSectionState.offlineDisabled,
          offlineReason: !isEnabled
              ? 'Turned off by clinician. No AI service is connected in this build; clinical drafting and TEST allergy warnings continue.'
              : isOffline
              ? 'Offline, and no AI service is connected in this build. Clinical consultation and prescription drafting continue locally.'
              : 'No AI service is connected in this build. Allergy class checks use the labelled TEST list only.',
        ),
        const SizedBox(height: VeayosSpace.s3),
        Text(
          'No AI service is connected in this build. A missing alert never implies a medicine or combination is safe.',
          style: VeayosTypography.caption.copyWith(color: c.textTertiary),
        ),
      ],
    );
  }
}

/// 48px edge tab shown at 1366px width so the AI rail never shrinks or causes horizontal scroll.
class CollapsedAiTab extends StatelessWidget {
  /// Creates a [CollapsedAiTab].
  const CollapsedAiTab({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return InkWell(
      onTap: onTap,
      child: Container(
        width: VeayosSpace.s12,
        decoration: BoxDecoration(
          color: c.surfaceAi,
          borderRadius: BorderRadius.circular(VeayosRadius.lg),
          border: Border.all(color: c.borderAi, width: VeayosStroke.hairline),
        ),
        padding: const EdgeInsets.symmetric(vertical: VeayosSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              size: VeayosSize.iconMd,
              color: c.textAi,
            ),
            const SizedBox(height: VeayosSpace.s2),
            RotatedBox(
              quarterTurns: 3,
              child: Text(
                'Medicine AI',
                style: VeayosTypography.label.copyWith(color: c.textAi),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
