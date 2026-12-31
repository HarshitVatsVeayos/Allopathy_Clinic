// File: lib/features/patients/presentation/patients_screen.dart
// Purpose: S2 Patient Registration, Search, Edit Demographics, and Clinical History screen.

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
import '../../preventive_care/presentation/preventive_screen.dart';
import '../../queue/data/queue_repository.dart';
import '../../vitals/presentation/vitals_screen.dart';
import '../data/patient_repository.dart';
import '../domain/patient_models.dart';
import 'patient_history_panel.dart';
import 'patient_onboarding_card.dart';
import 'patient_visit_detail_dialog.dart';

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
  int _detailTab = 0; // 0: History & Allergies, 1: Vitals, 2: Care & Vaccines
  String? _statusNotice;
  String? _actionError;

  Future<void> _selectPatient(PatientModel p, ClinicRole role) async {
    setState(() {
      _selected = p;
      _history = null;
      _actionError = null;
    });
    if (role != ClinicRole.doctor) return;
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

  Future<bool> _createPatient(
    PatientOnboardingData data,
    bool canRecordAllergy, {
    bool addToQueue = false,
  }) async {
    setState(() {
      _actionError = null;
      _statusNotice = null;
    });
    try {
      final repo = ref.read(patientRepositoryProvider);
      final created = await repo.createPatient(
        uhid: data.uhid,
        name: data.name,
        ageYears: data.ageYears,
        sex: data.sex,
        phone: data.phone,
        emergencyContact: data.emergencyContact,
        address: data.address,
        abhaNumber: data.abhaNumber,
        consentAccepted: data.consentAccepted,
      );
      if (canRecordAllergy && (data.allergen ?? '').isNotEmpty) {
        await repo.addAllergy(
          patientId: created.id,
          allergen: data.allergen!,
          type: 'Drug',
          severity: data.allergySeverity,
        );
      }
      String notice = 'Saved patient ${created.name} (${created.uhid}).';
      if (addToQueue) {
        final token = await ref
            .read(queueRepositoryProvider)
            .createToken(patientId: created.id, doctorId: 'clinic-doctor');
        ref.invalidate(queueListProvider);
        notice =
            'Saved patient ${created.name} & added Token ${token.tokenNumber} to queue.';
      }
      ref.invalidate(patientListProvider);
      if (mounted) {
        setState(() => _statusNotice = notice);
        await _selectPatient(
          created,
          ref.read(authControllerProvider).valueOrNull?.role ??
              ClinicRole.receptionist,
        );
      }
      return true;
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
      return false;
    }
  }

  Future<void> _addPatientToQueue(PatientModel p) async {
    setState(() {
      _actionError = null;
      _statusNotice = null;
    });
    try {
      final token = await ref
          .read(queueRepositoryProvider)
          .createToken(patientId: p.id, doctorId: 'clinic-doctor');
      ref.invalidate(queueListProvider);
      if (mounted) {
        setState(
          () => _statusNotice =
              'Added ${p.name} to queue as Token ${token.tokenNumber}.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  Future<void> _editSelected(ClinicRole role) async {
    final pat = _selected;
    if (pat == null) return;
    await showEditPatientDialog(
      context,
      patient: pat,
      onSave:
          ({
            required name,
            required ageYears,
            required sex,
            required phone,
            required emergencyContact,
            required address,
            required abhaNumber,
          }) async {
            setState(() => _actionError = null);
            try {
              final updated = await ref
                  .read(patientRepositoryProvider)
                  .updatePatient(
                    patientId: pat.id,
                    name: name,
                    ageYears: ageYears,
                    sex: sex,
                    phone: phone,
                    emergencyContact: emergencyContact,
                    address: address,
                    abhaNumber: abhaNumber,
                  );
              ref.invalidate(patientListProvider);
              if (mounted) await _selectPatient(updated, role);
            } catch (e) {
              if (mounted) setState(() => _actionError = e.toString());
            }
          },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final conn = ref.watch(connectivityProvider);
    final role =
        ref.watch(authControllerProvider).valueOrNull?.role ??
        ClinicRole.receptionist;
    final listAsync = ref.watch(patientListProvider);
    final isClinical = role == ClinicRole.doctor;
    final canRegister =
        role == ClinicRole.receptionist || role == ClinicRole.doctor;
    final isMasked = role == ClinicRole.pharmacist;
    final queueList = canRegister
        ? (ref.watch(queueListProvider).valueOrNull ?? const [])
        : const [];
    final queuedByPatientId = {
      for (final q in queueList)
        if (q.status == 'Waiting' || q.status == 'InConsult') q.patientId: q,
    };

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
          if (_statusNotice != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.success,
              title: 'Patient updated',
              message: _statusNotice!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (_actionError != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Patient action failed',
              message: _actionError!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (canRegister) ...[
            PatientOnboardingCard(
              canRecordAllergy: isClinical,
              isOffline: conn == VeayosConnectionState.offline,
              onValidationError: (msg) => setState(() => _actionError = msg),
              onSubmit: (data) => _createPatient(data, isClinical),
              onSubmitAndQueue: (data) =>
                  _createPatient(data, isClinical, addToQueue: true),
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
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (canRegister)
                            queuedByPatientId.containsKey(p.id)
                                ? VeayosChip(
                                    label:
                                        'In Queue · ${queuedByPatientId[p.id]!.tokenNumber}',
                                    tone: VeayosChipTone.success,
                                  )
                                : VeayosButton(
                                    label: 'Add to Queue',
                                    size: VeayosButtonSize.sm,
                                    variant: VeayosButtonVariant.secondary,
                                    onPressed:
                                        conn == VeayosConnectionState.offline
                                        ? null
                                        : () => _addPatientToQueue(p),
                                  ),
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
            const SizedBox(height: VeayosSpace.s2),
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_selected!.dpdpConsentAt != null)
                  const VeayosChip(
                    label: 'DPDP Consent Verified',
                    tone: VeayosChipTone.success,
                  ),
                if ((_selected!.emergencyContact ?? '').isNotEmpty)
                  VeayosChip(
                    label: 'Emergency: ${_selected!.emergencyContact}',
                    tone: VeayosChipTone.neutral,
                  ),
                if (canRegister)
                  VeayosButton(
                    label: 'Edit Demographics',
                    size: VeayosButtonSize.sm,
                    variant: VeayosButtonVariant.secondary,
                    onPressed: conn == VeayosConnectionState.offline
                        ? null
                        : () => _editSelected(role),
                  ),
              ],
            ),
            if (isClinical) ...[
              const SizedBox(height: VeayosSpace.s3),
              Wrap(
                spacing: VeayosSpace.s2,
                children: [
                  ChoiceChip(
                    label: const Text('History & Allergies'),
                    selected: _detailTab == 0,
                    onSelected: (_) => setState(() => _detailTab = 0),
                  ),
                  ChoiceChip(
                    label: const Text('Vitals'),
                    selected: _detailTab == 1,
                    onSelected: (_) => setState(() => _detailTab = 1),
                  ),
                  ChoiceChip(
                    label: const Text('Care (Diabetes/BP & Vaccines)'),
                    selected: _detailTab == 2,
                    onSelected: (_) => setState(() => _detailTab = 2),
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              if (_detailTab == 0)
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
                  onAddPastHistory: (category, desc, yr) async {
                    await ref
                        .read(patientRepositoryProvider)
                        .addPastHistory(
                          patientId: _selected!.id,
                          category: category,
                          description: desc,
                          yearOrDate: yr,
                        );
                    await _selectPatient(_selected!, role);
                  },
                  onInspectVisit: (v) => showVisitDetailDialog(
                    context,
                    ref,
                    visitId: v.id,
                    headerLabel: 'Visit v${v.version} (${v.status})',
                  ),
                )
              else if (_detailTab == 1)
                SizedBox(
                  height: 520,
                  child: VitalsScreen(initialPatientId: _selected!.id),
                )
              else
                SizedBox(
                  height: 560,
                  child: PreventiveScreen(initialPatientId: _selected!.id),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
