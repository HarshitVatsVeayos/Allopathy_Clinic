// File: lib/features/patients/presentation/patients_screen.dart
// Purpose: S2 Patient Registration, Search, and Nurse/Doctor-only Clinical History screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../data/patient_repository.dart';
import '../domain/patient_models.dart';

/// Patient registration, search, and clinical history screen (`S2`).
class PatientsScreen extends ConsumerStatefulWidget {
  /// Creates a [PatientsScreen].
  const PatientsScreen({super.key});

  @override
  ConsumerState<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends ConsumerState<PatientsScreen> {
  String _search = '';
  PatientModel? _selected;
  PatientClinicalHistory? _history;
  bool _historyLoading = false;
  String? _actionError;

  String _newUhid = '';
  String _newName = '';
  String _newAge = '';
  String _newPhone = '';
  String _newAllergen = '';
  String _newCondition = '';

  Future<void> _selectPatient(PatientModel p, ClinicRole role) async {
    setState(() {
      _selected = p;
      _history = null;
      _actionError = null;
    });
    if (role != ClinicRole.doctor && role != ClinicRole.nurse) return;
    setState(() => _historyLoading = true);
    try {
      final hist = await ref
          .read(patientRepositoryProvider)
          .getClinicalHistory(p.id);
      if (mounted) setState(() => _history = hist);
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  Future<void> _createPatient() async {
    final age = int.tryParse(_newAge.trim());
    // Why: Validate required patient demographics before sending to AppSync.
    if (_newUhid.trim().isEmpty ||
        _newName.trim().isEmpty ||
        age == null ||
        _newPhone.trim().isEmpty) {
      setState(() => _actionError = 'UHID, name, age, and phone are required.');
      return;
    }
    setState(() => _actionError = null);
    try {
      await ref
          .read(patientRepositoryProvider)
          .createPatient(
            uhid: _newUhid.trim(),
            name: _newName.trim(),
            ageYears: age,
            sex: 'Female',
            phone: _newPhone.trim(),
          );
      _newUhid = '';
      _newName = '';
      _newAge = '';
      _newPhone = '';
      ref.invalidate(patientListProvider);
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  Future<void> _addAllergy(ClinicRole role) async {
    if (_selected == null || _newAllergen.trim().isEmpty) return;
    try {
      await ref
          .read(patientRepositoryProvider)
          .addAllergy(
            patientId: _selected!.id,
            allergen: _newAllergen.trim(),
            type: 'Drug',
            severity: 'Severe',
          );
      _newAllergen = '';
      await _selectPatient(_selected!, role);
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  Future<void> _addCondition(ClinicRole role) async {
    if (_selected == null || _newCondition.trim().isEmpty) return;
    try {
      await ref
          .read(patientRepositoryProvider)
          .addChronicCondition(
            patientId: _selected!.id,
            conditionName: _newCondition.trim(),
            status: 'Active',
          );
      _newCondition = '';
      await _selectPatient(_selected!, role);
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final conn = ref.watch(connectivityProvider);
    final role =
        ref.watch(authControllerProvider).valueOrNull?.role ??
        ClinicRole.receptionist;
    final listAsync = ref.watch(patientListProvider);
    final isClinical = role == ClinicRole.doctor || role == ClinicRole.nurse;
    final isMasked = role == ClinicRole.nurse || role == ClinicRole.pharmacist;

    final filtered = (listAsync.valueOrNull ?? []).where((p) {
      final q = _search.trim().toLowerCase();
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.uhid.toLowerCase().contains(q) ||
          p.phone.contains(q);
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_actionError != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Patient action failed',
              message: _actionError!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (role == ClinicRole.receptionist ||
              role == ClinicRole.doctor ||
              role == ClinicRole.admin) ...[
            VeayosSectionCard(
              title: 'Register New Patient',
              child: Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 140,
                    child: VeayosField(
                      label: 'UHID',
                      hint: 'TEST-001',
                      isNumeric: true,
                      onChanged: (v) => _newUhid = v,
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: VeayosField(
                      label: 'Full Name',
                      hint: 'Patient name',
                      onChanged: (v) => _newName = v,
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: VeayosField(
                      label: 'Age',
                      hint: '34',
                      isNumeric: true,
                      onChanged: (v) => _newAge = v,
                    ),
                  ),
                  SizedBox(
                    width: 160,
                    child: VeayosField(
                      label: 'Phone',
                      hint: '9000000001',
                      isNumeric: true,
                      onChanged: (v) => _newPhone = v,
                    ),
                  ),
                  VeayosButton(
                    label: 'Save Patient',
                    onPressed: conn == VeayosConnectionState.offline
                        ? null
                        : _createPatient,
                  ),
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
          ],
          VeayosSectionCard(
            title: 'Patients',
            trailing: SizedBox(
              width: 260,
              child: VeayosField(
                label: 'Search',
                hint: 'Name, UHID, phone',
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            child: VeayosStateView(
              isLoading: listAsync.isLoading,
              isEmpty: filtered.isEmpty,
              connectionState: conn,
              errorMessage: listAsync.hasError
                  ? listAsync.error.toString()
                  : null,
              emptyTitle: 'No patients found',
              emptyMessage: 'Register a patient to begin.',
              onRetry: () => ref.invalidate(patientListProvider),
              child: Column(
                children: [
                  for (final p in filtered) ...[
                    ListTile(
                      title: Text(
                        p.name,
                        style: VeayosTypography.bodyDefaultStrong.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${p.uhid} · ${p.ageYears}y · ${p.sex} · ${p.phone}',
                        style: VeayosTypography.dataSmall.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                      trailing: VeayosButton(
                        label: 'Open',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.secondary,
                        onPressed: () => _selectPatient(p, role),
                      ),
                    ),
                    Divider(
                      height: VeayosStroke.hairline,
                      color: c.borderDefault,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_selected != null) ...[
            const SizedBox(height: VeayosSpace.s4),
            VeayosPatientHeader(
              initials: _selected!.name.isNotEmpty
                  ? _selected!.name.substring(0, 1).toUpperCase()
                  : 'P',
              name: _selected!.name,
              ageSex: '${_selected!.ageYears} · ${_selected!.sex}',
              uhid: _selected!.uhid,
              phone: _selected!.phone,
              abhaNumber: _selected!.abhaNumber,
              maskedByRole: isMasked ? role.label : null,
              allergies: (_history?.allergies ?? [])
                  .map((a) => a.allergen)
                  .toList(),
            ),
            if (isClinical) ...[
              const SizedBox(height: VeayosSpace.s4),
              VeayosSectionCard(
                title: 'Allergies & Chronic Conditions (Nurse / Doctor only)',
                child: _historyLoading
                    ? const CircularProgressIndicator()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: VeayosSpace.s3,
                            runSpacing: VeayosSpace.s3,
                            crossAxisAlignment: WrapCrossAlignment.end,
                            children: [
                              SizedBox(
                                width: 220,
                                child: VeayosField(
                                  label: 'Add Allergy',
                                  hint: 'Penicillin',
                                  onChanged: (v) => _newAllergen = v,
                                ),
                              ),
                              VeayosButton(
                                label: 'Add Allergy',
                                onPressed: () => _addAllergy(role),
                              ),
                              SizedBox(
                                width: 220,
                                child: VeayosField(
                                  label: 'Add Chronic Condition',
                                  hint: 'Diabetes',
                                  onChanged: (v) => _newCondition = v,
                                ),
                              ),
                              VeayosButton(
                                label: 'Add Condition',
                                variant: VeayosButtonVariant.secondary,
                                onPressed: () => _addCondition(role),
                              ),
                            ],
                          ),
                          const SizedBox(height: VeayosSpace.s3),
                          for (final cItem in _history?.chronicConditions ?? [])
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: VeayosSpace.s1,
                              ),
                              child: VeayosChip(
                                label:
                                    '${cItem.conditionName} (${cItem.status})',
                                tone: VeayosChipTone.brand,
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
