// File: lib/features/admin/presentation/admin_screen.dart
// Purpose: Separated PlatformAdmin (all clinics) and Clinic Admin (own clinic only) management screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../data/admin_repository.dart';
import '../domain/admin_models.dart';
import '../domain/branch_models.dart';
import 'admin_audit_panel.dart';
import 'admin_branches_staff_panel.dart';
import 'admin_reports_panel.dart';

/// Admin workspace separated into VEAYOS [PlatformAdmin] vs single-clinic [ClinicRole.admin].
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
  List<BranchModel> _branches = [];
  List<StaffModel> _staff = [];
  List<AuditLogModel> _audits = [];

  final _clinicIdCtrl = TextEditingController();
  final _clinicNameCtrl = TextEditingController();
  final _timingsCtrl = TextEditingController();
  final _feeCtrl = TextEditingController(text: '500');
  final _gstRateCtrl = TextEditingController(text: '0');
  final _gstinCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _letterheadCtrl = TextEditingController();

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
      _timingsCtrl,
      _feeCtrl,
      _gstRateCtrl,
      _gstinCtrl,
      _addressCtrl,
      _phoneCtrl,
      _letterheadCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final session = ref.read(authControllerProvider).valueOrNull;
    setState(() {
      _loading = true;
      _loadError = null;
      if (session?.role == ClinicRole.admin && session!.clinicId.isNotEmpty) {
        _clinicIdCtrl.text = session.clinicId;
      } else if (_clinicIdCtrl.text.isEmpty) {
        _clinicIdCtrl.text = 'clinic-a';
      }
    });
    try {
      final repo = ref.read(adminRepositoryProvider);
      final clinics = await repo.listAllClinics();
      final branches = await repo.listClinicBranches();
      final staff = await repo.listStaff();
      final audits = await repo.listAuditLogs();
      if (!mounted) return;
      setState(() {
        _clinics = clinics;
        _branches = branches;
        _staff = staff;
        _audits = audits;
        if (session?.role == ClinicRole.admin && clinics.isNotEmpty) {
          _prefillClinic(clinics.first);
        }
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _prefillClinic(ClinicSettingsModel cl) {
    _clinicIdCtrl.text = cl.clinicId;
    _clinicNameCtrl.text = cl.name;
    _timingsCtrl.text = cl.opdTimings ?? '';
    _feeCtrl.text = '${cl.defaultConsultFeePaise ~/ 100}';
    _gstRateCtrl.text = '${cl.gstRatePct}';
    _gstinCtrl.text = cl.gstin ?? '';
    _addressCtrl.text = cl.address ?? '';
    _phoneCtrl.text = cl.phone ?? '';
    _letterheadCtrl.text = cl.letterheadText ?? '';
  }

  Future<void> _saveClinic(ClinicRole role, String ownClinicId) async {
    final clinicId = role == ClinicRole.platformAdmin
        ? _clinicIdCtrl.text.trim()
        : ownClinicId;
    if (clinicId.isEmpty || _clinicNameCtrl.text.trim().isEmpty) {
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
            clinicId: clinicId,
            name: _clinicNameCtrl.text.trim(),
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

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectivityProvider);
    final session = ref.watch(authControllerProvider).valueOrNull;
    final role = session?.role;
    if (role == null ||
        (role != ClinicRole.platformAdmin && role != ClinicRole.admin)) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Admin access only',
          message:
              'Only PlatformAdmin or Clinic Admin accounts can open Admin settings.',
        ),
      );
    }

    final isPlatformAdmin = role == ClinicRole.platformAdmin;
    final ownClinicId = session?.clinicId ?? '';
    final isOffline = conn == VeayosConnectionState.offline;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: VeayosStateView(
        isLoading: _loading,
        isEmpty: false,
        connectionState: conn,
        errorMessage: _loadError,
        emptyTitle: 'Nothing loaded',
        emptyMessage: 'Retry to load admin workspace.',
        onRetry: _load,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VeayosAlertBanner(
              severity: isPlatformAdmin
                  ? VeayosAlertSeverity.info
                  : VeayosAlertSeverity.success,
              title: isPlatformAdmin
                  ? 'VEAYOS Platform Admin (Cross-Clinic · Zero Patient Data)'
                  : 'Clinic Admin · $ownClinicId (Own Clinic Only · Zero Clinical Data)',
              message: isPlatformAdmin
                  ? 'Manages clinics, branches, staff accounts, aggregate totals, and PITR backups across clinics.'
                  : 'Scoped strictly to $ownClinicId branches, staff, audit logs, and non-clinical totals.',
            ),
            const SizedBox(height: VeayosSpace.s3),
            if (_actionError != null) ...[
              VeayosAlertBanner(
                severity: VeayosAlertSeverity.critical,
                title: 'Action failed',
                message: _actionError!,
              ),
              const SizedBox(height: VeayosSpace.s3),
            ],
            VeayosSectionCard(
              title: isPlatformAdmin
                  ? 'Clinics (${_clinics.length}) — Onboard & Settings'
                  : 'Own Clinic Settings ($ownClinicId)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s2,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      SizedBox(
                        width: 130,
                        child: VeayosField(
                          label: 'Clinic ID',
                          controller: _clinicIdCtrl,
                          state: isPlatformAdmin
                              ? VeayosFieldState.normal
                              : VeayosFieldState.readonly,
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
                        width: 200,
                        child: VeayosField(
                          label: 'OPD Timings',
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
                        width: 160,
                        child: VeayosField(
                          label: 'GSTIN (Optional)',
                          controller: _gstinCtrl,
                        ),
                      ),
                      SizedBox(
                        width: 190,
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
                        width: 200,
                        child: VeayosField(
                          label: 'Letterhead Note',
                          controller: _letterheadCtrl,
                        ),
                      ),
                      VeayosButton(
                        label: 'Save Clinic',
                        onPressed: isOffline
                            ? null
                            : () => _saveClinic(role, ownClinicId),
                      ),
                    ],
                  ),
                  if (isPlatformAdmin) ...[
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
                            onPressed: () => setState(() => _prefillClinic(cl)),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: VeayosSpace.s4),
            AdminBranchesStaffPanel(
              isPlatformAdmin: isPlatformAdmin,
              ownClinicId: ownClinicId,
              branches: _branches,
              staff: _staff,
              isOffline: isOffline,
              onSaveBranch:
                  ({
                    id,
                    required clinicId,
                    required name,
                    required code,
                    address,
                    phone,
                    opdTimings,
                  }) async {
                    try {
                      await ref
                          .read(adminRepositoryProvider)
                          .saveBranch(
                            id: id,
                            clinicId: clinicId,
                            name: name,
                            code: code,
                            address: address,
                            phone: phone,
                            opdTimings: opdTimings,
                          );
                      ref.invalidate(myBranchesProvider);
                      await _load();
                    } catch (e) {
                      if (mounted) setState(() => _actionError = e.toString());
                    }
                  },
              onSaveStaff:
                  ({
                    staffId,
                    required clinicId,
                    required name,
                    required email,
                    required phone,
                    required role,
                    required regNumber,
                    required password,
                    required assignedBranchIds,
                  }) async {
                    try {
                      final repo = ref.read(adminRepositoryProvider);
                      if (staffId != null) {
                        await repo.updateStaff(
                          staffId: staffId,
                          clinicId: clinicId,
                          name: name,
                          phone: phone,
                          role: role,
                          regNumber: regNumber,
                          assignedBranchIds: assignedBranchIds,
                        );
                      } else {
                        await repo.createStaff(
                          clinicId: clinicId,
                          name: name,
                          email: email,
                          phone: phone,
                          role: role,
                          regNumber: regNumber,
                          tempPassword: password,
                          assignedBranchIds: assignedBranchIds,
                        );
                      }
                      await _load();
                    } catch (e) {
                      if (mounted) setState(() => _actionError = e.toString());
                    }
                  },
              onToggleStaffActive: (s) async {
                try {
                  await ref
                      .read(adminRepositoryProvider)
                      .updateStaff(staffId: s.id, isActive: !s.isActive);
                  await _load();
                } catch (e) {
                  if (mounted) setState(() => _actionError = e.toString());
                }
              },
            ),
            const SizedBox(height: VeayosSpace.s4),
            AdminReportsPanel(
              clinics: _clinics,
              branches: _branches,
              isPlatformAdmin: isPlatformAdmin,
              isDoctorView: false,
            ),
            const SizedBox(height: VeayosSpace.s4),
            AdminAuditPanel(audits: _audits),
          ],
        ),
      ),
    );
  }
}
