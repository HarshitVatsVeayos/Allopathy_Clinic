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
import '../data/medicine_master.dart';
import '../data/rx_phrase_catalog.dart';
import '../domain/consultation_models.dart';
import 'consultation_rx_section.dart';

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
    required this.medicines,
    required this.favouriteIds,
    required this.icd10Catalog,
    required this.onDraftChanged,
    required this.onAddVitals,
    required this.onToggleFavourite,
    required this.onApplyTemplate,
    required this.onSaveTemplate,
  });

  final int selectedTab;
  final ConsultationDraft draft;
  final PatientClinicalHistory history;
  final List<VitalsModel> vitals;
  final List<PrescriptionTemplateModel> templates;
  final List<MedicineMasterItem> medicines;
  final Set<String> favouriteIds;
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
  final ValueChanged<String> onToggleFavourite;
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
  int _adviceRev = 0;

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final isFree = d.noteMode == ConsultationNoteMode.freeText;

    return switch (widget.selectedTab) {
      0 => _buildComplaints(d, isFree),
      1 => _buildHistory(d, isFree),
      2 => _buildExamination(d, isFree),
      3 => _buildAssessment(d, isFree),
      _ => ConsultationRxSection(
        draft: d,
        allergies: widget.history.allergies,
        medicines: widget.medicines,
        favouriteIds: widget.favouriteIds,
        templates: widget.templates,
        onDraftChanged: widget.onDraftChanged,
        onToggleFavourite: widget.onToggleFavourite,
        onApplyTemplate: widget.onApplyTemplate,
        onSaveTemplate: widget.onSaveTemplate,
      ),
    };
  }

  Widget _responsiveRow(
    BuildContext context,
    List<(int flex, Widget child)> cells,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 560) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cells.length; i++) ...[
                cells[i].$2,
                if (i < cells.length - 1)
                  const SizedBox(height: VeayosSpace.s3),
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < cells.length; i++) ...[
              Expanded(flex: cells[i].$1, child: cells[i].$2),
              if (i < cells.length - 1) const SizedBox(width: VeayosSpace.s3),
            ],
          ],
        );
      },
    );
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
          : Builder(
              builder: (context) => Column(
                children: [
                  _responsiveRow(context, [
                    (
                      3,
                      VeayosField(
                        label: 'Chief complaint',
                        hint: 'e.g. Fever with dry cough',
                        value: d.chiefComplaint,
                        onChanged: (v) => widget.onDraftChanged(
                          d.copyWith(chiefComplaint: v),
                        ),
                      ),
                    ),
                    (
                      1,
                      VeayosField(
                        label: 'Onset',
                        hint: '3 days ago',
                        value: d.onset,
                        onChanged: (v) =>
                            widget.onDraftChanged(d.copyWith(onset: v)),
                      ),
                    ),
                    (
                      1,
                      VeayosField(
                        label: 'Severity',
                        hint: 'Moderate',
                        value: d.severity,
                        onChanged: (v) =>
                            widget.onDraftChanged(d.copyWith(severity: v)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: VeayosSpace.s3),
                  _responsiveRow(context, [
                    (
                      1,
                      VeayosField(
                        label: 'Duration',
                        hint: '3 days',
                        value: d.duration,
                        onChanged: (v) =>
                            widget.onDraftChanged(d.copyWith(duration: v)),
                      ),
                    ),
                    (
                      2,
                      VeayosField(
                        label: 'Aggravated by',
                        hint: 'Cold air, night',
                        value: d.aggravatingFactors,
                        onChanged: (v) => widget.onDraftChanged(
                          d.copyWith(aggravatingFactors: v),
                        ),
                      ),
                    ),
                    (
                      2,
                      VeayosField(
                        label: 'Relieved by',
                        hint: 'Warm fluids, rest',
                        value: d.relievingFactors,
                        onChanged: (v) => widget.onDraftChanged(
                          d.copyWith(relievingFactors: v),
                        ),
                      ),
                    ),
                  ]),
                ],
              ),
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
            Builder(
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _responsiveRow(context, [
                    (
                      1,
                      VeayosField(
                        label: 'BP Sys',
                        hint: '120',
                        isNumeric: true,
                        onChanged: (v) => _sys = v,
                      ),
                    ),
                    (
                      1,
                      VeayosField(
                        label: 'BP Dia',
                        hint: '80',
                        isNumeric: true,
                        onChanged: (v) => _dia = v,
                      ),
                    ),
                    (
                      1,
                      VeayosField(
                        label: 'Pulse',
                        hint: '78',
                        isNumeric: true,
                        onChanged: (v) => _pulse = v,
                      ),
                    ),
                    (
                      1,
                      VeayosField(
                        label: 'Temp °F',
                        hint: '98.6',
                        isNumeric: true,
                        onChanged: (v) => _temp = v,
                      ),
                    ),
                    (
                      1,
                      VeayosField(
                        label: 'SpO2 %',
                        hint: '98',
                        isNumeric: true,
                        onChanged: (v) => _spo2 = v,
                      ),
                    ),
                    (
                      1,
                      VeayosField(
                        label: 'Weight kg',
                        hint: '65',
                        isNumeric: true,
                        onChanged: (v) => _weight = v,
                      ),
                    ),
                  ]),
                  const SizedBox(height: VeayosSpace.s2),
                  Align(
                    alignment: Alignment.centerRight,
                    child: VeayosButton(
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
                  ),
                ],
              ),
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
          Builder(
            builder: (context) => _responsiveRow(context, [
              (
                2,
                VeayosField(
                  label: 'Diagnosis',
                  hint: 'Provisional diagnosis',
                  value: d.diagnosisText,
                  onChanged: (v) =>
                      widget.onDraftChanged(d.copyWith(diagnosisText: v)),
                ),
              ),
              (
                2,
                VeayosField(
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
              (
                1,
                VeayosField(
                  label: 'Follow-up date',
                  value: d.followUpDate,
                  hint: 'YYYY-MM-DD',
                  isNumeric: true,
                  onChanged: (v) =>
                      widget.onDraftChanged(d.copyWith(followUpDate: v)),
                ),
              ),
            ]),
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
          Wrap(
            spacing: VeayosSpace.s1,
            runSpacing: VeayosSpace.s1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Fixed Advice Presets (EN / HI / MR):',
                style: VeayosTypography.caption.copyWith(
                  color: c.textSecondary,
                ),
              ),
              for (final preset in RxPhraseCatalog.fixedAdvicePresets)
                for (final lang in RxInstructionLanguage.values)
                  ActionChip(
                    label: Text('${lang.shortCode}: ${preset[lang]!}'),
                    onPressed: () {
                      final nextAdvice = d.advice.trim().isEmpty
                          ? preset[lang]!
                          : '${d.advice.trim()}\n${preset[lang]!}';
                      setState(() => _adviceRev++);
                      widget.onDraftChanged(d.copyWith(advice: nextAdvice));
                    },
                  ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s2),
          _freeTextArea(
            label: 'Advice & instructions (Free text stays verbatim)',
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

  Widget _freeTextArea({
    required String label,
    required String initialValue,
    required ValueChanged<String> onChanged,
  }) {
    final c = context.veayosColors;
    return TextFormField(
      key: ValueKey(
        '$label-${widget.selectedTab}-${widget.draft.patientId}-$_adviceRev',
      ),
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
