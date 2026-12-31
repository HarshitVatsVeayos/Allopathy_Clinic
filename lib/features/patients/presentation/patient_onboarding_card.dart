// File: lib/features/patients/presentation/patient_onboarding_card.dart
// Purpose: Patient onboarding form (with DPDP consent & emergency contact) and demographics edit dialog.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/patient_models.dart';

/// Registration payload emitted when creating a new patient.
class PatientOnboardingData {
  /// Creates a [PatientOnboardingData].
  const PatientOnboardingData({
    required this.uhid,
    required this.name,
    required this.ageYears,
    required this.sex,
    required this.phone,
    this.emergencyContact,
    this.address,
    this.abhaNumber,
    this.allergen,
    this.allergySeverity = 'Severe',
    required this.consentAccepted,
  });

  final String uhid;
  final String name;
  final int ageYears;
  final String sex;
  final String phone;
  final String? emergencyContact;
  final String? address;
  final String? abhaNumber;
  final String? allergen;
  final String allergySeverity;
  final bool consentAccepted;
}

/// Patient registration card enforcing DPDP consent and required demographic inputs.
class PatientOnboardingCard extends StatefulWidget {
  /// Creates a [PatientOnboardingCard].
  const PatientOnboardingCard({
    super.key,
    required this.canRecordAllergy,
    required this.isOffline,
    required this.onValidationError,
    required this.onSubmit,
    this.onSubmitAndQueue,
  });

  final bool canRecordAllergy;
  final bool isOffline;
  final ValueChanged<String> onValidationError;
  final Future<bool> Function(PatientOnboardingData data) onSubmit;
  final Future<bool> Function(PatientOnboardingData data)? onSubmitAndQueue;

  @override
  State<PatientOnboardingCard> createState() => _PatientOnboardingCardState();
}

class _PatientOnboardingCardState extends State<PatientOnboardingCard> {
  final _uhidCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emergencyCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _abhaCtrl = TextEditingController();
  final _allergyCtrl = TextEditingController();
  String _sex = 'Female';
  String _severity = 'Severe';
  bool _consentAccepted = false;

  @override
  void dispose() {
    for (final c in [
      _uhidCtrl,
      _nameCtrl,
      _ageCtrl,
      _phoneCtrl,
      _emergencyCtrl,
      _addressCtrl,
      _abhaCtrl,
      _allergyCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit({bool andAddToQueue = false}) async {
    final uhid = _uhidCtrl.text.trim();
    final name = _nameCtrl.text.trim();
    final age = int.tryParse(_ageCtrl.text.trim());
    final phone = _phoneCtrl.text.trim();
    if (uhid.isEmpty || name.isEmpty || age == null || phone.isEmpty) {
      widget.onValidationError('UHID, name, age, and phone are required.');
      return;
    }
    // Why: DPDP Act compliance requires explicit patient consent capture before storage.
    if (!_consentAccepted) {
      widget.onValidationError('Confirm DPDP patient consent before saving.');
      return;
    }
    final data = PatientOnboardingData(
      uhid: uhid,
      name: name,
      ageYears: age,
      sex: _sex,
      phone: phone,
      emergencyContact: _emergencyCtrl.text.trim(),
      address: _addressCtrl.text.trim(),
      abhaNumber: _abhaCtrl.text.trim(),
      allergen: widget.canRecordAllergy ? _allergyCtrl.text.trim() : null,
      allergySeverity: _severity,
      consentAccepted: _consentAccepted,
    );
    final fn = andAddToQueue && widget.onSubmitAndQueue != null
        ? widget.onSubmitAndQueue!
        : widget.onSubmit;
    final ok = await fn(data);
    if (ok && mounted) {
      for (final c in [
        _uhidCtrl,
        _nameCtrl,
        _ageCtrl,
        _phoneCtrl,
        _emergencyCtrl,
        _addressCtrl,
        _abhaCtrl,
        _allergyCtrl,
      ]) {
        c.clear();
      }
      setState(() => _consentAccepted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return VeayosSectionCard(
      title: 'Register New Patient',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s3,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: 130,
                child: VeayosField(
                  label: 'UHID',
                  hint: 'TEST-001',
                  isNumeric: true,
                  controller: _uhidCtrl,
                ),
              ),
              SizedBox(
                width: 210,
                child: VeayosField(
                  label: 'Full Name',
                  hint: 'Patient name',
                  controller: _nameCtrl,
                ),
              ),
              SizedBox(
                width: 90,
                child: VeayosField(
                  label: 'Age',
                  hint: '34',
                  isNumeric: true,
                  controller: _ageCtrl,
                ),
              ),
              SizedBox(
                width: 140,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _sex,
                  decoration: const InputDecoration(labelText: 'Sex'),
                  items: const ['Female', 'Male', 'Other']
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) => setState(() => _sex = v ?? 'Female'),
                ),
              ),
              SizedBox(
                width: 150,
                child: VeayosField(
                  label: 'Phone',
                  hint: '9000000001',
                  isNumeric: true,
                  controller: _phoneCtrl,
                ),
              ),
              SizedBox(
                width: 165,
                child: VeayosField(
                  label: 'Emergency Contact',
                  hint: 'Optional phone',
                  isNumeric: true,
                  controller: _emergencyCtrl,
                ),
              ),
              SizedBox(
                width: 220,
                child: VeayosField(
                  label: 'Address',
                  hint: 'City / Locality',
                  controller: _addressCtrl,
                ),
              ),
              SizedBox(
                width: 195,
                child: VeayosField(
                  label: 'ABHA ID (Local text only)',
                  hint: 'Not verified with ABDM',
                  isNumeric: true,
                  controller: _abhaCtrl,
                ),
              ),
              if (widget.canRecordAllergy) ...[
                SizedBox(
                  width: 200,
                  child: VeayosField(
                    label: 'Known Allergy',
                    hint: 'e.g. Penicillin',
                    controller: _allergyCtrl,
                  ),
                ),
                SizedBox(
                  width: 145,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: _severity,
                    decoration: const InputDecoration(labelText: 'Severity'),
                    items: const ['Mild', 'Moderate', 'Severe']
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) => setState(() => _severity = v ?? 'Severe'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: VeayosSpace.s2),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _consentAccepted,
            onChanged: (v) => setState(() => _consentAccepted = v ?? false),
            title: Text(
              'DPDP Consent: Patient has read notice & consented to digital clinical record processing.',
              style: VeayosTypography.bodySmall.copyWith(color: c.textPrimary),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              children: [
                VeayosButton(
                  label: 'Save Patient',
                  variant: widget.onSubmitAndQueue != null
                      ? VeayosButtonVariant.secondary
                      : VeayosButtonVariant.primary,
                  onPressed: widget.isOffline ? null : () => _submit(),
                ),
                if (widget.onSubmitAndQueue != null)
                  VeayosButton(
                    label: 'Save & Add to Queue',
                    icon: Icons.playlist_add_outlined,
                    onPressed: widget.isOffline
                        ? null
                        : () => _submit(andAddToQueue: true),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dialog for editing demographics & emergency contact of an existing patient.
Future<void> showEditPatientDialog(
  BuildContext context, {
  required PatientModel patient,
  required Future<void> Function({
    required String name,
    required int ageYears,
    required String sex,
    required String phone,
    required String emergencyContact,
    required String address,
    required String abhaNumber,
  })
  onSave,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _EditPatientDialog(patient: patient, onSave: onSave),
  );
}

class _EditPatientDialog extends StatefulWidget {
  const _EditPatientDialog({required this.patient, required this.onSave});

  final PatientModel patient;
  final Future<void> Function({
    required String name,
    required int ageYears,
    required String sex,
    required String phone,
    required String emergencyContact,
    required String address,
    required String abhaNumber,
  })
  onSave;

  @override
  State<_EditPatientDialog> createState() => _EditPatientDialogState();
}

class _EditPatientDialogState extends State<_EditPatientDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _ageCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _emergencyCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _abhaCtrl;
  late String _sex;

  @override
  void initState() {
    super.initState();
    final p = widget.patient;
    _nameCtrl = TextEditingController(text: p.name);
    _ageCtrl = TextEditingController(text: '${p.ageYears}');
    _phoneCtrl = TextEditingController(text: p.phone);
    _emergencyCtrl = TextEditingController(text: p.emergencyContact ?? '');
    _addressCtrl = TextEditingController(text: p.address ?? '');
    _abhaCtrl = TextEditingController(text: p.abhaNumber ?? '');
    _sex = p.sex;
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _ageCtrl,
      _phoneCtrl,
      _emergencyCtrl,
      _addressCtrl,
      _abhaCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit Patient · ${widget.patient.uhid}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              VeayosField(label: 'Full Name', controller: _nameCtrl),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(label: 'Age', isNumeric: true, controller: _ageCtrl),
              const SizedBox(height: VeayosSpace.s2),
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: _sex,
                decoration: const InputDecoration(labelText: 'Sex'),
                items: const ['Female', 'Male', 'Other']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) => setState(() => _sex = v ?? _sex),
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Phone',
                isNumeric: true,
                controller: _phoneCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'Emergency Contact',
                isNumeric: true,
                controller: _emergencyCtrl,
              ),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(label: 'Address', controller: _addressCtrl),
              const SizedBox(height: VeayosSpace.s2),
              VeayosField(
                label: 'ABHA ID (Local text, unverified)',
                hint: 'Not verified with ABDM',
                isNumeric: true,
                controller: _abhaCtrl,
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
        VeayosButton(
          label: 'Save Changes',
          onPressed: () async {
            Navigator.of(context).pop();
            await widget.onSave(
              name: _nameCtrl.text.trim(),
              ageYears:
                  int.tryParse(_ageCtrl.text.trim()) ?? widget.patient.ageYears,
              sex: _sex,
              phone: _phoneCtrl.text.trim(),
              emergencyContact: _emergencyCtrl.text.trim(),
              address: _addressCtrl.text.trim(),
              abhaNumber: _abhaCtrl.text.trim(),
            );
          },
        ),
      ],
    );
  }
}
