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

  final _uhidCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _abhaCtrl = TextEditingController();
  final _allergyCtrl = TextEditingController();
  String _newSex = 'Female';
  String _allergySeverity = 'Severe';

  @override
  void dispose() {
    for (final ctrl in [
      _uhidCtrl,
      _nameCtrl,
      _ageCtrl,
      _phoneCtrl,
      _addressCtrl,
      _abhaCtrl,
      _allergyCtrl,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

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

  Future<void> _createPatient(bool canRecordAllergy) async {
    final uhid = _uhidCtrl.text.trim();
    final name = _nameCtrl.text.trim();
    final age = int.tryParse(_ageCtrl.text.trim());
    final phone = _phoneCtrl.text.trim();
    final address = _addressCtrl.text.trim();
    final abha = _abhaCtrl.text.trim();
    final allergen = _allergyCtrl.text.trim();

    // Why: Validate required demographics before sending to AppSync.
    if (uhid.isEmpty || name.isEmpty || age == null || phone.isEmpty) {
      setState(() => _actionError = 'UHID, name, age, and phone are required.');
      return;
    }
    setState(() => _actionError = null);
    try {
      final repo = ref.read(patientRepositoryProvider);
      final created = await repo.createPatient(
        uhid: uhid,
        name: name,
        ageYears: age,
        sex: _newSex,
        phone: phone,
        address: address,
        abhaNumber: abha,
      );
      if (canRecordAllergy && allergen.isNotEmpty) {
        await repo.addAllergy(
          patientId: created.id,
          allergen: allergen,
          type: 'Drug',
          severity: _allergySeverity,
        );
      }
      _uhidCtrl.clear();
      _nameCtrl.clear();
      _ageCtrl.clear();
      _phoneCtrl.clear();
      _addressCtrl.clear();
      _abhaCtrl.clear();
      _allergyCtrl.clear();
      ref.invalidate(patientListProvider);
      if (mounted) {
        await _selectPatient(
          created,
          ref.read(authControllerProvider).valueOrNull?.role ??
              ClinicRole.receptionist,
        );
      }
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 680;
                  Widget rowOrWrap(List<(int flex, Widget child)> cells) {
                    if (!wide) {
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
                          if (i < cells.length - 1)
                            const SizedBox(width: VeayosSpace.s3),
                        ],
                      ],
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      rowOrWrap([
                        (
                          2,
                          VeayosField(
                            label: 'UHID',
                            hint: 'TEST-001',
                            isNumeric: true,
                            controller: _uhidCtrl,
                          ),
                        ),
                        (
                          3,
                          VeayosField(
                            label: 'Full Name',
                            hint: 'Patient name',
                            controller: _nameCtrl,
                          ),
                        ),
                        (
                          1,
                          VeayosField(
                            label: 'Age',
                            hint: '34',
                            isNumeric: true,
                            controller: _ageCtrl,
                          ),
                        ),
                        (
                          2,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Sex',
                                style: VeayosTypography.label.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: VeayosSpace.s1),
                              SizedBox(
                                height: VeayosSize.controlMd,
                                child: DropdownButtonFormField<String>(
                                  value: _newSex,
                                  isDense: true,
                                  decoration: InputDecoration(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: VeayosSpace.s3,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(
                                        VeayosRadius.md,
                                      ),
                                    ),
                                  ),
                                  items: const ['Female', 'Male', 'Other']
                                      .map(
                                        (s) => DropdownMenuItem(
                                          value: s,
                                          child: Text(s),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => _newSex = v);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        (
                          2,
                          VeayosField(
                            label: 'Phone',
                            hint: '9000000001',
                            isNumeric: true,
                            controller: _phoneCtrl,
                          ),
                        ),
                      ]),
                      const SizedBox(height: VeayosSpace.s3),
                      rowOrWrap([
                        (
                          3,
                          VeayosField(
                            label: 'Address',
                            hint: 'City / Locality',
                            controller: _addressCtrl,
                          ),
                        ),
                        (
                          2,
                          VeayosField(
                            label: 'ABHA (Optional)',
                            hint: '99-0000-0000-0001',
                            isNumeric: true,
                            controller: _abhaCtrl,
                          ),
                        ),
                      ]),
                      const SizedBox(height: VeayosSpace.s3),
                      if (isClinical)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              flex: 3,
                              child: VeayosField(
                                label: 'Known Allergy (Leave blank if none)',
                                hint: 'e.g. Penicillin, Sulfa',
                                controller: _allergyCtrl,
                              ),
                            ),
                            const SizedBox(width: VeayosSpace.s3),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Severity',
                                    style: VeayosTypography.label.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: VeayosSpace.s1),
                                  SizedBox(
                                    height: VeayosSize.controlMd,
                                    child: DropdownButtonFormField<String>(
                                      value: _allergySeverity,
                                      isDense: true,
                                      decoration: InputDecoration(
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: VeayosSpace.s3,
                                            ),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            VeayosRadius.md,
                                          ),
                                        ),
                                      ),
                                      items:
                                          const ['Mild', 'Moderate', 'Severe']
                                              .map(
                                                (s) => DropdownMenuItem(
                                                  value: s,
                                                  child: Text(s),
                                                ),
                                              )
                                              .toList(),
                                      onChanged: (v) {
                                        if (v != null) {
                                          setState(() => _allergySeverity = v);
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: VeayosSpace.s3),
                            VeayosButton(
                              label: 'Save Patient',
                              onPressed: conn == VeayosConnectionState.offline
                                  ? null
                                  : () => _createPatient(isClinical),
                            ),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Allergies & clinical conditions are recorded by Nurse or Doctor on the patient chart.',
                                style: VeayosTypography.caption.copyWith(
                                  color: c.textTertiary,
                                ),
                              ),
                            ),
                            const SizedBox(width: VeayosSpace.s3),
                            VeayosButton(
                              label: 'Save Patient',
                              onPressed: conn == VeayosConnectionState.offline
                                  ? null
                                  : () => _createPatient(false),
                            ),
                          ],
                        ),
                    ],
                  );
                },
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
