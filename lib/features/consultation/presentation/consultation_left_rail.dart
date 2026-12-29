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
class ConsultationLeftRail extends StatefulWidget {
  /// Creates a [ConsultationLeftRail].
  const ConsultationLeftRail({
    super.key,
    required this.history,
    required this.currentComplaint,
    this.onAddAllergy,
    this.onCompareVisit,
  });

  final PatientClinicalHistory history;
  final String currentComplaint;
  final Future<void> Function(String allergen, String severity)? onAddAllergy;
  final ValueChanged<VisitTimelineItem>? onCompareVisit;

  @override
  State<ConsultationLeftRail> createState() => _ConsultationLeftRailState();
}

class _ConsultationLeftRailState extends State<ConsultationLeftRail> {
  bool _addingAllergy = false;
  final _allergenCtrl = TextEditingController();
  String _severity = 'Severe';

  @override
  void dispose() {
    _allergenCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitAllergy() async {
    final allergen = _allergenCtrl.text.trim();
    if (allergen.isEmpty || widget.onAddAllergy == null) return;
    await widget.onAddAllergy!(allergen, _severity);
    if (!mounted) return;
    _allergenCtrl.clear();
    setState(() => _addingAllergy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final history = widget.history;
    final currentComplaint = widget.currentComplaint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Pinned Allergies card — stays visible at the top for patient safety.
        VeayosSectionCard(
          title: 'Recorded allergies',
          state: history.allergies.isEmpty && !_addingAllergy
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage: 'No recorded allergies.',
          trailing: widget.onAddAllergy == null
              ? null
              : InkWell(
                  borderRadius: BorderRadius.circular(VeayosRadius.sm),
                  onTap: () => setState(() => _addingAllergy = !_addingAllergy),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: VeayosSpace.s2,
                      vertical: 2,
                    ),
                    child: Text(
                      _addingAllergy ? 'Close' : '+ Add',
                      style: VeayosTypography.label.copyWith(
                        color: c.textAccent,
                      ),
                    ),
                  ),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_addingAllergy) ...[
                VeayosField(
                  label: 'Allergen',
                  hint: 'e.g. Penicillin, Sulfa',
                  controller: _allergenCtrl,
                  onSubmitted: (_) => _submitAllergy(),
                ),
                const SizedBox(height: VeayosSpace.s2),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _severity,
                        isDense: true,
                        decoration: InputDecoration(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: VeayosSpace.s2,
                            vertical: VeayosSpace.s1,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              VeayosRadius.md,
                            ),
                          ),
                        ),
                        items: const ['Mild', 'Moderate', 'Severe']
                            .map(
                              (s) => DropdownMenuItem(value: s, child: Text(s)),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _severity = v);
                        },
                      ),
                    ),
                    const SizedBox(width: VeayosSpace.s2),
                    VeayosButton(
                      label: 'Save',
                      size: VeayosButtonSize.sm,
                      onPressed: _submitAllergy,
                    ),
                  ],
                ),
                if (history.allergies.isNotEmpty)
                  const SizedBox(height: VeayosSpace.s3),
              ],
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
                  onTap: widget.onCompareVisit == null
                      ? null
                      : () => widget.onCompareVisit!(v),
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
