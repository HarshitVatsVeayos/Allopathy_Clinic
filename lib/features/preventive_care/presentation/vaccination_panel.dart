// File: lib/features/preventive_care/presentation/vaccination_panel.dart
// Purpose: Patient vaccination given/due dates and Doctor-approved editable clinic vaccination schedule UI.

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/vaccine_models.dart';
import 'vaccination_dialogs.dart';

/// Displays patient vaccination dates and clinic editable vaccine schedule with Doctor approval.
class VaccinationPanel extends StatefulWidget {
  /// Creates a [VaccinationPanel].
  const VaccinationPanel({
    super.key,
    required this.selectedPatientId,
    required this.schedule,
    required this.vaccinations,
    required this.isDoctor,
    required this.isOffline,
    required this.isSubmitting,
    required this.clinicWideMode,
    required this.onToggleClinicWide,
    required this.onSaveScheduleItem,
    required this.onApproveScheduleItem,
    required this.onRecordPatientVaccination,
  });

  final String selectedPatientId;
  final List<ClinicVaccineScheduleItemModel> schedule;
  final List<PatientVaccinationModel> vaccinations;
  final bool isDoctor;
  final bool isOffline;
  final bool isSubmitting;
  final bool clinicWideMode;
  final ValueChanged<bool> onToggleClinicWide;
  final Future<void> Function({
    String? scheduleId,
    required String vaccineName,
    required String doseLabel,
    String? scheduleNote,
    required int sortOrder,
  })
  onSaveScheduleItem;
  final Future<void> Function({
    required String scheduleId,
    required String decision,
  })
  onApproveScheduleItem;
  final Future<void> Function({
    String? vaccinationId,
    required String patientId,
    String? scheduleItemId,
    required String dueDate,
    String? givenDate,
    String? lotOrBatch,
    String? notes,
  })
  onRecordPatientVaccination;

  @override
  State<VaccinationPanel> createState() => _VaccinationPanelState();
}

class _VaccinationPanelState extends State<VaccinationPanel> {
  String _statusFilter = 'All';

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final disabled = widget.isOffline || widget.isSubmitting;
    final approved = widget.schedule.where((s) => s.isApproved).toList();
    final filteredVax = widget.vaccinations.where((v) {
      if (_statusFilter == 'All') return true;
      return v.computedStatus == _statusFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VeayosSectionCard(
          title:
              'Patient Vaccinations — Given & Due Dates (${filteredVax.length})',
          trailing: Wrap(
            spacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                label: const Text('All Clinic'),
                selected: widget.clinicWideMode,
                onSelected: widget.onToggleClinicWide,
              ),
              VeayosButton(
                label: 'Assign Vaccine',
                size: VeayosButtonSize.sm,
                onPressed:
                    (disabled ||
                        widget.selectedPatientId.isEmpty ||
                        approved.isEmpty)
                    ? null
                    : () => showPatientVaccinationDialog(
                        context,
                        approvedSchedule: approved,
                        patientId: widget.selectedPatientId,
                        onSave: widget.onRecordPatientVaccination,
                      ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (approved.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: VeayosSpace.s3),
                  child: VeayosAlertBanner(
                    severity: VeayosAlertSeverity.info,
                    title: 'No Doctor-Approved Schedule Yet',
                    message:
                        'Add editable rows to the Clinic Vaccination Schedule below and have a Doctor approve them before assigning doses to patients.',
                  ),
                ),
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                children: [
                  for (final f in ['All', 'Overdue', 'Due', 'Given'])
                    ChoiceChip(
                      label: Text(f),
                      selected: _statusFilter == f,
                      onSelected: (_) => setState(() => _statusFilter = f),
                    ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              if (filteredVax.isEmpty)
                Text(
                  'No vaccination records match the selected filter.',
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                )
              else
                for (final v in filteredVax)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
                    padding: const EdgeInsets.all(VeayosSpace.s3),
                    decoration: BoxDecoration(
                      color: v.computedStatus == 'Overdue'
                          ? c.statusCriticalBg
                          : c.surfaceSunken,
                      borderRadius: BorderRadius.circular(VeayosRadius.md),
                      border: Border.all(
                        color: v.computedStatus == 'Overdue'
                            ? c.borderCritical
                            : c.borderDefault,
                        width: VeayosStroke.hairline,
                      ),
                    ),
                    child: Wrap(
                      spacing: VeayosSpace.s3,
                      runSpacing: VeayosSpace.s2,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: VeayosSpace.s2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${v.vaccineName} · ${v.doseLabel}',
                                  style: VeayosTypography.headingH4.copyWith(
                                    color: c.textPrimary,
                                  ),
                                ),
                                VeayosChip(
                                  label: v.computedStatus == 'Overdue'
                                      ? 'Overdue ${v.daysOverdue}d'
                                      : v.computedStatus,
                                  tone: switch (v.computedStatus) {
                                    'Given' => VeayosChipTone.success,
                                    'Overdue' => VeayosChipTone.critical,
                                    _ => VeayosChipTone.warning,
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: VeayosSpace.s1),
                            Text(
                              '${widget.clinicWideMode && (v.patientName ?? '').isNotEmpty ? '${v.patientName} (${v.patientUhid ?? ''}) · ' : ''}'
                              'Due: ${v.dueDate} · Given: ${v.givenDate ?? 'Not yet given'}'
                              '${(v.lotOrBatch ?? '').isNotEmpty ? ' · Lot: ${v.lotOrBatch}' : ''}',
                              style: VeayosTypography.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        VeayosButton(
                          label: v.givenDate == null
                              ? 'Mark Given'
                              : 'Edit Dates',
                          size: VeayosButtonSize.sm,
                          variant: VeayosButtonVariant.secondary,
                          onPressed: disabled
                              ? null
                              : () => showPatientVaccinationDialog(
                                  context,
                                  existing: v,
                                  approvedSchedule: approved,
                                  patientId: v.patientId,
                                  onSave: widget.onRecordPatientVaccination,
                                ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title:
              'Clinic Vaccination Schedule (Editable · Doctor Approval Required · ${widget.schedule.length})',
          state: widget.schedule.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage:
              'No clinic schedule defined. Add clinic vaccine rows and obtain Doctor approval (no pre-built schedule is invented).',
          trailing: VeayosButton(
            label: 'Add Schedule Row',
            size: VeayosButtonSize.sm,
            onPressed: disabled
                ? null
                : () => showVaccineScheduleItemDialog(
                    context,
                    onSave: widget.onSaveScheduleItem,
                  ),
          ),
          child: Column(
            children: [
              for (final item in widget.schedule)
                ListTile(
                  leading: VeayosChip(
                    label: '${item.status} v${item.version}',
                    tone: switch (item.status) {
                      'Approved' => VeayosChipTone.success,
                      'Draft' => VeayosChipTone.warning,
                      _ => VeayosChipTone.neutral,
                    },
                  ),
                  title: Text(
                    '${item.vaccineName} · ${item.doseLabel}',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if ((item.scheduleNote ?? '').isNotEmpty)
                        item.scheduleNote!,
                      if (item.isApproved &&
                          (item.approvedByName ?? '').isNotEmpty)
                        'Approved by ${item.approvedByName}',
                      if (item.status == 'Draft') 'Awaiting Doctor approval',
                    ].join(' · '),
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  trailing: Wrap(
                    spacing: VeayosSpace.s2,
                    children: [
                      VeayosButton(
                        label: 'Edit',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.ghost,
                        onPressed: disabled
                            ? null
                            : () => showVaccineScheduleItemDialog(
                                context,
                                existing: item,
                                onSave: widget.onSaveScheduleItem,
                              ),
                      ),
                      if (widget.isDoctor && item.status != 'Approved')
                        VeayosButton(
                          label: 'Approve',
                          size: VeayosButtonSize.sm,
                          onPressed: disabled
                              ? null
                              : () => widget.onApproveScheduleItem(
                                  scheduleId: item.id,
                                  decision: 'Approved',
                                ),
                        ),
                      if (widget.isDoctor && item.status != 'Archived')
                        VeayosButton(
                          label: 'Archive',
                          size: VeayosButtonSize.sm,
                          variant: VeayosButtonVariant.secondary,
                          onPressed: disabled
                              ? null
                              : () => widget.onApproveScheduleItem(
                                  scheduleId: item.id,
                                  decision: 'Archived',
                                ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
