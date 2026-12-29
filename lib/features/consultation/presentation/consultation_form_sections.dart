// File: lib/features/consultation/presentation/consultation_form_sections.dart
// Purpose: Five Consultation tabs (Complaints, History, Examination, Assessment, Prescription).

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../patients/domain/patient_models.dart';
import '../../vitals/domain/vitals_models.dart';
import '../data/icd10_catalog.dart';
import '../domain/consultation_models.dart';

/// Renders the active Consultation section in Structured or Free-text mode.
class ConsultationFormBody extends StatefulWidget {
  /// Creates a [ConsultationFormBody].
  const ConsultationFormBody({
    super.key,
    required this.selectedTab,
    required this.draft,
    required this.history,
    required this.vitals,
    required this.templates,
    required this.icd10Catalog,
    required this.onDraftChanged,
    required this.onAddVitals,
    required this.onApplyTemplate,
    required this.onSaveTemplate,
  });

  final int selectedTab;
  final ConsultationDraft draft;
  final PatientClinicalHistory history;
  final List<VitalsModel> vitals;
  final List<PrescriptionTemplateModel> templates;
  final Icd10Catalog icd10Catalog;
  final ValueChanged<ConsultationDraft> onDraftChanged;
  final void Function({
    int? bpSystolic,
    int? bpDiastolic,
    int? pulseBpm,
    double? tempF,
    int? spo2Pct,
    double? weightKg,
  })
  onAddVitals;
  final ValueChanged<PrescriptionTemplateModel> onApplyTemplate;
  final ValueChanged<String> onSaveTemplate;

  @override
  State<ConsultationFormBody> createState() => _ConsultationFormBodyState();
}

class _ConsultationFormBodyState extends State<ConsultationFormBody> {
  String _sys = '';
  String _dia = '';
  String _pulse = '';
  String _temp = '';
  String _spo2 = '';
  String _weight = '';
  String _icdQuery = '';
  String _templateName = '';
  String _medName = '';
  String _medDose = '';
  String _medFreq = '1-0-1';

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final isFree = d.noteMode == ConsultationNoteMode.freeText;

    return switch (widget.selectedTab) {
      0 => _buildComplaints(d, isFree),
      1 => _buildHistory(d, isFree),
      2 => _buildExamination(d, isFree),
      3 => _buildAssessment(d, isFree),
      _ => _buildPrescription(d),
    };
  }

  Widget _buildComplaints(ConsultationDraft d, bool isFree) {
    return VeayosSectionCard(
      title: 'Complaints',
      child: isFree
          ? _freeTextArea(
              label: 'Complaints (Free text)',
              initialValue: d.complaintsFreeText,
              onChanged: (v) =>
                  widget.onDraftChanged(d.copyWith(complaintsFreeText: v)),
            )
          : Column(
              children: [
                Wrap(
                  spacing: VeayosSpace.s3,
                  runSpacing: VeayosSpace.s3,
                  children: [
                    SizedBox(
                      width: 260,
                      child: VeayosField(
                        label: 'Chief complaint',
                        value: d.chiefComplaint,
                        onChanged: (v) => widget.onDraftChanged(
                          d.copyWith(chiefComplaint: v),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: VeayosField(
                        label: 'Onset',
                        value: d.onset,
                        onChanged: (v) =>
                            widget.onDraftChanged(d.copyWith(onset: v)),
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: VeayosField(
                        label: 'Duration',
                        value: d.duration,
                        onChanged: (v) =>
                            widget.onDraftChanged(d.copyWith(duration: v)),
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: VeayosField(
                        label: 'Severity',
                        value: d.severity,
                        onChanged: (v) =>
                            widget.onDraftChanged(d.copyWith(severity: v)),
                      ),
                    ),
                    SizedBox(
                      width: 210,
                      child: VeayosField(
                        label: 'Aggravated by',
                        value: d.aggravatingFactors,
                        onChanged: (v) => widget.onDraftChanged(
                          d.copyWith(aggravatingFactors: v),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 210,
                      child: VeayosField(
                        label: 'Relieved by',
                        value: d.relievingFactors,
                        onChanged: (v) => widget.onDraftChanged(
                          d.copyWith(relievingFactors: v),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _buildHistory(ConsultationDraft d, bool isFree) {
    return VeayosSectionCard(
      title: 'History',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s2,
            children: [
              for (final a in widget.history.allergies)
                VeayosChip(
                  label: 'Allergy: ${a.allergen}',
                  tone: VeayosChipTone.critical,
                  showDot: true,
                ),
              for (final cc in widget.history.chronicConditions)
                VeayosChip(
                  label: '${cc.conditionName} (${cc.status})',
                  tone: VeayosChipTone.brand,
                ),
              for (final fh in widget.history.familyHistory)
                VeayosChip(
                  label: '${fh['relation']}: ${fh['condition']}',
                  tone: VeayosChipTone.neutral,
                ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s3),
          _freeTextArea(
            label: isFree
                ? 'History (Free text)'
                : 'Past illness, surgery & notes',
            initialValue: d.historyNotes,
            onChanged: (v) =>
                widget.onDraftChanged(d.copyWith(historyNotes: v)),
          ),
        ],
      ),
    );
  }

  Widget _buildExamination(ConsultationDraft d, bool isFree) {
    final latest = widget.vitals.isNotEmpty ? widget.vitals.last : null;
    return VeayosSectionCard(
      title: 'Examination (Nurse vitals + Doctor reading)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latest != null) ...[
            VeayosVitalsRow(
              label: 'Latest Nurse/Recorded BP',
              value: (latest.bpSystolic != null && latest.bpDiastolic != null)
                  ? '${latest.bpSystolic}/${latest.bpDiastolic}'
                  : null,
              unit: 'mmHg',
            ),
            VeayosVitalsRow(
              label: 'Pulse / Temp / SpO2',
              value:
                  '${latest.pulseBpm ?? '—'} bpm · ${latest.tempF ?? '—'} °F · ${latest.spo2Pct ?? '—'}%',
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (!isFree) ...[
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 95,
                  child: VeayosField(
                    label: 'BP Sys',
                    isNumeric: true,
                    onChanged: (v) => _sys = v,
                  ),
                ),
                SizedBox(
                  width: 95,
                  child: VeayosField(
                    label: 'BP Dia',
                    isNumeric: true,
                    onChanged: (v) => _dia = v,
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: VeayosField(
                    label: 'Pulse',
                    isNumeric: true,
                    onChanged: (v) => _pulse = v,
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: VeayosField(
                    label: 'Temp °F',
                    isNumeric: true,
                    onChanged: (v) => _temp = v,
                  ),
                ),
                SizedBox(
                  width: 85,
                  child: VeayosField(
                    label: 'SpO2 %',
                    isNumeric: true,
                    onChanged: (v) => _spo2 = v,
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: VeayosField(
                    label: 'Weight kg',
                    isNumeric: true,
                    onChanged: (v) => _weight = v,
                  ),
                ),
                VeayosButton(
                  label: 'Add Reading',
                  size: VeayosButtonSize.sm,
                  variant: VeayosButtonVariant.secondary,
                  onPressed: () => widget.onAddVitals(
                    bpSystolic: int.tryParse(_sys.trim()),
                    bpDiastolic: int.tryParse(_dia.trim()),
                    pulseBpm: int.tryParse(_pulse.trim()),
                    tempF: double.tryParse(_temp.trim()),
                    spo2Pct: int.tryParse(_spo2.trim()),
                    weightKg: double.tryParse(_weight.trim()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          _freeTextArea(
            label: 'Systemic findings',
            initialValue: d.examinationNotes,
            onChanged: (v) =>
                widget.onDraftChanged(d.copyWith(examinationNotes: v)),
          ),
        ],
      ),
    );
  }

  Widget _buildAssessment(ConsultationDraft d, bool isFree) {
    final c = context.veayosColors;
    final icdMatches = widget.icd10Catalog.search(_icdQuery);

    return VeayosSectionCard(
      title: 'Assessment, ICD-10, Templates & Private Note',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s3,
            children: [
              SizedBox(
                width: 260,
                child: VeayosField(
                  label: 'Diagnosis',
                  value: d.diagnosisText,
                  onChanged: (v) =>
                      widget.onDraftChanged(d.copyWith(diagnosisText: v)),
                ),
              ),
              SizedBox(
                width: 220,
                child: VeayosField(
                  label: 'ICD-10 Search (User list only)',
                  value: d.icd10Code,
                  hint: widget.icd10Catalog.entries.isEmpty
                      ? 'No ICD-10 list loaded'
                      : 'Search ICD-10',
                  onChanged: (v) {
                    setState(() => _icdQuery = v);
                    widget.onDraftChanged(d.copyWith(icd10Code: v));
                  },
                ),
              ),
              SizedBox(
                width: 170,
                child: VeayosField(
                  label: 'Follow-up date',
                  value: d.followUpDate,
                  hint: 'YYYY-MM-DD',
                  isNumeric: true,
                  onChanged: (v) =>
                      widget.onDraftChanged(d.copyWith(followUpDate: v)),
                ),
              ),
            ],
          ),
          if (icdMatches.isNotEmpty) ...[
            const SizedBox(height: VeayosSpace.s2),
            Wrap(
              spacing: VeayosSpace.s2,
              children: [
                for (final m in icdMatches)
                  ActionChip(
                    label: Text('${m.code} · ${m.title}'),
                    onPressed: () => widget.onDraftChanged(
                      d.copyWith(icd10Code: m.code, diagnosisText: m.title),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: VeayosSpace.s3),
          _freeTextArea(
            label: 'Advice & instructions',
            initialValue: d.advice,
            onChanged: (v) => widget.onDraftChanged(d.copyWith(advice: v)),
          ),
          const SizedBox(height: VeayosSpace.s3),
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              for (final t in widget.templates)
                ActionChip(
                  label: Text('Template: ${t.name}'),
                  onPressed: () => widget.onApplyTemplate(t),
                ),
              SizedBox(
                width: 180,
                child: VeayosField(
                  label: 'Save as Template',
                  hint: 'Template name',
                  onChanged: (v) => _templateName = v,
                ),
              ),
              VeayosButton(
                label: 'Save Template',
                size: VeayosButtonSize.sm,
                variant: VeayosButtonVariant.secondary,
                onPressed: () => widget.onSaveTemplate(_templateName),
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s4),
          Row(
            children: [
              Text(
                'Private note',
                style: VeayosTypography.label.copyWith(color: c.textSecondary),
              ),
              const SizedBox(width: VeayosSpace.s2),
              const VeayosChip(
                label: 'Never printed on the prescription',
                tone: VeayosChipTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s1),
          _freeTextArea(
            label: 'Doctor-only private note',
            initialValue: d.privateNoteText,
            onChanged: (v) =>
                widget.onDraftChanged(d.copyWith(privateNoteText: v)),
          ),
        ],
      ),
    );
  }

  Widget _buildPrescription(ConsultationDraft d) {
    final allergies = widget.history.allergies
        .map((a) => a.allergen.toLowerCase())
        .toList();

    return VeayosSectionCard(
      title: 'Prescription Draft (${d.rxLines.length})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: 180,
                child: VeayosField(
                  label: 'Medicine',
                  hint: 'Medicine name',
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
              SizedBox(
                width: 100,
                child: VeayosField(
                  label: 'Frequency',
                  value: _medFreq,
                  isNumeric: true,
                  onChanged: (v) => _medFreq = v,
                ),
              ),
              VeayosButton(
                label: 'Add Line',
                size: VeayosButtonSize.sm,
                onPressed: () {
                  if (_medName.trim().isEmpty) return;
                  final line = DraftRxLine(
                    medicineId:
                        'custom-${DateTime.now().millisecondsSinceEpoch}',
                    medicineName: _medName.trim(),
                    genericName: _medName.trim(),
                    drugClass: '',
                    dose: _medDose.trim(),
                    frequency: _medFreq.trim(),
                    durationDays: 5,
                    quantity: 10,
                  );
                  widget.onDraftChanged(
                    d.copyWith(rxLines: [...d.rxLines, line]),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s3),
          for (var i = 0; i < d.rxLines.length; i++) ...[
            Builder(
              builder: (context) {
                final line = d.rxLines[i];
                final hit = allergies.any(
                  (a) =>
                      line.medicineName.toLowerCase().contains(a) ||
                      line.genericName.toLowerCase().contains(a),
                );
                return VeayosMedicineLine(
                  medicineName: '${line.medicineName} ${line.dose}',
                  dosageSummary:
                      '${line.frequency} · ${line.mealTiming} · ${line.durationDays} days',
                  quantityText: '${line.quantity}',
                  state: hit
                      ? VeayosMedicineLineState.flagged
                      : VeayosMedicineLineState.normal,
                  flagReason: hit ? 'Matches patient allergy' : null,
                  onRemove: () {
                    final next = [...d.rxLines]..removeAt(i);
                    widget.onDraftChanged(d.copyWith(rxLines: next));
                  },
                );
              },
            ),
            const SizedBox(height: VeayosSpace.s2),
          ],
        ],
      ),
    );
  }

  Widget _freeTextArea({
    required String label,
    required String initialValue,
    required ValueChanged<String> onChanged,
  }) {
    final c = context.veayosColors;
    return TextFormField(
      key: ValueKey('$label-${widget.selectedTab}-${widget.draft.patientId}'),
      initialValue: initialValue,
      maxLines: 4,
      onChanged: onChanged,
      style: VeayosTypography.bodySmall.copyWith(color: c.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: VeayosTypography.label.copyWith(color: c.textSecondary),
        filled: true,
        fillColor: c.surfaceSunken,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VeayosRadius.md),
          borderSide: BorderSide(color: c.borderDefault),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VeayosRadius.md),
          borderSide: BorderSide(
            color: c.borderFocus,
            width: VeayosStroke.focus,
          ),
        ),
      ),
    );
  }
}
