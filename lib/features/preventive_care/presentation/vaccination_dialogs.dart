// File: lib/features/preventive_care/presentation/vaccination_dialogs.dart
// Purpose: Modal dialogs for editing clinic vaccine schedule rows and recording patient due/given dates.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/vaccine_models.dart';

/// Opens the clinic vaccination schedule editor (saves as Draft requiring Doctor approval).
Future<void> showVaccineScheduleItemDialog(
  BuildContext context, {
  ClinicVaccineScheduleItemModel? existing,
  required Future<void> Function({
    String? scheduleId,
    required String vaccineName,
    required String doseLabel,
    String? scheduleNote,
    required int sortOrder,
  })
  onSave,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ScheduleDialog(existing: existing, onSave: onSave),
  );
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({this.existing, required this.onSave});

  final ClinicVaccineScheduleItemModel? existing;
  final Future<void> Function({
    String? scheduleId,
    required String vaccineName,
    required String doseLabel,
    String? scheduleNote,
    required int sortOrder,
  })
  onSave;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _doseCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _orderCtrl;
  String? _err;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.vaccineName ?? '');
    _doseCtrl = TextEditingController(text: e?.doseLabel ?? '');
    _noteCtrl = TextEditingController(text: e?.scheduleNote ?? '');
    _orderCtrl = TextEditingController(text: '${e?.sortOrder ?? 10}');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _doseCtrl.dispose();
    _noteCtrl.dispose();
    _orderCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final dose = _doseCtrl.text.trim();
    final order = int.tryParse(_orderCtrl.text.trim()) ?? 10;
    if (name.length < 2 || dose.isEmpty) {
      setState(() => _err = 'Enter vaccine name (min 2 chars) and dose label.');
      return;
    }
    Navigator.of(context).pop();
    await widget.onSave(
      scheduleId: widget.existing?.id,
      vaccineName: name,
      doseLabel: dose,
      scheduleNote: _noteCtrl.text.trim(),
      sortOrder: order,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? 'Add Clinic Vaccine Row'
            : 'Edit Clinic Vaccine Row',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const VeayosAlertBanner(
                severity: VeayosAlertSeverity.info,
                title: 'Doctor Approval Required',
                message:
                    'New or edited schedule rows save as Draft until approved by a Doctor.',
              ),
              const SizedBox(height: VeayosSpace.s2),
              if (_err != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Validation',
                  message: _err!,
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
              VeayosField(label: 'Vaccine Name', controller: _nameCtrl),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(label: 'Dose Label', controller: _doseCtrl),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Clinic Note (Optional)',
                controller: _noteCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Sort Order',
                isNumeric: true,
                controller: _orderCtrl,
              ),
            ],
          ),
        ),
      ),
      actions: [
        VeayosButton(
          label: 'Cancel',
          variant: VeayosButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        VeayosButton(label: 'Save as Draft', onPressed: _submit),
      ],
    );
  }
}

/// Opens dialog to schedule a Doctor-approved vaccine dose or record given date.
Future<void> showPatientVaccinationDialog(
  BuildContext context, {
  PatientVaccinationModel? existing,
  required List<ClinicVaccineScheduleItemModel> approvedSchedule,
  required String patientId,
  required Future<void> Function({
    String? vaccinationId,
    required String patientId,
    String? scheduleItemId,
    required String dueDate,
    String? givenDate,
    String? lotOrBatch,
    String? notes,
  })
  onSave,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PatientVaxDialog(
      existing: existing,
      approvedSchedule: approvedSchedule,
      patientId: patientId,
      onSave: onSave,
    ),
  );
}

class _PatientVaxDialog extends StatefulWidget {
  const _PatientVaxDialog({
    this.existing,
    required this.approvedSchedule,
    required this.patientId,
    required this.onSave,
  });

  final PatientVaccinationModel? existing;
  final List<ClinicVaccineScheduleItemModel> approvedSchedule;
  final String patientId;
  final Future<void> Function({
    String? vaccinationId,
    required String patientId,
    String? scheduleItemId,
    required String dueDate,
    String? givenDate,
    String? lotOrBatch,
    String? notes,
  })
  onSave;

  @override
  State<_PatientVaxDialog> createState() => _PatientVaxDialogState();
}

class _PatientVaxDialogState extends State<_PatientVaxDialog> {
  late String _scheduleId;
  late final TextEditingController _dueCtrl;
  late final TextEditingController _givenCtrl;
  late final TextEditingController _lotCtrl;
  late final TextEditingController _notesCtrl;
  String? _err;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _scheduleId =
        e?.scheduleItemId ??
        (widget.approvedSchedule.isNotEmpty
            ? widget.approvedSchedule.first.id
            : '');
    final today = DateTime.now().toIso8601String().substring(0, 10);
    _dueCtrl = TextEditingController(text: e?.dueDate ?? today);
    _givenCtrl = TextEditingController(
      text: e?.givenDate ?? (e != null ? today : ''),
    );
    _lotCtrl = TextEditingController(text: e?.lotOrBatch ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
  }

  @override
  void dispose() {
    _dueCtrl.dispose();
    _givenCtrl.dispose();
    _lotCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final due = _dueCtrl.text.trim();
    final given = _givenCtrl.text.trim();
    final dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
    if ((widget.existing == null && _scheduleId.isEmpty) ||
        !dateRe.hasMatch(due) ||
        (given.isNotEmpty && !dateRe.hasMatch(given))) {
      setState(
        () => _err =
            'Select approved vaccine and valid YYYY-MM-DD due/given dates.',
      );
      return;
    }
    Navigator.of(context).pop();
    await widget.onSave(
      vaccinationId: widget.existing?.id,
      patientId: widget.patientId,
      scheduleItemId: widget.existing == null ? _scheduleId : null,
      dueDate: due,
      givenDate: given,
      lotOrBatch: _lotCtrl.text.trim(),
      notes: _notesCtrl.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? 'Schedule / Record Vaccination'
            : 'Update Vaccination (${widget.existing!.vaccineName})',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_err != null) ...[
                VeayosAlertBanner(
                  severity: VeayosAlertSeverity.critical,
                  title: 'Check dates',
                  message: _err!,
                ),
                const SizedBox(height: VeayosSpace.s2),
              ],
              if (widget.existing == null)
                DropdownButtonFormField<String>(
                  value: _scheduleId.isEmpty ? null : _scheduleId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Approved Clinic Vaccine',
                  ),
                  items: widget.approvedSchedule
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.id,
                          child: Text('${s.vaccineName} · ${s.doseLabel}'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _scheduleId = v ?? ''),
                ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Due Date (YYYY-MM-DD)',
                isNumeric: true,
                controller: _dueCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Given Date (Optional YYYY-MM-DD)',
                isNumeric: true,
                controller: _givenCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Lot / Batch (Optional)',
                controller: _lotCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(label: 'Notes', controller: _notesCtrl),
            ],
          ),
        ),
      ),
      actions: [
        VeayosButton(
          label: 'Cancel',
          variant: VeayosButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        VeayosButton(label: 'Save Vaccination', onPressed: _submit),
      ],
    );
  }
}
