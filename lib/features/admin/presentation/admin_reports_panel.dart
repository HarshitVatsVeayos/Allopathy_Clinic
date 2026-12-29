// File: lib/features/admin/presentation/admin_reports_panel.dart
// Purpose: Zero-PII Clinic Reports (revenue in integer paise, visits, queue) and live PITR Backup card.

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

/// Displays server-computed revenue/visit reports and live DynamoDB PITR backup verification.
class AdminReportsPanel extends ConsumerStatefulWidget {
  /// Creates an [AdminReportsPanel] using loaded [clinics] for optional filtering.
  const AdminReportsPanel({super.key, required this.clinics});

  final List<ClinicSettingsModel> clinics;

  @override
  ConsumerState<AdminReportsPanel> createState() => _AdminReportsPanelState();
}

class _AdminReportsPanelState extends ConsumerState<AdminReportsPanel> {
  final _fromCtrl = TextEditingController();
  final _toCtrl = TextEditingController();
  String _selectedClinicId = '';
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
      final results = await Future.wait([
        repo.getClinicReports(
          clinicId: _selectedClinicId.isEmpty ? null : _selectedClinicId,
          fromDate: _fromCtrl.text.trim().isEmpty
              ? null
              : _fromCtrl.text.trim(),
          toDate: _toCtrl.text.trim().isEmpty ? null : _toCtrl.text.trim(),
        ),
        repo.getBackupStatus(),
      ]);
      if (!mounted) return;
      setState(() {
        _report = results[0] as ClinicReportModel;
        _backup = results[1] as BackupStatusModel;
        _loading = false;
      });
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VeayosSectionCard(
          title: 'REVENUE & VISIT REPORTS (NO PII/PHI)',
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
                  SizedBox(
                    width: 190,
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
                        setState(() => _selectedClinicId = v ?? '');
                        _load();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 145,
                    child: VeayosField(
                      label: 'From (IST)',
                      hint: 'YYYY-MM-DD',
                      isNumeric: true,
                      controller: _fromCtrl,
                    ),
                  ),
                  SizedBox(
                    width: 145,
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
                emptyTitle: 'No report metrics',
                emptyMessage: 'Tap Refresh to load aggregate clinic totals.',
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
                                    'Collected: ${formatPaise(r.collectedPaise)}',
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
                          if (r.byClinic.isNotEmpty) ...[
                            const SizedBox(height: VeayosSpace.s3),
                            for (final row in r.byClinic)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: VeayosSpace.s1,
                                ),
                                child: Text(
                                  '${row.clinicName} (${row.clinicId}) — Visits ${row.visitsTotal}, Queue ${row.queueTotal}, Bills ${row.billsCount}, Collected ${formatPaise(row.collectedPaise)} / Billed ${formatPaise(row.billedPaise)}',
                                  style: VeayosTypography.bodySmall.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'BACKUPS & ENCRYPTION STATUS (AP-SOUTH-1)',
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
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DynamoDB Point-in-Time Recovery (35-day continuous backup): ${b.pitrEnabledCount}/${b.pitrTotalChecked} tables ENABLED · Encryption at rest: AWS-owned AES-256.',
                      style: VeayosTypography.bodyDefault.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: VeayosSpace.s1),
                    Text(
                      'Lab S3 bucket: AES-256 + BlockPublicAccess ON · S3 Versioning: ${b.s3ObjectVersioningEnabled ? 'Enabled' : 'Disabled'} · AWS Backup Vault: ${b.awsBackupVaultConfigured ? 'Enabled' : 'Disabled'} (paid extras require approval).',
                      style: VeayosTypography.bodySmall.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
