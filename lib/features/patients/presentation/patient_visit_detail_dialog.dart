// File: lib/features/patients/presentation/patient_visit_detail_dialog.dart
// Purpose: Reusable dialog to inspect full visit details (history, exam, diagnosis, Rx) safely.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/veayos_colors.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../consultation/data/consultation_repository.dart';

/// Opens a dialog showing the non-private clinical bundle for [visitId] (and Doctor private note if authorized).
Future<void> showVisitDetailDialog(
  BuildContext context,
  WidgetRef ref, {
  required String visitId,
  required String headerLabel,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _VisitDetailDialog(
      ref: ref,
      visitId: visitId,
      headerLabel: headerLabel,
    ),
  );
}

class _VisitDetailDialog extends StatefulWidget {
  const _VisitDetailDialog({
    required this.ref,
    required this.visitId,
    required this.headerLabel,
  });

  final WidgetRef ref;
  final String visitId;
  final String headerLabel;

  @override
  State<_VisitDetailDialog> createState() => _VisitDetailDialogState();
}

class _VisitDetailDialogState extends State<_VisitDetailDialog> {
  Map<String, dynamic>? _bundle;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.ref
          .read(consultationRepositoryProvider)
          .getVisitBundle(widget.visitId);
      if (mounted) setState(() => _bundle = data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final b = _bundle;
    final visit = b?['visit'] as Map<String, dynamic>?;
    final diags = (b?['diagnoses'] as List<dynamic>? ?? []);
    final rxs = (b?['prescriptions'] as List<dynamic>? ?? []);
    final pnote = b?['privateNote'] as Map<String, dynamic>?;

    return AlertDialog(
      title: Text(widget.headerLabel, style: VeayosTypography.headingH4),
      content: SizedBox(
        width: 520,
        child: _error != null
            ? VeayosAlertBanner(
                severity: VeayosAlertSeverity.warning,
                title: 'Could not load visit details',
                message: _error!,
              )
            : b == null
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _kv(c, 'Complaint', visit?['chiefComplaint']),
                    _kv(c, 'History', visit?['historyNotes']),
                    _kv(c, 'Examination', visit?['examinationNotes']),
                    _kv(c, 'Advice', visit?['advice']),
                    _kv(c, 'Follow-up', visit?['followUpDate']),
                    if (diags.isNotEmpty) ...[
                      const SizedBox(height: VeayosSpace.s2),
                      Text('Diagnoses', style: VeayosTypography.label),
                      for (final d in diags)
                        Text(
                          '• ${(d as Map)['description'] ?? ''}${(d['icd10Code'] ?? '').toString().isNotEmpty ? ' [${d['icd10Code']}]' : ''}',
                          style: VeayosTypography.bodySmall,
                        ),
                    ],
                    if (rxs.isNotEmpty) ...[
                      const SizedBox(height: VeayosSpace.s2),
                      Text('Prescriptions', style: VeayosTypography.label),
                      for (final rx in rxs)
                        for (final it
                            in ((rx as Map)['items'] as List<dynamic>? ?? []))
                          Text(
                            '• ${(it as Map)['medicineName'] ?? ''} · ${it['dose'] ?? ''} · ${it['frequency'] ?? ''} (${it['durationDays'] ?? ''}d)',
                            style: VeayosTypography.bodySmall,
                          ),
                    ],
                    if (pnote != null &&
                        (pnote['noteText'] as String? ?? '')
                            .trim()
                            .isNotEmpty) ...[
                      const SizedBox(height: VeayosSpace.s3),
                      VeayosAlertBanner(
                        severity: VeayosAlertSeverity.warning,
                        title: 'Doctor Private Note (Never Printed)',
                        message: pnote['noteText'] as String,
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        VeayosButton(
          label: 'Close',
          variant: VeayosButtonVariant.secondary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _kv(VeayosColors c, String label, Object? val) {
    final text = (val ?? '').toString().trim();
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: VeayosSpace.s1),
      child: Text.rich(
        TextSpan(
          style: VeayosTypography.bodySmall.copyWith(color: c.textPrimary),
          children: [
            TextSpan(
              text: '$label: ',
              style: VeayosTypography.label.copyWith(color: c.textSecondary),
            ),
            TextSpan(text: text),
          ],
        ),
      ),
    );
  }
}
