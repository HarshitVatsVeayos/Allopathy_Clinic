// File: lib/features/admin/presentation/admin_screen.dart
// Purpose: S11 Admin Clinic Settings, Staff Management, and AuditLog viewer screen.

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

/// Admin clinic settings, staff directory, and audit log viewer (`S11`).
class AdminScreen extends ConsumerStatefulWidget {
  /// Creates an [AdminScreen].
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  bool _loading = true;
  String? _error;
  ClinicSettingsModel? _clinic;
  List<StaffModel> _staff = [];
  List<AuditLogModel> _audits = [];

  String _clinicName = '';
  String _consultFeeRupees = '500';
  String _staffName = '';
  String _staffEmail = '';
  String _staffRole = 'Nurse';
  String _auditOutcomeFilter = 'All';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(adminRepositoryProvider);
      final clinic = await repo.getClinicSettings();
      final staff = await repo.listStaff();
      final audits = await repo.listAuditLogs();
      if (mounted) {
        setState(() {
          _clinic = clinic;
          _clinicName = clinic.name;
          _consultFeeRupees = (clinic.defaultConsultFeePaise ~/ 100).toString();
          _staff = staff;
          _audits = audits;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveClinic() async {
    final rupees = int.tryParse(_consultFeeRupees.trim()) ?? 500;
    try {
      await ref
          .read(adminRepositoryProvider)
          .updateClinicSettings(
            name: _clinicName.trim().isEmpty ? 'VEAYOS Clinic' : _clinicName,
            defaultConsultFeePaise: rupees * 100,
          );
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _addStaff() async {
    if (_staffName.trim().isEmpty || _staffEmail.trim().isEmpty) return;
    try {
      await ref
          .read(adminRepositoryProvider)
          .createStaff(
            name: _staffName.trim(),
            email: _staffEmail.trim(),
            role: _staffRole,
          );
      _staffName = '';
      _staffEmail = '';
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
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
          title: 'Admin only',
          message: 'Only Admin users can manage staff or view the Audit Log.',
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: VeayosStateView(
        isLoading: _loading,
        isEmpty: _clinic == null && _error == null,
        connectionState: conn,
        errorMessage: _error,
        emptyTitle: 'No clinic settings',
        emptyMessage: 'Retry to load clinic settings and audit logs.',
        onRetry: _load,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VeayosSectionCard(
              title: 'Clinic Settings (Admin reads no clinical data)',
              child: Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s3,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 240,
                    child: VeayosField(
                      label: 'Clinic Name',
                      value: _clinicName,
                      onChanged: (v) => _clinicName = v,
                    ),
                  ),
                  SizedBox(
                    width: 160,
                    child: VeayosField(
                      label: 'Consult Fee (₹)',
                      value: _consultFeeRupees,
                      isNumeric: true,
                      onChanged: (v) => _consultFeeRupees = v,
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
            ),
            const SizedBox(height: VeayosSpace.s4),
            VeayosSectionCard(
              title: 'Staff (${_staff.length})',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: VeayosSpace.s3,
                    runSpacing: VeayosSpace.s3,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      SizedBox(
                        width: 180,
                        child: VeayosField(
                          label: 'Staff Name',
                          onChanged: (v) => _staffName = v,
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: VeayosField(
                          label: 'Email',
                          onChanged: (v) => _staffEmail = v,
                        ),
                      ),
                      DropdownButton<String>(
                        value: _staffRole,
                        items: [
                          for (final r in [
                            'Admin',
                            'Doctor',
                            'Receptionist',
                            'Nurse',
                            'Pharmacist',
                          ])
                            DropdownMenuItem(value: r, child: Text(r)),
                        ],
                        onChanged: (v) =>
                            setState(() => _staffRole = v ?? 'Nurse'),
                      ),
                      VeayosButton(label: 'Add Staff', onPressed: _addStaff),
                    ],
                  ),
                  const SizedBox(height: VeayosSpace.s3),
                  for (final s in _staff)
                    ListTile(
                      title: Text(
                        '${s.name} (${s.role})',
                        style: VeayosTypography.bodySmall.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        s.email,
                        style: VeayosTypography.caption.copyWith(
                          color: c.textSecondary,
                        ),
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
                        '${a.actorRole} · ${a.action} · ${a.resourceType}',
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
