// File: lib/features/admin/presentation/admin_screen.dart
// Purpose: S11 VEAYOS Employee Admin screen to onboard clinics, register/edit Doctors & Staff, and view Audit Logs.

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
import '../data/admin_repository.dart';
import '../domain/admin_models.dart';

/// VEAYOS platform Admin screen (`S11`) — zero access to patient or clinical data.
class AdminScreen extends ConsumerStatefulWidget {
  /// Creates an [AdminScreen].
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  bool _loading = true;
  String? _loadError;
  String? _actionError;
  List<ClinicSettingsModel> _clinics = [];
  List<StaffModel> _staff = [];
  List<AuditLogModel> _audits = [];

  String _clinicId = 'clinic-a';
  String _clinicName = '';
  String _consultFeeRupees = '500';
  String _gstRatePct = '0';
  String _gstin = '';
  String _clinicAddress = '';
  String _clinicPhone = '';
  String _letterheadText = '';

  String? _editingStaffId;
  String _staffClinicId = 'clinic-a';
  String _staffName = '';
  String _staffEmail = '';
  String _staffPhone = '';
  String _staffRole = 'Doctor';
  String _staffRegNumber = '';
  String _staffTempPassword = '';
  String _auditOutcomeFilter = 'All';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final repo = ref.read(adminRepositoryProvider);
      final clinics = await repo.listAllClinics();
      final staff = await repo.listStaff();
      final audits = await repo.listAuditLogs();
      if (mounted) {
        setState(() {
          _clinics = clinics;
          _staff = staff;
          _audits = audits;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loadError = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveClinic() async {
    if (_clinicId.trim().isEmpty || _clinicName.trim().isEmpty) {
      setState(() => _actionError = 'Clinic ID and Clinic Name are required.');
      return;
    }
    setState(() => _actionError = null);
    final rupees = int.tryParse(_consultFeeRupees.trim()) ?? 500;
    final gstPct = int.tryParse(_gstRatePct.trim()) ?? 0;
    try {
      await ref
          .read(adminRepositoryProvider)
          .saveClinic(
            clinicId: _clinicId.trim(),
            name: _clinicName.trim(),
            defaultConsultFeePaise: rupees * 100,
            gstRatePct: gstPct,
            address: _clinicAddress.trim(),
            phone: _clinicPhone.trim(),
            letterheadText: _letterheadText.trim(),
            gstin: _gstin.trim(),
          );
      await _load();
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  Future<void> _saveStaff() async {
    // Why: Doctors must have a valid medical registration number before prescribing.
    if (_staffRole == 'Doctor' && _staffRegNumber.trim().isEmpty) {
      setState(
        () => _actionError =
            'Medical registration number is required for Doctors.',
      );
      return;
    }
    setState(() => _actionError = null);
    try {
      final repo = ref.read(adminRepositoryProvider);
      if (_editingStaffId != null) {
        await repo.updateStaff(
          staffId: _editingStaffId!,
          clinicId: _staffClinicId.trim(),
          name: _staffName.trim(),
          phone: _staffPhone.trim(),
          role: _staffRole,
          regNumber: _staffRegNumber.trim(),
        );
      } else {
        if (_staffName.trim().isEmpty || _staffEmail.trim().isEmpty) {
          setState(() => _actionError = 'Name and Email are required.');
          return;
        }
        await repo.createStaff(
          clinicId: _staffClinicId.trim(),
          name: _staffName.trim(),
          email: _staffEmail.trim(),
          phone: _staffPhone.trim(),
          role: _staffRole,
          regNumber: _staffRegNumber.trim(),
          tempPassword: _staffTempPassword,
        );
      }
      _editingStaffId = null;
      _staffName = '';
      _staffEmail = '';
      _staffPhone = '';
      _staffRegNumber = '';
      _staffTempPassword = '';
      await _load();
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final conn = ref.watch(connectivityProvider);
    final role = ref.watch(authControllerProvider).valueOrNull?.role;

    if (role != ClinicRole.admin) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'VEAYOS Admin only',
          message:
              'Only VEAYOS Admin employees can onboard clinics or doctors.',
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: VeayosStateView(
        isLoading: _loading,
        isEmpty: false,
        connectionState: conn,
        errorMessage: _loadError,
        emptyTitle: 'Nothing loaded',
        emptyMessage: 'Retry to load VEAYOS admin console.',
        onRetry: _load,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_actionError != null) ...[
              VeayosAlertBanner(
                severity: VeayosAlertSeverity.critical,
                title: 'Action failed',
                message: _actionError!,
              ),
              const SizedBox(height: VeayosSpace.s3),
            ],
            VeayosSectionCard(
              title: 'Clinics (${_clinics.length}) — VEAYOS Platform Admin',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s3,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      SizedBox(
                        width: 140,
                        child: VeayosField(
                          label: 'Clinic ID',
                          value: _clinicId,
                          onChanged: (v) => _clinicId = v,
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: VeayosField(
                          label: 'Clinic Name',
                          value: _clinicName,
                          onChanged: (v) => _clinicName = v,
                        ),
                      ),
                      SizedBox(
                        width: 130,
                        child: VeayosField(
                          label: 'Consult Fee (₹)',
                          value: _consultFeeRupees,
                          isNumeric: true,
                          onChanged: (v) => _consultFeeRupees = v,
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: VeayosField(
                          label: 'GST Rate (%)',
                          value: _gstRatePct,
                          isNumeric: true,
                          onChanged: (v) => _gstRatePct = v,
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: VeayosField(
                          label: 'GSTIN (Optional)',
                          value: _gstin,
                          onChanged: (v) => _gstin = v,
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: VeayosField(
                          label: 'Clinic Address',
                          value: _clinicAddress,
                          onChanged: (v) => _clinicAddress = v,
                        ),
                      ),
                      SizedBox(
                        width: 140,
                        child: VeayosField(
                          label: 'Clinic Phone',
                          value: _clinicPhone,
                          isNumeric: true,
                          onChanged: (v) => _clinicPhone = v,
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: VeayosField(
                          label: 'Letterhead Note',
                          hint: 'OPD Hours / Footer',
                          value: _letterheadText,
                          onChanged: (v) => _letterheadText = v,
                        ),
                      ),
                      VeayosButton(
                        label: 'Save Clinic',
                        onPressed: conn == VeayosConnectionState.offline
                            ? null
                            : _saveClinic,
                      ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  Wrap(
                    spacing: VeayosSpace.s2,
                    runSpacing: VeayosSpace.s2,
                    children: [
                      for (final cl in _clinics)
                        VeayosChip(
                          label:
                              '${cl.clinicId}: ${cl.name} (₹${cl.defaultConsultFeePaise ~/ 100} · GST ${cl.gstRatePct}%)',
                          tone: VeayosChipTone.brand,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
            VeayosSectionCard(
              title: _editingStaffId == null
                  ? 'Register Doctor / Staff (${_staff.length})'
                  : 'Edit Doctor / Staff',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s3,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      SizedBox(
                        width: 130,
                        child: VeayosField(
                          label: 'Target Clinic ID',
                          value: _staffClinicId,
                          onChanged: (v) => _staffClinicId = v,
                        ),
                      ),
                      SizedBox(
                        width: 180,
                        child: VeayosField(
                          label: 'Full Name',
                          value: _staffName,
                          onChanged: (v) => _staffName = v,
                        ),
                      ),
                      if (_editingStaffId == null)
                        SizedBox(
                          width: 210,
                          child: VeayosField(
                            label: 'Email',
                            value: _staffEmail,
                            onChanged: (v) => _staffEmail = v,
                          ),
                        ),
                      SizedBox(
                        width: 140,
                        child: VeayosField(
                          label: 'Phone',
                          value: _staffPhone,
                          isNumeric: true,
                          onChanged: (v) => _staffPhone = v,
                        ),
                      ),
                      DropdownButton<String>(
                        value: _staffRole,
                        items: [
                          for (final r in [
                            'Doctor',
                            'Receptionist',
                            'Nurse',
                            'Pharmacist',
                            'Admin',
                          ])
                            DropdownMenuItem(value: r, child: Text(r)),
                        ],
                        onChanged: (v) =>
                            setState(() => _staffRole = v ?? 'Doctor'),
                      ),
                      SizedBox(
                        width: 170,
                        child: VeayosField(
                          label: 'Medical Reg No.',
                          value: _staffRegNumber,
                          onChanged: (v) => _staffRegNumber = v,
                        ),
                      ),
                      if (_editingStaffId == null)
                        SizedBox(
                          width: 160,
                          child: VeayosField(
                            label: 'Password',
                            value: _staffTempPassword,
                            onChanged: (v) => _staffTempPassword = v,
                          ),
                        ),
                      VeayosButton(
                        label: _editingStaffId == null
                            ? 'Register Doctor / Staff'
                            : 'Update Details',
                        onPressed: _saveStaff,
                      ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  for (final s in _staff)
                    ListTile(
                      title: Text(
                        '${s.name} · ${s.role} (${s.clinicId})',
                        style: VeayosTypography.bodySmall.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${s.email}${s.regNumber != null ? ' · Reg: ${s.regNumber}' : ''}',
                        style: VeayosTypography.caption.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                      trailing: VeayosButton(
                        label: 'Edit',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.secondary,
                        onPressed: () => setState(() {
                          _editingStaffId = s.id;
                          _staffClinicId = s.clinicId;
                          _staffName = s.name;
                          _staffPhone = s.phone ?? '';
                          _staffRole = s.role;
                          _staffRegNumber = s.regNumber ?? '';
                        }),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
            VeayosSectionCard(
              title: 'Audit Log (${_audits.length} — Read-only, No PII/PHI)',
              trailing: Wrap(
                spacing: VeayosSpace.s2,
                children: [
                  for (final f in ['All', 'Allowed', 'Denied'])
                    ChoiceChip(
                      label: Text(f),
                      selected: _auditOutcomeFilter == f,
                      onSelected: (_) =>
                          setState(() => _auditOutcomeFilter = f),
                    ),
                ],
              ),
              child: Column(
                children: [
                  for (final a
                      in _audits
                          .where(
                            (e) =>
                                _auditOutcomeFilter == 'All' ||
                                e.outcome == _auditOutcomeFilter,
                          )
                          .take(25))
                    ListTile(
                      leading: VeayosChip(
                        label: a.outcome,
                        tone: a.outcome == 'Denied'
                            ? VeayosChipTone.critical
                            : VeayosChipTone.success,
                      ),
                      title: Text(
                        '[${a.clinicId}] ${a.actorRole} · ${a.action} · ${a.resourceType}',
                        style: VeayosTypography.bodySmall.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${a.timestamp} · ${a.summary}',
                        style: VeayosTypography.caption.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
