// File: lib/features/lab/presentation/lab_order_and_upload_panel.dart
// Purpose: Lab order creation & result entry panel (Doctor) and lab order status + requisition slip copy queue (Receptionist).

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/domain/auth_models.dart';
import '../domain/lab_models.dart';

/// Injectable file picker callback so widget tests can supply PDF/JPEG/PNG bytes without OS dialogs.
final labFilePickerProvider = Provider<Future<SelectedLabFile?> Function()>(
  (ref) => () async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return null;
    final file = picked.files.first;
    final bytes = file.bytes ?? Uint8List(0);
    final mime =
        allowedLabMimeForFileName(file.name) ?? 'application/octet-stream';
    return SelectedLabFile(
      fileName: file.name,
      contentType: mime,
      bytes: bytes,
    );
  },
);

/// Doctor-only form for ordering a new laboratory or radiology test.
class LabOrderFormSection extends StatefulWidget {
  /// Creates a [LabOrderFormSection].
  const LabOrderFormSection({
    super.key,
    required this.isOffline,
    required this.isSubmitting,
    required this.onCreateOrder,
  });

  final bool isOffline;
  final bool isSubmitting;
  final Future<void> Function({
    required String testName,
    required String category,
    required String priority,
    String? notes,
  })
  onCreateOrder;

  @override
  State<LabOrderFormSection> createState() => _LabOrderFormSectionState();
}

class _LabOrderFormSectionState extends State<LabOrderFormSection> {
  final _testCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _category = 'Pathology';
  String _priority = 'Routine';
  String? _validationError;

  @override
  void dispose() {
    _testCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _testCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _validationError = 'Enter a test name (e.g. CBC, HbA1c).');
      return;
    }
    setState(() => _validationError = null);
    await widget.onCreateOrder(
      testName: name,
      category: _category,
      priority: _priority,
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
    );
    if (!mounted) return;
    _testCtrl.clear();
    _notesCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    return VeayosSectionCard(
      title: 'Order lab test (Doctor)',
      state: widget.isOffline
          ? VeayosSectionState.offlineDisabled
          : VeayosSectionState.normal,
      offlineReason: 'Ordering lab tests requires an active clinic connection.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_validationError != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.warning,
              title: 'Check test order details',
              message: _validationError!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s3,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: 240,
                child: VeayosField(
                  label: 'Test name',
                  hint: 'e.g. CBC, HbA1c, Lipid Profile',
                  controller: _testCtrl,
                ),
              ),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<String>(
                  value: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: const [
                    DropdownMenuItem(
                      value: 'Pathology',
                      child: Text('Pathology'),
                    ),
                    DropdownMenuItem(
                      value: 'Radiology',
                      child: Text('Radiology'),
                    ),
                    DropdownMenuItem(value: 'Other', child: Text('Other')),
                  ],
                  onChanged: (v) =>
                      setState(() => _category = v ?? 'Pathology'),
                ),
              ),
              SizedBox(
                width: 168,
                child: DropdownButtonFormField<String>(
                  value: _priority,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Priority'),
                  items: const [
                    DropdownMenuItem(value: 'Routine', child: Text('Routine')),
                    DropdownMenuItem(value: 'Urgent', child: Text('Urgent')),
                  ],
                  onChanged: (v) => setState(() => _priority = v ?? 'Routine'),
                ),
              ),
              SizedBox(
                width: 240,
                child: VeayosField(
                  label: 'Clinical notes (optional)',
                  hint: 'Fasting / specimen instructions',
                  controller: _notesCtrl,
                ),
              ),
              VeayosButton(
                label: widget.isSubmitting ? 'Ordering...' : 'Order Test',
                onPressed: (widget.isOffline || widget.isSubmitting)
                    ? null
                    : _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Lists clinic or patient lab orders with role-scoped actions.
class LabOrdersQueueSection extends StatelessWidget {
  /// Creates a [LabOrdersQueueSection].
  const LabOrdersQueueSection({
    super.key,
    required this.orders,
    required this.role,
    required this.selectedOrderId,
    required this.isOffline,
    required this.onMarkSampleCollected,
    required this.onSelectForResult,
    this.onPrintOrderCopy,
  });

  final List<LabOrderModel> orders;
  final ClinicRole role;
  final String? selectedOrderId;
  final bool isOffline;
  final ValueChanged<LabOrderModel> onMarkSampleCollected;
  final ValueChanged<LabOrderModel> onSelectForResult;
  final VoidCallback? onPrintOrderCopy;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final canEdit = role == ClinicRole.doctor;

    return VeayosSectionCard(
      title: 'Lab orders (${orders.length})',
      trailing: onPrintOrderCopy == null
          ? null
          : VeayosButton(
              label: 'Print Order Slip Copy',
              size: VeayosButtonSize.sm,
              variant: VeayosButtonVariant.secondary,
              onPressed: onPrintOrderCopy,
            ),
      state: orders.isEmpty
          ? VeayosSectionState.empty
          : VeayosSectionState.normal,
      emptyMessage: 'No lab tests ordered for this selection yet.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: orders.map((order) {
          final isSelected = order.id == selectedOrderId;
          final statusTone = switch (order.status) {
            LabOrderStatus.completed => VeayosChipTone.success,
            LabOrderStatus.sampleCollected => VeayosChipTone.brand,
            LabOrderStatus.cancelled => VeayosChipTone.critical,
            LabOrderStatus.ordered => VeayosChipTone.neutral,
          };
          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
            padding: const EdgeInsets.all(VeayosSpace.s3),
            decoration: BoxDecoration(
              color: isSelected ? c.surfaceBrandSubtle : c.surfaceSunken,
              borderRadius: BorderRadius.circular(VeayosRadius.md),
              border: Border.all(
                color: isSelected ? c.borderFocus : c.borderDefault,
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
                    Text(
                      order.testName,
                      style: VeayosTypography.headingH4.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: VeayosSpace.s1),
                    Wrap(
                      spacing: VeayosSpace.s2,
                      runSpacing: VeayosSpace.s1,
                      children: [
                        VeayosChip(label: order.status.label, tone: statusTone),
                        VeayosChip(
                          label: order.category,
                          tone: VeayosChipTone.neutral,
                        ),
                        if (order.priority == 'Urgent')
                          const VeayosChip(
                            label: 'Urgent',
                            tone: VeayosChipTone.warning,
                          ),
                      ],
                    ),
                    // Why: Receptionist only views operational order status, never clinical notes.
                    if (canEdit &&
                        order.notes != null &&
                        order.notes!.trim().isNotEmpty) ...[
                      const SizedBox(height: VeayosSpace.s1),
                      Text(
                        order.notes!,
                        style: VeayosTypography.bodySmall.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
                if (canEdit && order.status != LabOrderStatus.cancelled)
                  Wrap(
                    spacing: VeayosSpace.s2,
                    runSpacing: VeayosSpace.s2,
                    children: [
                      if (order.status == LabOrderStatus.ordered)
                        VeayosButton(
                          label: 'Sample Collected',
                          size: VeayosButtonSize.sm,
                          variant: VeayosButtonVariant.secondary,
                          onPressed: isOffline
                              ? null
                              : () => onMarkSampleCollected(order),
                        ),
                      VeayosButton(
                        label: isSelected
                            ? 'Editing Result'
                            : 'Upload / Enter Result',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.primary,
                        onPressed: isOffline
                            ? null
                            : () => onSelectForResult(order),
                      ),
                    ],
                  ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}
