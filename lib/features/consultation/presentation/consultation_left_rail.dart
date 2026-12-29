// File: lib/features/consultation/presentation/consultation_left_rail.dart
// Purpose: 286px Patient context rail with pinned allergies, chronic conditions, complaint, meds, and visits.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../patients/domain/patient_models.dart';

/// Left patient-context rail matching `consultation-light.html` / `consultation-dark.html`.
/// Allergies are pinned at the top and never scroll out of view.
class ConsultationLeftRail extends StatelessWidget {
  /// Creates a [ConsultationLeftRail].
  const ConsultationLeftRail({
    super.key,
    required this.history,
    required this.currentComplaint,
    this.onCompareVisit,
  });

  final PatientClinicalHistory history;
  final String currentComplaint;
  final ValueChanged<VisitTimelineItem>? onCompareVisit;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Pinned Allergies card — stays visible at the top for patient safety.
        VeayosSectionCard(
          title: 'Recorded allergies',
          state: history.allergies.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'No recorded allergies.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final a in history.allergies) ...[
                Text(
                  a.allergen,
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textCritical,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${a.severity} · ${a.type}',
                  style: VeayosTypography.caption.copyWith(
                    color: c.textTertiary,
                  ),
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s3),
        VeayosSectionCard(
          title: 'Chronic conditions',
          state: history.chronicConditions.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'None recorded.',
          child: Wrap(
            spacing: VeayosSpace.s1,
            runSpacing: VeayosSpace.s1,
            children: [
              for (final cc in history.chronicConditions)
                VeayosChip(
                  label: '${cc.conditionName} (${cc.status})',
                  tone: VeayosChipTone.brand,
                ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s3),
        VeayosSectionCard(
          title: 'Current complaint',
          state: currentComplaint.trim().isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'Enter complaint in centre form.',
          child: Text(
            currentComplaint,
            style: VeayosTypography.bodySmall.copyWith(color: c.textPrimary),
          ),
        ),
        const SizedBox(height: VeayosSpace.s3),
        VeayosSectionCard(
          title: 'Current medicines',
          state: history.currentMedicines.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'No current medicines.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final m in history.currentMedicines) ...[
                Text(
                  '${m['medicineName'] ?? ''} ${m['dose'] ?? ''}',
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${m['frequency'] ?? ''}',
                  style: VeayosTypography.caption.copyWith(
                    color: c.textTertiary,
                  ),
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s3),
        VeayosSectionCard(
          title: 'Earlier visits',
          state: history.visits.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'First visit at clinic.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final v in history.visits.take(5))
                InkWell(
                  onTap: onCompareVisit == null
                      ? null
                      : () => onCompareVisit!(v),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: VeayosSpace.s2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'v${v.version} · ${v.status}',
                          style: VeayosTypography.bodySmall.copyWith(
                            color: c.textBrand,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          v.chiefComplaint,
                          style: VeayosTypography.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
