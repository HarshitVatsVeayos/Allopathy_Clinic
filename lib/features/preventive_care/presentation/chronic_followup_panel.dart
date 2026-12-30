// File: lib/features/preventive_care/presentation/chronic_followup_panel.dart
// Purpose: Patient Diabetes and BP follow-up panel with longitudinal readings, trend charts, and next review date.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_trend_chart.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/preventive_models.dart';

/// Displays patient Diabetes/BP follow-up plans, trend charts, and review date editor.
class ChronicFollowUpPanel extends StatefulWidget {
  /// Creates a [ChronicFollowUpPanel].
  const ChronicFollowUpPanel({
    super.key,
    required this.summary,
    required this.isDoctor,
    required this.isOffline,
    required this.isSubmitting,
    required this.onSavePlan,
  });

  final ChronicCarePatientSummaryModel? summary;
  final bool isDoctor;
  final bool isOffline;
  final bool isSubmitting;
  final Future<void> Function({
    String? planId,
    required String patientId,
    required String program,
    required String nextReviewDate,
    required String status,
    String? targetNote,
    String? notes,
  })
  onSavePlan;

  @override
  State<ChronicFollowUpPanel> createState() => _ChronicFollowUpPanelState();
}

class _ChronicFollowUpPanelState extends State<ChronicFollowUpPanel> {
  String _loadedPlanKey = '';
  String _program = 'Both';
  String _status = 'Active';
  String? _editingPlanId;
  final _nextDateCtrl = TextEditingController();
  final _targetCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String? _localErr;

  @override
  void didUpdateWidget(covariant ChronicFollowUpPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPlanForm();
  }

  @override
  void initState() {
    super.initState();
    _syncPlanForm();
  }

  void _syncPlanForm() {
    final s = widget.summary;
    if (s == null) return;
    final matching = s.plans.where((p) => p.program == _program).toList();
    final active = matching.isNotEmpty
        ? matching.first
        : (s.plans.isNotEmpty ? s.plans.first : null);
    final key =
        '${s.patient.id}|${active?.id ?? 'none'}|${active?.nextReviewDate ?? ''}|${active?.targetNote ?? ''}';
    if (key == _loadedPlanKey) return;
    _loadedPlanKey = key;
    if (active != null) {
      _editingPlanId = active.id;
      _program = active.program;
      _status = active.status;
      _nextDateCtrl.text = active.nextReviewDate;
      _targetCtrl.text = active.targetNote ?? '';
      _notesCtrl.text = active.notes ?? '';
    } else {
      _editingPlanId = null;
      _status = 'Active';
      _nextDateCtrl.text = '';
      _targetCtrl.text = '';
      _notesCtrl.text = '';
    }
  }

  @override
  void dispose() {
    _nextDateCtrl.dispose();
    _targetCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = widget.summary;
    if (s == null) return;
    final dt = _nextDateCtrl.text.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dt)) {
      setState(() => _localErr = 'Enter next review date as YYYY-MM-DD.');
      return;
    }
    setState(() => _localErr = null);
    await widget.onSavePlan(
      planId: _editingPlanId,
      patientId: s.patient.id,
      program: _program,
      nextReviewDate: dt,
      status: _status,
      // Why: Only Doctor passes targetNote; Nurse updates review dates without overwriting Doctor notes.
      targetNote: widget.isDoctor ? _targetCtrl.text : null,
      notes: _notesCtrl.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    if (s == null) {
      return const VeayosSectionCard(
        title: 'Diabetes & BP Follow-Up',
        state: VeayosSectionState.empty,
        emptyMessage:
            'Select a patient above to review Diabetes/BP readings over time and set a next review date.',
        child: SizedBox.shrink(),
      );
    }

    final c = context.veayosColors;
    final disabled = widget.isOffline || widget.isSubmitting;
    final sysVals = s.vitals
        .where((v) => v.bpSystolic != null)
        .map((v) => v.bpSystolic!.toDouble())
        .toList();
    final diaVals = s.vitals
        .where((v) => v.bpDiastolic != null)
        .map((v) => v.bpDiastolic!.toDouble())
        .toList();
    final sugarVals = s.vitals
        .where((v) => v.bloodSugarMgDl != null)
        .map((v) => v.bloodSugarMgDl!)
        .toList();

    final labSeries =
        <String, ({String title, String unit, List<double> values})>{};
    for (final l in s.labResults) {
      if (l.valueNumeric == null) continue;
      final unit = (l.unit ?? '').trim();
      final k = '${l.testName.trim().toLowerCase()}|${unit.toLowerCase()}';
      labSeries
          .putIfAbsent(
            k,
            () => (
              title: l.testName,
              unit: unit.isEmpty ? 'value' : unit,
              values: [],
            ),
          )
          .values
          .add(l.valueNumeric!);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VeayosSectionCard(
          title: 'Follow-Up Plan & Next Review Date',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_localErr != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Check date',
                  message: _localErr!,
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
              if (s.plans.isNotEmpty) ...[
                Wrap(
                  spacing: VeayosSpace.s2,
                  runSpacing: VeayosSpace.s2,
                  children: [
                    for (final p in s.plans)
                      ActionChip(
                        label: Text(
                          '${p.program} · Next: ${p.nextReviewDate} (${p.isOverdue ? '${p.daysOverdue}d overdue' : p.dueBucket})',
                        ),
                        onPressed: () => setState(() {
                          _editingPlanId = p.id;
                          _program = p.program;
                          _status = p.status;
                          _nextDateCtrl.text = p.nextReviewDate;
                          _targetCtrl.text = p.targetNote ?? '';
                          _notesCtrl.text = p.notes ?? '';
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: VeayosSpace.s3),
              ],
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 150,
                    child: DropdownButtonFormField<String>(
                      value: _program,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Program'),
                      items: const [
                        DropdownMenuItem(
                          value: 'Diabetes',
                          child: Text('Diabetes'),
                        ),
                        DropdownMenuItem(value: 'BP', child: Text('BP')),
                        DropdownMenuItem(
                          value: 'Both',
                          child: Text('Diabetes + BP'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _program = v ?? 'Both'),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: DropdownButtonFormField<String>(
                      value: _status,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(
                          value: 'Active',
                          child: Text('Active'),
                        ),
                        DropdownMenuItem(
                          value: 'Paused',
                          child: Text('Paused'),
                        ),
                        DropdownMenuItem(
                          value: 'Completed',
                          child: Text('Completed'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _status = v ?? 'Active'),
                    ),
                  ),
                  SizedBox(
                    width: 155,
                    child: VeayosField(
                      label: 'Next Review Date',
                      hint: 'YYYY-MM-DD',
                      isNumeric: true,
                      controller: _nextDateCtrl,
                    ),
                  ),
                  if (widget.isDoctor)
                    SizedBox(
                      width: 240,
                      child: VeayosField(
                        label: 'Doctor Note / Target (Optional)',
                        hint: 'Doctor-entered only',
                        controller: _targetCtrl,
                      ),
                    )
                  else if (_targetCtrl.text.trim().isNotEmpty)
                    VeayosChip(
                      label: 'Doctor note: ${_targetCtrl.text.trim()}',
                      tone: VeayosChipTone.brand,
                    ),
                  SizedBox(
                    width: 210,
                    child: VeayosField(
                      label: 'Follow-up Notes',
                      controller: _notesCtrl,
                    ),
                  ),
                  VeayosButton(
                    label: 'Save Follow-Up Plan',
                    onPressed: disabled ? null : _submit,
                  ),
                ],
              ),
              if (!widget.isDoctor)
                Padding(
                  padding: const EdgeInsets.only(top: VeayosSpace.s2),
                  child: Text(
                    'Doctor approval required to set clinical targets; Nurses can update next review dates.',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title:
              'Readings Over Time (${s.vitals.length} Vitals · ${s.labResults.length} Labs)',
          state: s.vitals.isEmpty && s.labResults.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage:
              'No BP, blood sugar, or lab readings recorded for this patient yet.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                children: [
                  SizedBox(
                    width: 320,
                    child: VeayosTrendChart(
                      title: 'Systolic BP',
                      unit: 'mmHg',
                      values: sysVals,
                    ),
                  ),
                  SizedBox(
                    width: 320,
                    child: VeayosTrendChart(
                      title: 'Diastolic BP',
                      unit: 'mmHg',
                      values: diaVals,
                    ),
                  ),
                  SizedBox(
                    width: 320,
                    child: VeayosTrendChart(
                      title: 'Blood Sugar',
                      unit: 'mg/dL',
                      values: sugarVals,
                    ),
                  ),
                  for (final ls in labSeries.values)
                    SizedBox(
                      width: 320,
                      child: VeayosTrendChart(
                        title: ls.title,
                        unit: ls.unit,
                        values: ls.values,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              for (final v in s.vitals.reversed.take(15))
                Padding(
                  padding: const EdgeInsets.only(bottom: VeayosSpace.s1),
                  child: Text(
                    '• ${v.dateShort} · BP: ${v.bpSystolic ?? '-'}/${v.bpDiastolic ?? '-'} mmHg · Sugar: ${v.bloodSugarMgDl ?? '-'} mg/dL (${v.sugarType ?? 'Random'})',
                    style: VeayosTypography.dataSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ),
              for (final l in s.labResults.reversed.take(10))
                Padding(
                  padding: const EdgeInsets.only(top: VeayosSpace.s1),
                  child: Text(
                    '• Lab ${l.resultDate.length >= 10 ? l.resultDate.substring(0, 10) : l.resultDate} · ${l.testName}: ${l.valueText} ${l.unit ?? ''} [${l.abnormalFlag}]',
                    style: VeayosTypography.dataSmall.copyWith(
                      color: c.textSecondary,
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
