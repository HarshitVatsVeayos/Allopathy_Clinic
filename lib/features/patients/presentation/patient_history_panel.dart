// File: lib/features/patients/presentation/patient_history_panel.dart
// Purpose: Clinical history (allergies, conditions, medicines, family history) and visit timeline panel.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/patient_models.dart';

/// Displays and allows Doctor editing of clinical history and visit timeline.
class PatientHistoryPanel extends StatefulWidget {
  /// Creates a [PatientHistoryPanel].
  const PatientHistoryPanel({
    super.key,
    required this.history,
    required this.isLoading,
    required this.onAddAllergy,
    required this.onAddCondition,
    required this.onAddFamilyHistory,
    required this.onAddCurrentMedicine,
    this.onAddPastHistory,
    this.onInspectVisit,
  });

  final PatientClinicalHistory? history;
  final bool isLoading;
  final ValueChanged<String> onAddAllergy;
  final ValueChanged<String> onAddCondition;
  final void Function(String relation, String condition) onAddFamilyHistory;
  final void Function(String medicine, String dose) onAddCurrentMedicine;
  final void Function(String category, String description, String yearOrDate)?
  onAddPastHistory;
  final ValueChanged<VisitTimelineItem>? onInspectVisit;

  @override
  State<PatientHistoryPanel> createState() => _PatientHistoryPanelState();
}

class _PatientHistoryPanelState extends State<PatientHistoryPanel> {
  String _allergen = '';
  String _condition = '';
  String _relation = '';
  String _familyCond = '';
  String _medName = '';
  String _medDose = '';
  String _pastCategory = 'PastIllness';
  String _pastDesc = '';
  String _pastYear = '';

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final h = widget.history;

    if (widget.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VeayosSectionCard(
          title: 'Allergies, Chronic Conditions, Medicines & Family History',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 180,
                    child: VeayosField(
                      label: 'Allergy',
                      hint: 'Penicillin',
                      onChanged: (v) => _allergen = v,
                    ),
                  ),
                  VeayosButton(
                    label: 'Add Allergy',
                    onPressed: () {
                      if (_allergen.trim().isNotEmpty) {
                        widget.onAddAllergy(_allergen.trim());
                      }
                    },
                  ),
                  SizedBox(
                    width: 180,
                    child: VeayosField(
                      label: 'Chronic Condition',
                      hint: 'Diabetes',
                      onChanged: (v) => _condition = v,
                    ),
                  ),
                  VeayosButton(
                    label: 'Add Condition',
                    variant: VeayosButtonVariant.secondary,
                    onPressed: () {
                      if (_condition.trim().isNotEmpty) {
                        widget.onAddCondition(_condition.trim());
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 130,
                    child: VeayosField(
                      label: 'Relation',
                      hint: 'Father',
                      onChanged: (v) => _relation = v,
                    ),
                  ),
                  SizedBox(
                    width: 160,
                    child: VeayosField(
                      label: 'Family Condition',
                      hint: 'Hypertension',
                      onChanged: (v) => _familyCond = v,
                    ),
                  ),
                  VeayosButton(
                    label: 'Add Family',
                    variant: VeayosButtonVariant.secondary,
                    onPressed: () {
                      if (_relation.trim().isNotEmpty &&
                          _familyCond.trim().isNotEmpty) {
                        widget.onAddFamilyHistory(
                          _relation.trim(),
                          _familyCond.trim(),
                        );
                      }
                    },
                  ),
                  SizedBox(
                    width: 160,
                    child: VeayosField(
                      label: 'Current Medicine',
                      hint: 'Metformin',
                      onChanged: (v) => _medName = v,
                    ),
                  ),
                  SizedBox(
                    width: 110,
                    child: VeayosField(
                      label: 'Dose',
                      hint: '500 mg',
                      onChanged: (v) => _medDose = v,
                    ),
                  ),
                  VeayosButton(
                    label: 'Add Medicine',
                    variant: VeayosButtonVariant.secondary,
                    onPressed: () {
                      if (_medName.trim().isNotEmpty) {
                        widget.onAddCurrentMedicine(
                          _medName.trim(),
                          _medDose.trim(),
                        );
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                children: [
                  for (final cc in h?.chronicConditions ?? [])
                    VeayosChip(
                      label: '${cc.conditionName} (${cc.status})',
                      tone: VeayosChipTone.brand,
                    ),
                  for (final fh in h?.familyHistory ?? [])
                    VeayosChip(
                      label: '${fh['relation']}: ${fh['condition']}',
                      tone: VeayosChipTone.neutral,
                    ),
                  for (final cm in h?.currentMedicines ?? [])
                    VeayosChip(
                      label: '${cm['medicineName']} ${cm['dose'] ?? ''}',
                      tone: VeayosChipTone.accent,
                    ),
                  for (final ph in h?.pastHistory ?? [])
                    VeayosChip(
                      label:
                          '${ph.category}: ${ph.description}${ph.yearOrDate != null ? ' (${ph.yearOrDate})' : ''}',
                      tone: VeayosChipTone.warning,
                    ),
                ],
              ),
              if (widget.onAddPastHistory != null) ...[
                const SizedBox(height: VeayosSpace.s3),
                Wrap(
                  spacing: VeayosSpace.s2,
                  runSpacing: VeayosSpace.s2,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    DropdownButton<String>(
                      value: _pastCategory,
                      items:
                          const [
                                'PastIllness',
                                'Surgery',
                                'Hospitalization',
                                'Other',
                              ]
                              .map(
                                (cat) => DropdownMenuItem(
                                  value: cat,
                                  child: Text(cat),
                                ),
                              )
                              .toList(),
                      onChanged: (v) =>
                          setState(() => _pastCategory = v ?? 'PastIllness'),
                    ),
                    SizedBox(
                      width: 190,
                      child: VeayosField(
                        label: 'Past History / Surgery',
                        hint: 'Appendectomy / Typhoid',
                        onChanged: (v) => _pastDesc = v,
                      ),
                    ),
                    SizedBox(
                      width: 155,
                      child: VeayosDateField(
                        label: 'Year/Date',
                        hint: '2021 or Date',
                        value: _pastYear,
                        allowClear: true,
                        onChanged: (v) => _pastYear = v,
                      ),
                    ),
                    VeayosButton(
                      label: 'Add Past History',
                      variant: VeayosButtonVariant.secondary,
                      onPressed: () {
                        if (_pastDesc.trim().isNotEmpty) {
                          widget.onAddPastHistory!(
                            _pastCategory,
                            _pastDesc.trim(),
                            _pastYear.trim(),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Visit Timeline',
          state: (h?.visits.isEmpty ?? true)
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'No previous visits recorded.',
          child: Column(
            children: [
              for (final v in h?.visits ?? [])
                ListTile(
                  onTap: widget.onInspectVisit == null
                      ? null
                      : () => widget.onInspectVisit!(v),
                  leading: VeayosChip(
                    label: 'v${v.version} · ${v.status}',
                    tone: v.status == 'Signed'
                        ? VeayosChipTone.success
                        : VeayosChipTone.neutral,
                  ),
                  title: Text(
                    v.chiefComplaint,
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    v.createdAt,
                    style: VeayosTypography.caption.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                  trailing: widget.onInspectVisit == null
                      ? null
                      : VeayosButton(
                          label: 'Details',
                          size: VeayosButtonSize.sm,
                          variant: VeayosButtonVariant.secondary,
                          onPressed: () => widget.onInspectVisit!(v),
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
