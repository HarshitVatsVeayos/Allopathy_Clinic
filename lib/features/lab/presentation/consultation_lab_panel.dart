// File: lib/features/lab/presentation/consultation_lab_panel.dart
// Purpose: Embedded Consultation panel allowing Doctor to order lab tests and inspect linked results.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../data/lab_repository.dart';
import '../domain/lab_models.dart';
import 'lab_screen.dart';

/// Embedded section in Consultation's Assessment tab for ordering lab tests and linking to trends.
class ConsultationLabPanel extends ConsumerStatefulWidget {
  /// Creates a [ConsultationLabPanel].
  const ConsultationLabPanel({
    super.key,
    required this.patientId,
    required this.isOffline,
    this.visitId,
  });

  final String patientId;
  final String? visitId;
  final bool isOffline;

  @override
  ConsumerState<ConsultationLabPanel> createState() =>
      _ConsultationLabPanelState();
}

class _ConsultationLabPanelState extends ConsumerState<ConsultationLabPanel> {
  final _testCtrl = TextEditingController();
  String _priority = 'Routine';
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _testCtrl.dispose();
    super.dispose();
  }

  Future<void> _orderTest() async {
    final name = _testCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a test name before ordering.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(labRepositoryProvider)
          .createOrder(
            patientId: widget.patientId,
            visitId: widget.visitId,
            testName: name,
            priority: _priority,
          );
      _testCtrl.clear();
      ref.invalidate(labOrdersProvider(widget.patientId));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _openLabScreen(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/lab?patientId=${Uri.encodeComponent(widget.patientId)}');
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              Scaffold(body: LabScreen(initialPatientId: widget.patientId)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    final isDoctor = role == ClinicRole.doctor;
    final orders =
        ref.watch(labOrdersProvider(widget.patientId)).valueOrNull ??
        const <LabOrderModel>[];
    final results =
        ref.watch(labResultsProvider(widget.patientId)).valueOrNull ??
        const <LabResultModel>[];

    return VeayosSectionCard(
      title: 'Lab investigations & results',
      trailing: VeayosButton(
        label: 'Open Lab & Trends',
        size: VeayosButtonSize.sm,
        variant: VeayosButtonVariant.secondary,
        onPressed: () => _openLabScreen(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_error != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.warning,
              title: 'Lab order notice',
              message: _error!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (isDoctor)
            Wrap(
              spacing: VeayosSpace.s3,
              runSpacing: VeayosSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 240,
                  child: VeayosField(
                    label: 'Order lab test',
                    hint: 'e.g. CBC, HbA1c, KFT',
                    controller: _testCtrl,
                    onSubmitted: (_) => _orderTest(),
                  ),
                ),
                SizedBox(
                  width: 168,
                  child: DropdownButtonFormField<String>(
                    value: _priority,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Priority'),
                    items: const [
                      DropdownMenuItem(
                        value: 'Routine',
                        child: Text('Routine'),
                      ),
                      DropdownMenuItem(value: 'Urgent', child: Text('Urgent')),
                    ],
                    onChanged: (v) =>
                        setState(() => _priority = v ?? 'Routine'),
                  ),
                ),
                VeayosButton(
                  label: _submitting ? 'Ordering...' : 'Order Lab Test',
                  size: VeayosButtonSize.md,
                  onPressed: (widget.isOffline || _submitting)
                      ? null
                      : _orderTest,
                ),
              ],
            ),
          if (orders.isNotEmpty) ...[
            const SizedBox(height: VeayosSpace.s3),
            Text(
              'Ordered tests (${orders.length})',
              style: VeayosTypography.label.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: VeayosSpace.s2),
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              children: orders
                  .map(
                    (o) => VeayosChip(
                      label: '${o.testName} · ${o.status.label}',
                      tone: o.status == LabOrderStatus.completed
                          ? VeayosChipTone.success
                          : VeayosChipTone.brand,
                    ),
                  )
                  .toList(),
            ),
          ],
          if (results.isNotEmpty) ...[
            const SizedBox(height: VeayosSpace.s3),
            Text(
              'Recent lab results (${results.length})',
              style: VeayosTypography.label.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: VeayosSpace.s2),
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              children: results.reversed.take(4).map((r) {
                final tone = switch (r.abnormalFlag) {
                  LabAbnormalFlag.critical => VeayosChipTone.critical,
                  LabAbnormalFlag.low ||
                  LabAbnormalFlag.high => VeayosChipTone.warning,
                  LabAbnormalFlag.normal => VeayosChipTone.success,
                  LabAbnormalFlag.notSpecified => VeayosChipTone.neutral,
                };
                return VeayosChip(
                  label:
                      '${r.testName}: ${r.valueText}${r.unit ?? ''} (${r.abnormalFlag.label})',
                  tone: tone,
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}
