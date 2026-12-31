// File: lib/features/consultation/presentation/consultation_form_sections.dart
// Purpose: Scrollable Consultation sections (Complaints, History & Care, Examination, Assessment & Labs, Prescription, Follow-up & Advice, Visit Summary).

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../patients/domain/patient_models.dart';
import '../../preventive_care/presentation/preventive_screen.dart';
import '../../vitals/domain/vitals_models.dart';
import '../../vitals/presentation/vitals_screen.dart';
import '../data/icd10_catalog.dart';
import '../data/medicine_master.dart';
import '../data/rx_phrase_catalog.dart';
import '../domain/consultation_models.dart';
import 'consultation_rx_section.dart';

/// Renders all Consultation sections in one smooth vertical scroll synced with the top step pills.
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
    this.sectionKeys,
    this.labPanel,
    this.onOpenReview,
    this.onQuickPrintRx,
    this.onCreateAmendment,
    this.quickPrinting = false,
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
  final List<GlobalKey>? sectionKeys;
  final Widget? labPanel;
  final VoidCallback? onOpenReview;
  final VoidCallback? onQuickPrintRx;
  final VoidCallback? onCreateAmendment;
  final bool quickPrinting;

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
  int _followUpRev = 0;
  int _historySubView =
      0; // 0: History notes, 1: Care (Diabetes/BP & Vaccines), 2: Vitals trends

  Widget _anchor(int index, Widget child) {
    final keys = widget.sectionKeys;
    final key = (keys != null && index < keys.length) ? keys[index] : null;
    return KeyedSubtree(key: key, child: child);
  }

  String _isoDaysFromNow(int days) {
    final dt = DateTime.now().add(Duration(days: days));
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$mm-$dd';
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final isFree = d.noteMode == ConsultationNoteMode.freeText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _anchor(0, _buildComplaints(d, isFree)),
        const SizedBox(height: VeayosSpace.s4),
        _anchor(1, _buildHistory(d, isFree)),
        const SizedBox(height: VeayosSpace.s4),
        _anchor(2, _buildExamination(d, isFree)),
        const SizedBox(height: VeayosSpace.s4),
        _anchor(
          3,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildDiagnosisSection(d),
              if (widget.labPanel != null) ...[
                const SizedBox(height: VeayosSpace.s4),
                widget.labPanel!,
              ],
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        _anchor(
          4,
          ConsultationRxSection(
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
        ),
        const SizedBox(height: VeayosSpace.s4),
        _anchor(5, _buildFollowUpAndAdvice(d)),
        const SizedBox(height: VeayosSpace.s4),
        _anchor(6, _buildVisitSummaryCard(d)),
      ],
    );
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
      title: 'History, Care & Vitals',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: VeayosSpace.s1,
            runSpacing: VeayosSpace.s1,
            children: [
              ChoiceChip(
                label: const Text('History'),
                selected: _historySubView == 0,
                onSelected: (_) => setState(() => _historySubView = 0),
              ),
              ChoiceChip(
                label: const Text('Care (Diabetes/BP & Vaccines)'),
                selected: _historySubView == 1,
                onSelected: (_) => setState(() => _historySubView = 1),
              ),
              ChoiceChip(
                label: const Text('Vitals Trends'),
                selected: _historySubView == 2,
                onSelected: (_) => setState(() => _historySubView = 2),
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s3),
          if (_historySubView == 1)
            SizedBox(
              height: 520,
              child: PreventiveScreen(initialPatientId: d.patientId),
            )
          else if (_historySubView == 2)
            SizedBox(
              height: 480,
              child: VitalsScreen(initialPatientId: d.patientId),
            )
          else ...[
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
        ],
      ),
    );
  }

  Widget _buildExamination(ConsultationDraft d, bool isFree) {
    final latest = widget.vitals.isNotEmpty ? widget.vitals.last : null;
    return VeayosSectionCard(
      title: 'Examination (Recorded vitals + Doctor reading)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latest != null) ...[
            VeayosVitalsRow(
              label: 'Latest Recorded BP',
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

  Widget _buildDiagnosisSection(ConsultationDraft d) {
    final icdMatches = widget.icd10Catalog.search(_icdQuery);

    return VeayosSectionCard(
      title: 'Assessment & ICD-10',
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
        ],
      ),
    );
  }

  Widget _buildFollowUpAndAdvice(ConsultationDraft d) {
    final c = context.veayosColors;
    return VeayosSectionCard(
      title: 'Follow-up, Advice, Templates & Private Note',
      trailing: FilterChip(
        label: const Text('No follow-up planned'),
        selected: d.noFollowUp,
        onSelected: (noFu) {
          setState(() => _followUpRev++);
          widget.onDraftChanged(
            d.copyWith(
              noFollowUp: noFu,
              followUpDate: noFu ? '' : d.followUpDate,
            ),
          );
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!d.noFollowUp) ...[
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 190,
                  child: VeayosField(
                    key: ValueKey('followup-${d.patientId}-$_followUpRev'),
                    label: 'Follow-up date',
                    value: d.followUpDate,
                    hint: 'YYYY-MM-DD',
                    isNumeric: true,
                    onChanged: (v) =>
                        widget.onDraftChanged(d.copyWith(followUpDate: v)),
                  ),
                ),
                for (final days in const [3, 7, 15, 30])
                  ActionChip(
                    label: Text('+$days days'),
                    onPressed: () {
                      final picked = _isoDaysFromNow(days);
                      setState(() => _followUpRev++);
                      widget.onDraftChanged(
                        d.copyWith(noFollowUp: false, followUpDate: picked),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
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
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Private note',
                style: VeayosTypography.label.copyWith(color: c.textSecondary),
              ),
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

  Widget _buildVisitSummaryCard(ConsultationDraft d) {
    final c = context.veayosColors;
    final isSigned = d.visitStatus == 'Signed';
    final complaint = d.noteMode == ConsultationNoteMode.freeText
        ? d.complaintsFreeText.trim()
        : d.chiefComplaint.trim();

    return VeayosSectionCard(
      title: 'Visit Summary & Finalise (v${d.visitVersion})',
      trailing: VeayosChip(
        label: isSigned ? 'Signed & Locked' : 'Draft',
        tone: isSigned ? VeayosChipTone.success : VeayosChipTone.warning,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s2,
            children: [
              VeayosChip(
                label: complaint.isEmpty
                    ? 'Complaint: Not entered'
                    : 'Complaint: $complaint',
                tone: VeayosChipTone.neutral,
              ),
              VeayosChip(
                label: d.diagnosisText.trim().isEmpty
                    ? 'Diagnosis: Pending'
                    : 'Dx: ${d.icd10Code.isNotEmpty ? '[${d.icd10Code}] ' : ''}${d.diagnosisText.trim()}',
                tone: VeayosChipTone.brand,
              ),
              VeayosChip(
                label: d.noMedicines
                    ? 'No medicines advised'
                    : '${d.rxLines.length} medicine line(s)',
                tone: d.noMedicines
                    ? VeayosChipTone.neutral
                    : VeayosChipTone.accent,
              ),
              VeayosChip(
                label: d.noFollowUp || d.followUpDate.trim().isEmpty
                    ? 'No follow-up planned'
                    : 'Follow-up: ${d.followUpDate.trim()}',
                tone: VeayosChipTone.neutral,
              ),
            ],
          ),
          if (!d.noMedicines && d.rxLines.isNotEmpty) ...[
            const SizedBox(height: VeayosSpace.s3),
            for (final line in d.rxLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• ${line.medicineName} ${line.strength} (${line.form}) · ${line.dose} · ${line.frequency} · ${line.mealTiming} · ${line.durationDays}d (Qty ${line.quantity})',
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
          ],
          if (d.advice.trim().isNotEmpty) ...[
            const SizedBox(height: VeayosSpace.s2),
            Text(
              'Advice: ${d.advice.trim()}',
              style: VeayosTypography.bodySmall.copyWith(
                color: c.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: VeayosSpace.s3),
          const VeayosAlertBanner(
            severity: VeayosAlertSeverity.info,
            title: 'Private clinical notes excluded',
            message:
                'Private notes remain strictly Doctor-only and never appear on printed PDFs or Print Rx.',
          ),
          const SizedBox(height: VeayosSpace.s3),
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s2,
            children: [
              if (!isSigned)
                VeayosButton(
                  label: 'Review and finalise',
                  variant: VeayosButtonVariant.accent,
                  onPressed: widget.onOpenReview,
                ),
              if (isSigned) ...[
                VeayosButton(
                  label: widget.quickPrinting
                      ? 'Generating PDF...'
                      : 'Print Rx',
                  icon: Icons.print_outlined,
                  variant: VeayosButtonVariant.accent,
                  onPressed: widget.quickPrinting
                      ? null
                      : widget.onQuickPrintRx,
                ),
                VeayosButton(
                  label: 'View & print PDF',
                  variant: VeayosButtonVariant.secondary,
                  onPressed: widget.onOpenReview,
                ),
                VeayosButton(
                  label: 'Create v${d.visitVersion + 1} amendment',
                  variant: VeayosButtonVariant.ghost,
                  onPressed: widget.onCreateAmendment,
                ),
              ],
            ],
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
        '$label-${widget.draft.patientId}-${widget.draft.visitVersion}-$_adviceRev',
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
