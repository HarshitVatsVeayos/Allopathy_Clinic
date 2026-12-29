// File: lib/features/admin/presentation/admin_screen.dart
// Purpose: S11 VEAYOS Employee Admin screen for Clinics, Doctors/Staff, Reports, Backups, and Audit Logs.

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
import 'admin_audit_panel.dart';
import 'admin_reports_panel.dart';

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

  final _clinicIdCtrl = TextEditingController(text: 'clinic-a');
  final _clinicNameCtrl = TextEditingController();
  final _branchCtrl = TextEditingController();
  final _timingsCtrl = TextEditingController();
  final _feeCtrl = TextEditingController(text: '500');
  final _gstRateCtrl = TextEditingController(text: '0');
  final _gstinCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _letterheadCtrl = TextEditingController();

  String? _editingStaffId;
  final _staffClinicCtrl = TextEditingController(text: 'clinic-a');
  final _staffNameCtrl = TextEditingController();
  final _staffEmailCtrl = TextEditingController();
  final _staffPhoneCtrl = TextEditingController();
  String _staffRole = 'Doctor';
  final _staffRegCtrl = TextEditingController();
  final _staffPassCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _clinicIdCtrl,
      _clinicNameCtrl,
      _branchCtrl,
      _timingsCtrl,
      _feeCtrl,
      _gstRateCtrl,
      _gstinCtrl,
      _addressCtrl,
      _phoneCtrl,
      _letterheadCtrl,
      _staffClinicCtrl,
      _staffNameCtrl,
      _staffEmailCtrl,
      _staffPhoneCtrl,
      _staffRegCtrl,
      _staffPassCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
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
      if (!mounted) return;
      setState(() {
        _clinics = clinics;
        _staff = staff;
        _audits = audits;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _prefillClinic(ClinicSettingsModel cl) {
    setState(() {
      _clinicIdCtrl.text = cl.clinicId;
      _clinicNameCtrl.text = cl.name;
      _branchCtrl.text = cl.branchName ?? '';
      _timingsCtrl.text = cl.opdTimings ?? '';
      _feeCtrl.text = '${cl.defaultConsultFeePaise ~/ 100}';
      _gstRateCtrl.text = '${cl.gstRatePct}';
      _gstinCtrl.text = cl.gstin ?? '';
      _addressCtrl.text = cl.address ?? '';
      _phoneCtrl.text = cl.phone ?? '';
      _letterheadCtrl.text = cl.letterheadText ?? '';
      _actionError = null;
    });
  }

  Future<void> _saveClinic() async {
    if (_clinicIdCtrl.text.trim().isEmpty ||
        _clinicNameCtrl.text.trim().isEmpty) {
      setState(() => _actionError = 'Clinic ID and Clinic Name are required.');
      return;
    }
    setState(() => _actionError = null);
    final rupees = int.tryParse(_feeCtrl.text.trim()) ?? 500;
    final gstPct = int.tryParse(_gstRateCtrl.text.trim()) ?? 0;
    try {
      await ref
          .read(adminRepositoryProvider)
          .saveClinic(
            clinicId: _clinicIdCtrl.text.trim(),
            name: _clinicNameCtrl.text.trim(),
            branchName: _branchCtrl.text.trim(),
            opdTimings: _timingsCtrl.text.trim(),
            defaultConsultFeePaise: rupees * 100,
            gstRatePct: gstPct,
            address: _addressCtrl.text.trim(),
            phone: _phoneCtrl.text.trim(),
            letterheadText: _letterheadCtrl.text.trim(),
            gstin: _gstinCtrl.text.trim(),
          );
      await _load();
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  Future<void> _saveStaff() async {
    // Why: Doctors must have a valid medical registration number before prescribing.
    if (_staffRole == 'Doctor' && _staffRegCtrl.text.trim().isEmpty) {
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
          clinicId: _staffClinicCtrl.text.trim(),
          name: _staffNameCtrl.text.trim(),
          phone: _staffPhoneCtrl.text.trim(),
          role: _staffRole,
          regNumber: _staffRegCtrl.text.trim(),
        );
      } else {
        if (_staffNameCtrl.text.trim().isEmpty ||
            _staffEmailCtrl.text.trim().isEmpty) {
          setState(() => _actionError = 'Name and Email are required.');
          return;
        }
        await repo.createStaff(
          clinicId: _staffClinicCtrl.text.trim(),
          name: _staffNameCtrl.text.trim(),
          email: _staffEmailCtrl.text.trim(),
          phone: _staffPhoneCtrl.text.trim(),
          role: _staffRole,
          regNumber: _staffRegCtrl.text.trim(),
          tempPassword: _staffPassCtrl.text,
        );
      }
      _editingStaffId = null;
      for (final ctrl in [
        _staffNameCtrl,
        _staffEmailCtrl,
        _staffPhoneCtrl,
        _staffRegCtrl,
        _staffPassCtrl,
      ]) {
        ctrl.clear();
      }
      await _load();
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  Future<void> _toggleStaffActive(StaffModel staff) async {
    setState(() => _actionError = null);
    try {
      await ref
          .read(adminRepositoryProvider)
          .updateStaff(staffId: staff.id, isActive: !staff.isActive);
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

    final isOffline = conn == VeayosConnectionState.offline;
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
              title: 'Clinics (${_clinics.length}) — Profile, Timings & Fees',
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
                          label: 'Clinic ID',
                          controller: _clinicIdCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: VeayosField(
                          label: 'Clinic Name',
                          controller: _clinicNameCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 160,
                        child: VeayosField(
                          label: 'Branch Name',
                          controller: _branchCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 230,
                        child: VeayosField(
                          label: 'OPD Timings',
                          hint: 'Mon-Sat 09:00-13:00',
                          controller: _timingsCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 120,
                        child: VeayosField(
                          label: 'Consult Fee (₹)',
                          isNumeric: true,
                          controller: _feeCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: VeayosField(
                          label: 'GST Rate (%)',
                          isNumeric: true,
                          controller: _gstRateCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: VeayosField(
                          label: 'GSTIN (Optional)',
                          controller: _gstinCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: VeayosField(
                          label: 'Clinic Address',
                          controller: _addressCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 140,
                        child: VeayosField(
                          label: 'Clinic Phone',
                          isNumeric: true,
                          controller: _phoneCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: VeayosField(
                          label: 'Letterhead Note',
                          controller: _letterheadCtrl,
                        ),
                      ),
                      VeayosButton(
                        label: 'Save Clinic',
                        onPressed: isOffline ? null : _saveClinic,
                      ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  Wrap(
                    spacing: VeayosSpace.s2,
                    runSpacing: VeayosSpace.s2,
                    children: [
                      for (final cl in _clinics)
                        ActionChip(
                          label: Text(
                            '${cl.clinicId}: ${cl.name} (₹${cl.defaultConsultFeePaise ~/ 100} · GST ${cl.gstRatePct}%)',
                          ),
                          onPressed: () => _prefillClinic(cl),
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
                          controller: _staffClinicCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 180,
                        child: VeayosField(
                          label: 'Full Name',
                          controller: _staffNameCtrl,
                        ),
                      ),
                      if (_editingStaffId == null)
                        SizedBox(
                          width: 210,
                          child: VeayosField(
                            label: 'Email',
                            controller: _staffEmailCtrl,
                          ),
                        ),
                      SizedBox(
                        width: 140,
                        child: VeayosField(
                          label: 'Phone',
                          isNumeric: true,
                          controller: _staffPhoneCtrl,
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
                          controller: _staffRegCtrl,
                        ),
                      ),
                      if (_editingStaffId == null)
                        SizedBox(
                          width: 160,
                          child: VeayosField(
                            label: 'Password',
                            obscureText: true,
                            controller: _staffPassCtrl,
                          ),
                        ),
                      VeayosButton(
                        label: _editingStaffId == null
                            ? 'Register Doctor / Staff'
                            : 'Update Details',
                        onPressed: isOffline ? null : _saveStaff,
                      ),
                      if (_editingStaffId != null)
                        VeayosButton(
                          label: 'Cancel Edit',
                          variant: VeayosButtonVariant.ghost,
                          onPressed: () =>
                              setState(() => _editingStaffId = null),
                        ),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  for (final s in _staff)
                    ListTile(
                      leading: VeayosChip(
                        label: s.isActive ? 'Active' : 'Disabled',
                        tone: s.isActive
                            ? VeayosChipTone.success
                            : VeayosChipTone.critical,
                      ),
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
                      trailing: Wrap(
                        spacing: VeayosSpace.s2,
                        children: [
                          VeayosButton(
                            label: 'Edit',
                            size: VeayosButtonSize.sm,
                            variant: VeayosButtonVariant.secondary,
                            onPressed: () => setState(() {
                              _editingStaffId = s.id;
                              _staffClinicCtrl.text = s.clinicId;
                              _staffNameCtrl.text = s.name;
                              _staffPhoneCtrl.text = s.phone ?? '';
                              _staffRole = s.role;
                              _staffRegCtrl.text = s.regNumber ?? '';
                            }),
                          ),
                          VeayosButton(
                            label: s.isActive ? 'Disable' : 'Enable',
                            size: VeayosButtonSize.sm,
                            variant: s.isActive
                                ? VeayosButtonVariant.critical
                                : VeayosButtonVariant.secondary,
                            onPressed: isOffline
                                ? null
                                : () => _toggleStaffActive(s),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
            AdminReportsPanel(clinics: _clinics),
            const SizedBox(height: VeayosSpace.s4),
            AdminAuditPanel(audits: _audits),
          ],
        ),
      ),
    );
  }
}
