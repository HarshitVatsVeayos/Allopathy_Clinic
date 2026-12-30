// File: lib/features/preventive_care/presentation/preventive_screen.dart
// Purpose: Chronic & Preventive Care workspace (Diabetes/BP follow-ups, overdue queue, Doctor-approved vaccines).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../patients/data/patient_repository.dart';
import '../../patients/domain/patient_models.dart';
import '../data/preventive_providers.dart';
import '../data/preventive_repository.dart';
import '../domain/preventive_models.dart';
import '../domain/vaccine_models.dart';
import 'chronic_followup_panel.dart';
import 'chronic_overdue_panel.dart';
import 'vaccination_panel.dart';

/// Chronic Diabetes/BP Follow-Up & Doctor-Approved Vaccination Schedule screen (`/care`).
class PreventiveScreen extends ConsumerStatefulWidget {
  /// Creates a [PreventiveScreen].
  const PreventiveScreen({super.key, this.initialPatientId});

  final String? initialPatientId;

  @override
  ConsumerState<PreventiveScreen> createState() => _PreventiveScreenState();
}

class _PreventiveScreenState extends ConsumerState<PreventiveScreen> {
  int _tabIndex = 0;
  String _selectedPatientId = '';
  String _overdueProgram = 'All';
  String _overdueFilter = 'Overdue';
  bool _clinicWideVaccines = false;
  bool _submitting = false;
  String? _statusNotice;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    _selectedPatientId = widget.initialPatientId ?? '';
  }

  void _refreshAll() {
    ref.invalidate(overdueFollowUpsProvider);
    ref.invalidate(clinicVaccineScheduleProvider);
    ref.invalidate(chronicPatientSummaryProvider);
    ref.invalidate(patientVaccinationsProvider);
  }

  Future<T?> _runAction<T>(
    Future<T> Function() fn,
    String Function(T result) onSuccess,
  ) async {
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      final result = await fn();
      _refreshAll();
      if (mounted) setState(() => _statusNotice = onSuccess(result));
      return result;
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
      return null;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor && role != ClinicRole.nurse) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Preventive care restricted',
          message:
              'Admin, Receptionist, and Pharmacist cannot access Diabetes/BP follow-ups or clinical vaccination records.',
        ),
      );
    }

    final isDoctor = role == ClinicRole.doctor;
    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;

    final patients =
        ref.watch(patientListProvider).valueOrNull ?? const <PatientModel>[];
    if (_selectedPatientId.isEmpty && patients.isNotEmpty) {
      _selectedPatientId = patients.first.id;
    }

    final overdueArg = (program: _overdueProgram, filter: _overdueFilter);
    final overdueAsync = ref.watch(overdueFollowUpsProvider(overdueArg));
    final scheduleAsync = ref.watch(clinicVaccineScheduleProvider);
    final summaryAsync = ref.watch(
      chronicPatientSummaryProvider(_selectedPatientId),
    );
    final vaxParam = _clinicWideVaccines ? null : _selectedPatientId;
    final vaxAsync = ref.watch(patientVaccinationsProvider(vaxParam));

    final overdue =
        overdueAsync.valueOrNull ?? const <ChronicOverdueItemModel>[];
    final schedule =
        scheduleAsync.valueOrNull ?? const <ClinicVaccineScheduleItemModel>[];
    final summary = summaryAsync.valueOrNull;
    final vaxList = vaxAsync.valueOrNull ?? const <PatientVaccinationModel>[];

    final isLoading = switch (_tabIndex) {
      0 =>
        _selectedPatientId.isNotEmpty &&
            summaryAsync.isLoading &&
            !summaryAsync.hasValue,
      1 => overdueAsync.isLoading && !overdueAsync.hasValue,
      _ =>
        (scheduleAsync.isLoading && !scheduleAsync.hasValue) ||
            (vaxAsync.isLoading && !vaxAsync.hasValue),
    };
    final asyncErr = switch (_tabIndex) {
      0 => summaryAsync.hasError ? summaryAsync.error.toString() : null,
      1 => overdueAsync.hasError ? overdueAsync.error.toString() : null,
      _ =>
        scheduleAsync.hasError
            ? scheduleAsync.error.toString()
            : (vaxAsync.hasError ? vaxAsync.error.toString() : null),
    };

    final repo = ref.read(preventiveRepositoryProvider);

    return ListView(
      padding: const EdgeInsets.all(VeayosSpace.s6),
      children: [
        VeayosSectionCard(
          title: 'Patient Context (Diabetes, BP & Vaccinations)',
          trailing: VeayosButton(
            label: 'Refresh',
            size: VeayosButtonSize.sm,
            variant: VeayosButtonVariant.ghost,
            onPressed: isOffline ? null : _refreshAll,
          ),
          child: DropdownButtonFormField<String>(
            value: patients.any((p) => p.id == _selectedPatientId)
                ? _selectedPatientId
                : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Select patient'),
            items: patients
                .map(
                  (p) => DropdownMenuItem(
                    value: p.id,
                    child: Text(
                      '${p.uhid} · ${p.name} (${p.ageYears}y ${p.sex})',
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _selectedPatientId = v ?? ''),
          ),
        ),
        const SizedBox(height: VeayosSpace.s3),
        Wrap(
          spacing: VeayosSpace.s2,
          runSpacing: VeayosSpace.s2,
          children: [
            ChoiceChip(
              label: const Text('Diabetes & BP Follow-up'),
              selected: _tabIndex == 0,
              onSelected: (_) => setState(() => _tabIndex = 0),
            ),
            ChoiceChip(
              label: Text('Overdue List (${overdue.length})'),
              selected: _tabIndex == 1,
              onSelected: (_) => setState(() => _tabIndex = 1),
            ),
            ChoiceChip(
              label: Text('Vaccination Schedule (${schedule.length})'),
              selected: _tabIndex == 2,
              onSelected: (_) => setState(() => _tabIndex = 2),
            ),
          ],
        ),
        if (_statusNotice != null) ...[
          const SizedBox(height: VeayosSpace.s3),
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.success,
            title: 'Saved',
            message: _statusNotice!,
          ),
        ],
        if (_actionError != null) ...[
          const SizedBox(height: VeayosSpace.s3),
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Care operation blocked',
            message: _actionError!,
          ),
        ],
        const SizedBox(height: VeayosSpace.s4),
        VeayosStateView(
          isLoading: isLoading,
          isEmpty: false,
          connectionState: conn,
          errorMessage: asyncErr,
          emptyTitle: 'No preventive care data',
          emptyMessage: 'Select a patient or add clinic vaccine schedule rows.',
          onRetry: _refreshAll,
          child: switch (_tabIndex) {
            0 => ChronicFollowUpPanel(
              summary: summary,
              isDoctor: isDoctor,
              isOffline: isOffline,
              isSubmitting: _submitting,
              onSavePlan:
                  ({
                    planId,
                    required patientId,
                    required program,
                    required nextReviewDate,
                    required status,
                    targetNote,
                    notes,
                  }) => _runAction<ChronicFollowUpPlanModel>(
                    () => repo.saveFollowUpPlan(
                      planId: planId,
                      patientId: patientId,
                      program: program,
                      nextReviewDate: nextReviewDate,
                      status: status,
                      targetNote: targetNote,
                      notes: notes,
                    ),
                    (p) =>
                        'Saved ${p.program} follow-up plan (next review: ${p.nextReviewDate}).',
                  ),
            ),
            1 => ChronicOverduePanel(
              items: overdue,
              programFilter: _overdueProgram,
              dueFilter: _overdueFilter,
              onProgramChanged: (p) => setState(() => _overdueProgram = p),
              onDueFilterChanged: (f) => setState(() => _overdueFilter = f),
              onSelectPatient: (pid) => setState(() {
                _selectedPatientId = pid;
                _tabIndex = 0;
              }),
            ),
            _ => VaccinationPanel(
              selectedPatientId: _selectedPatientId,
              schedule: schedule,
              vaccinations: vaxList,
              isDoctor: isDoctor,
              isOffline: isOffline,
              isSubmitting: _submitting,
              clinicWideMode: _clinicWideVaccines,
              onToggleClinicWide: (v) =>
                  setState(() => _clinicWideVaccines = v),
              onSaveScheduleItem:
                  ({
                    scheduleId,
                    required vaccineName,
                    required doseLabel,
                    scheduleNote,
                    required sortOrder,
                  }) => _runAction<ClinicVaccineScheduleItemModel>(
                    () => repo.saveClinicVaccineScheduleItem(
                      scheduleId: scheduleId,
                      vaccineName: vaccineName,
                      doseLabel: doseLabel,
                      scheduleNote: scheduleNote,
                      sortOrder: sortOrder,
                    ),
                    (s) =>
                        'Saved "${s.vaccineName} (${s.doseLabel})" as Draft (awaiting Doctor approval).',
                  ),
              onApproveScheduleItem:
                  ({
                    required scheduleId,
                    required decision,
                  }) => _runAction<ClinicVaccineScheduleItemModel>(
                    () => repo.approveClinicVaccineScheduleItem(
                      scheduleId: scheduleId,
                      decision: decision,
                    ),
                    (s) =>
                        'Marked "${s.vaccineName} (${s.doseLabel})" as ${s.status}.',
                  ),
              onRecordPatientVaccination:
                  ({
                    vaccinationId,
                    required patientId,
                    scheduleItemId,
                    required dueDate,
                    givenDate,
                    lotOrBatch,
                    notes,
                  }) => _runAction<PatientVaccinationModel>(
                    () => repo.recordPatientVaccination(
                      vaccinationId: vaccinationId,
                      patientId: patientId,
                      scheduleItemId: scheduleItemId,
                      dueDate: dueDate,
                      givenDate: givenDate,
                      lotOrBatch: lotOrBatch,
                      notes: notes,
                    ),
                    (v) =>
                        'Saved ${v.vaccineName} (${v.doseLabel}) — ${v.computedStatus}.',
                  ),
            ),
          },
        ),
      ],
    );
  }
}
