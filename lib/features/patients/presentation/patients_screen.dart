// File: lib/features/patients/presentation/patients_screen.dart
// Purpose: S2 Patient Registration, Search, and Nurse/Doctor-only Clinical History & Timeline screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
import 'patient_history_panel.dart';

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
  String _newAddress = '';
  String _newAbha = '';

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
    // Why: Validate required demographics before sending to AppSync.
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
            address: _newAddress.trim(),
            abhaNumber: _newAbha.trim(),
          );
      _newUhid = '';
      _newName = '';
      _newAge = '';
      _newPhone = '';
      _newAddress = '';
      _newAbha = '';
      ref.invalidate(patientListProvider);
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
          if (role == ClinicRole.receptionist || role == ClinicRole.doctor) ...[
            VeayosSectionCard(
              title: 'Register New Patient',
              child: Wrap(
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
                      onChanged: (v) => _newUhid = v,
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: VeayosField(
                      label: 'Full Name',
                      hint: 'Patient name',
                      onChanged: (v) => _newName = v,
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: VeayosField(
                      label: 'Age',
                      hint: '34',
                      isNumeric: true,
                      onChanged: (v) => _newAge = v,
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: VeayosField(
                      label: 'Phone',
                      hint: '9000000001',
                      isNumeric: true,
                      onChanged: (v) => _newPhone = v,
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: VeayosField(
                      label: 'Address',
                      hint: 'City / Locality',
                      onChanged: (v) => _newAddress = v,
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: VeayosField(
                      label: 'ABHA (Optional)',
                      hint: '99-0000-0000-0001',
                      isNumeric: true,
                      onChanged: (v) => _newAbha = v,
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
              width: 240,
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
                      trailing: Wrap(
                        spacing: VeayosSpace.s2,
                        children: [
                          if (isClinical)
                            VeayosButton(
                              label: 'Consult',
                              size: VeayosButtonSize.sm,
                              onPressed: () => context.go('/consult/${p.id}'),
                            ),
                          VeayosButton(
                            label: 'Open',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.secondary,
                            onPressed: () => _selectPatient(p, role),
                          ),
                        ],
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
              PatientHistoryPanel(
                history: _history,
                isLoading: _historyLoading,
                onAddAllergy: (allergen) async {
                  await ref
                      .read(patientRepositoryProvider)
                      .addAllergy(
                        patientId: _selected!.id,
                        allergen: allergen,
                        type: 'Drug',
                        severity: 'Severe',
                      );
                  await _selectPatient(_selected!, role);
                },
                onAddCondition: (cond) async {
                  await ref
                      .read(patientRepositoryProvider)
                      .addChronicCondition(
                        patientId: _selected!.id,
                        conditionName: cond,
                        status: 'Active',
                      );
                  await _selectPatient(_selected!, role);
                },
                onAddFamilyHistory: (rel, cond) async {
                  await ref
                      .read(patientRepositoryProvider)
                      .addFamilyHistory(
                        patientId: _selected!.id,
                        relation: rel,
                        condition: cond,
                      );
                  await _selectPatient(_selected!, role);
                },
                onAddCurrentMedicine: (med, dose) async {
                  await ref
                      .read(patientRepositoryProvider)
                      .addCurrentMedicine(
                        patientId: _selected!.id,
                        medicineName: med,
                        dose: dose,
                        frequency: '1-0-1',
                      );
                  await _selectPatient(_selected!, role);
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}
