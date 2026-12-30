// File: lib/features/admin/presentation/admin_reports_panel.dart
// Purpose: Zero-PII visits/revenue/dues analytics by date and branch (Doctor-only diagnoses) + PlatformAdmin PITR.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../billing/domain/billing_models.dart';
import '../data/admin_repository.dart';
import '../domain/admin_models.dart';
import '../domain/branch_models.dart';

/// Displays server-computed analytics (visits, revenue, dues, Doctor-only diagnoses) with zero patient identity.
class AdminReportsPanel extends ConsumerStatefulWidget {
  /// Creates an [AdminReportsPanel].
  const AdminReportsPanel({
    super.key,
    required this.clinics,
    this.branches = const [],
    this.isPlatformAdmin = false,
    this.isDoctorView = false,
  });

  final List<ClinicSettingsModel> clinics;
  final List<BranchModel> branches;
  final bool isPlatformAdmin;
  final bool isDoctorView;

  @override
  ConsumerState<AdminReportsPanel> createState() => _AdminReportsPanelState();
}

class _AdminReportsPanelState extends ConsumerState<AdminReportsPanel> {
  final _fromCtrl = TextEditingController();
  final _toCtrl = TextEditingController();
  String _selectedClinicId = '';
  String _selectedBranchId = '';
  bool _loading = true;
  String? _error;
  ClinicReportModel? _report;
  BackupStatusModel? _backup;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(adminRepositoryProvider);
      final reportFuture = repo.getClinicReports(
        clinicId: (widget.isPlatformAdmin && _selectedClinicId.isNotEmpty)
            ? _selectedClinicId
            : null,
        branchId: _selectedBranchId.isEmpty ? null : _selectedBranchId,
        fromDate: _fromCtrl.text.trim().isEmpty ? null : _fromCtrl.text.trim(),
        toDate: _toCtrl.text.trim().isEmpty ? null : _toCtrl.text.trim(),
      );
      if (widget.isPlatformAdmin) {
        final results = await Future.wait([
          reportFuture,
          repo.getBackupStatus(),
        ]);
        if (!mounted) return;
        setState(() {
          _report = results[0] as ClinicReportModel;
          _backup = results[1] as BackupStatusModel;
          _loading = false;
        });
      } else {
        final r = await reportFuture;
        if (!mounted) return;
        setState(() {
          _report = r;
          _backup = null;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final conn = ref.watch(connectivityProvider);
    final r = _report;
    final b = _backup;
    final filteredBranches = widget.branches
        .where(
          (br) =>
              !widget.isPlatformAdmin ||
              _selectedClinicId.isEmpty ||
              br.clinicId == _selectedClinicId,
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VeayosSectionCard(
          title: widget.isDoctorView
              ? 'CLINICAL & REVENUE ANALYTICS (NO PATIENT IDENTITY)'
              : 'REVENUE & VISIT ANALYTICS (NO PII / NO DIAGNOSES)',
          trailing: VeayosButton(
            label: 'Refresh',
            variant: VeayosButtonVariant.secondary,
            size: VeayosButtonSize.sm,
            onPressed: _loading ? null : _load,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  if (widget.isPlatformAdmin)
                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: _selectedClinicId,
                        decoration: const InputDecoration(labelText: 'Clinic'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('All Clinics'),
                          ),
                          for (final cl in widget.clinics)
                            DropdownMenuItem(
                              value: cl.clinicId,
                              child: Text(
                                cl.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _selectedClinicId = v ?? '';
                            _selectedBranchId = '';
                          });
                          _load();
                        },
                      ),
                    ),
                  if (filteredBranches.isNotEmpty)
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value:
                            filteredBranches.any(
                              (br) => br.id == _selectedBranchId,
                            )
                            ? _selectedBranchId
                            : '',
                        decoration: const InputDecoration(labelText: 'Branch'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('All Assigned Branches'),
                          ),
                          for (final br in filteredBranches)
                            DropdownMenuItem(
                              value: br.id,
                              child: Text(
                                '${br.name} (${br.code})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          setState(() => _selectedBranchId = v ?? '');
                          _load();
                        },
                      ),
                    ),
                  SizedBox(
                    width: 140,
                    child: VeayosField(
                      label: 'From (IST)',
                      hint: 'YYYY-MM-DD',
                      isNumeric: true,
                      controller: _fromCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: VeayosField(
                      label: 'To (IST)',
                      hint: 'YYYY-MM-DD',
                      isNumeric: true,
                      controller: _toCtrl,
                    ),
                  ),
                  VeayosButton(
                    label: 'Apply Filter',
                    size: VeayosButtonSize.sm,
                    onPressed: _loading ? null : _load,
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              VeayosStateView(
                isLoading: _loading && r == null,
                isEmpty: r == null && _error == null && !_loading,
                connectionState: conn,
                errorMessage: _error,
                emptyTitle: 'No analytics yet',
                emptyMessage: 'Tap Refresh to load aggregate totals.',
                onRetry: _load,
                child: r == null
                    ? const SizedBox.shrink()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: VeayosSpace.s2,
                            runSpacing: VeayosSpace.s2,
                            children: [
                              VeayosChip(
                                label:
                                    'Visits: ${r.visitsTotal} (${r.visitsSigned} Signed)',
                                tone: VeayosChipTone.brand,
                              ),
                              VeayosChip(
                                label:
                                    'Queue: ${r.queueTotal} (${r.queueDone} Done)',
                                tone: VeayosChipTone.neutral,
                              ),
                              VeayosChip(
                                label: 'Billed: ${formatPaise(r.billedPaise)}',
                                tone: VeayosChipTone.accent,
                              ),
                              VeayosChip(
                                label:
                                    'Collected: ${formatPaise(r.collectedPaise)} · Net: ${formatPaise(r.netCollectedPaise)}',
                                tone: VeayosChipTone.success,
                              ),
                              VeayosChip(
                                label:
                                    'Cash: ${formatPaise(r.cashCollectedPaise)} · UPI: ${formatPaise(r.upiCollectedPaise)}',
                                tone: VeayosChipTone.neutral,
                              ),
                              VeayosChip(
                                label:
                                    'Refunds: ${formatPaise(r.refundedPaise)} · Due: ${formatPaise(r.duePaise)}',
                                tone: r.duePaise > 0
                                    ? VeayosChipTone.warning
                                    : VeayosChipTone.neutral,
                              ),
                            ],
                          ),
                          if (r.byBranch.isNotEmpty) ...[
                            const SizedBox(height: VeayosSpace.s3),
                            Text(
                              'By Branch',
                              style: VeayosTypography.labelAllcaps.copyWith(
                                color: c.textAccent,
                              ),
                            ),
                            const SizedBox(height: VeayosSpace.s1),
                            for (final row in r.byBranch)
                              Text(
                                '${row.branchName} (${row.branchId}) — Visits ${row.visitsTotal}, Billed ${formatPaise(row.billedPaise)}, Collected ${formatPaise(row.collectedPaise)}, Due ${formatPaise(row.duePaise)}',
                                style: VeayosTypography.bodySmall.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                          ],
                          if (r.byDate.isNotEmpty) ...[
                            const SizedBox(height: VeayosSpace.s3),
                            Text(
                              'By Date (IST)',
                              style: VeayosTypography.labelAllcaps.copyWith(
                                color: c.textAccent,
                              ),
                            ),
                            const SizedBox(height: VeayosSpace.s1),
                            for (final d in r.byDate.take(10))
                              Text(
                                '${d.date} — Visits ${d.visitsTotal} (${d.visitsSigned} signed), Revenue ${formatPaise(d.collectedPaise)}, Due ${formatPaise(d.duePaise)}',
                                style: VeayosTypography.bodySmall.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                          ],
                          if (widget.isDoctorView) ...[
                            const SizedBox(height: VeayosSpace.s3),
                            Text(
                              'Common Diagnoses (Doctor Only · No Patient Identity)',
                              style: VeayosTypography.labelAllcaps.copyWith(
                                color: c.textAccent,
                              ),
                            ),
                            const SizedBox(height: VeayosSpace.s1),
                            if (r.commonDiagnoses.isEmpty)
                              Text(
                                'No non-superseded diagnoses in the selected branch/date range.',
                                style: VeayosTypography.bodySmall.copyWith(
                                  color: c.textTertiary,
                                ),
                              )
                            else
                              for (final diag in r.commonDiagnoses)
                                Text(
                                  '${diag.icd10Code != null ? '[${diag.icd10Code}] ' : ''}${diag.description} · ${diag.branchName} — ${diag.count} visit(s)',
                                  style: VeayosTypography.bodySmall.copyWith(
                                    color: c.textPrimary,
                                  ),
                                ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
        if (widget.isPlatformAdmin) ...[
          const SizedBox(height: VeayosSpace.s4),
          VeayosSectionCard(
            title: 'BACKUPS & ENCRYPTION STATUS (PLATFORM ADMIN)',
            trailing: b == null
                ? null
                : VeayosChip(
                    label: b.allPitrEnabled
                        ? 'PITR Active (${b.pitrEnabledCount}/${b.pitrTotalChecked})'
                        : 'PITR Partial (${b.pitrEnabledCount}/${b.pitrTotalChecked})',
                    tone: b.allPitrEnabled
                        ? VeayosChipTone.success
                        : VeayosChipTone.warning,
                  ),
            child: b == null
                ? Text(
                    _error ?? 'Checking continuous backups...',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  )
                : Text(
                    'DynamoDB PITR: ${b.pitrEnabledCount}/${b.pitrTotalChecked} tables ENABLED · S3 Encryption: AES-256 + BlockPublicAccess ON · S3 Versioning: ${b.s3ObjectVersioningEnabled ? 'Enabled' : 'Disabled'} · AWS Backup Vault: ${b.awsBackupVaultConfigured ? 'Enabled' : 'Disabled'}.',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}
