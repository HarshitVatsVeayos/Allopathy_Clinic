// File: lib/features/lab/presentation/lab_result_entry_card.dart
// Purpose: Doctor/Nurse panel to upload PDF/JPEG/PNG lab reports and enter values with report bounds.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/lab_models.dart';
import 'lab_order_and_upload_panel.dart';

/// Allows Doctor or Nurse to attach a PDF/JPEG/PNG report and enter lab result values.
class LabResultEntryCard extends ConsumerStatefulWidget {
  /// Creates a [LabResultEntryCard].
  const LabResultEntryCard({
    super.key,
    required this.order,
    required this.isOffline,
    required this.isSubmitting,
    required this.onCancel,
    required this.onSubmit,
  });

  final LabOrderModel order;
  final bool isOffline;
  final bool isSubmitting;
  final VoidCallback onCancel;
  final Future<void> Function({
    required String valueText,
    double? valueNumeric,
    String? unit,
    String? referenceRange,
    double? referenceLow,
    double? referenceHigh,
    bool markCritical,
    SelectedLabFile? file,
  })
  onSubmit;

  @override
  ConsumerState<LabResultEntryCard> createState() => _LabResultEntryCardState();
}

class _LabResultEntryCardState extends ConsumerState<LabResultEntryCard> {
  final _valueTextCtrl = TextEditingController();
  final _numericCtrl = TextEditingController();
  final _unitCtrl = TextEditingController();
  final _rangeLabelCtrl = TextEditingController();
  final _refLowCtrl = TextEditingController();
  final _refHighCtrl = TextEditingController();

  bool _markCritical = false;
  SelectedLabFile? _selectedFile;
  String? _fileError;

  @override
  void dispose() {
    for (final c in [
      _valueTextCtrl,
      _numericCtrl,
      _unitCtrl,
      _rangeLabelCtrl,
      _refLowCtrl,
      _refHighCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickFile() async {
    final picker = ref.read(labFilePickerProvider);
    final file = await picker();
    if (!mounted || file == null) return;
    final mime = allowedLabMimeForFileName(file.fileName);
    if (mime == null) {
      setState(() {
        _selectedFile = null;
        _fileError =
            'Unsupported file "${file.fileName}". Select PDF, JPEG, or PNG only.';
      });
      return;
    }
    if (file.bytes.isEmpty || file.bytes.length > 10 * 1024 * 1024) {
      setState(() {
        _selectedFile = null;
        _fileError = 'File must be between 1 byte and 10 MB.';
      });
      return;
    }
    setState(() {
      _fileError = null;
      _selectedFile = SelectedLabFile(
        fileName: file.fileName,
        contentType: mime,
        bytes: file.bytes,
      );
    });
  }

  Future<void> _handleSubmit() async {
    final valueText = _valueTextCtrl.text.trim();
    if (valueText.isEmpty) {
      setState(() => _fileError = 'Enter result value text.');
      return;
    }
    final numVal = _numericCtrl.text.trim().isEmpty
        ? null
        : double.tryParse(_numericCtrl.text.trim());
    if (_numericCtrl.text.trim().isNotEmpty && numVal == null) {
      setState(() => _fileError = 'Numeric value must be a valid number.');
      return;
    }
    final low = _refLowCtrl.text.trim().isEmpty
        ? null
        : double.tryParse(_refLowCtrl.text.trim());
    final high = _refHighCtrl.text.trim().isEmpty
        ? null
        : double.tryParse(_refHighCtrl.text.trim());
    if ((_refLowCtrl.text.trim().isNotEmpty && low == null) ||
        (_refHighCtrl.text.trim().isNotEmpty && high == null)) {
      setState(() => _fileError = 'Reference bounds must be valid numbers.');
      return;
    }
    if (low != null && high != null && low > high) {
      setState(
        () => _fileError = 'Reference low cannot exceed reference high.',
      );
      return;
    }

    setState(() => _fileError = null);
    await widget.onSubmit(
      valueText: valueText,
      valueNumeric: numVal,
      unit: _unitCtrl.text.trim().isEmpty ? null : _unitCtrl.text.trim(),
      referenceRange: _rangeLabelCtrl.text.trim().isEmpty
          ? null
          : _rangeLabelCtrl.text.trim(),
      referenceLow: low,
      referenceHigh: high,
      markCritical: _markCritical,
      file: _selectedFile,
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewFlag = computePreviewLabFlag(
      valueNumeric: double.tryParse(_numericCtrl.text.trim()),
      referenceLow: double.tryParse(_refLowCtrl.text.trim()),
      referenceHigh: double.tryParse(_refHighCtrl.text.trim()),
      markCritical: _markCritical,
    );
    final flagTone = switch (previewFlag) {
      LabAbnormalFlag.critical => VeayosChipTone.critical,
      LabAbnormalFlag.low || LabAbnormalFlag.high => VeayosChipTone.warning,
      LabAbnormalFlag.normal => VeayosChipTone.success,
      LabAbnormalFlag.notSpecified => VeayosChipTone.neutral,
    };

    return VeayosSectionCard(
      title: 'Upload & record result — ${widget.order.testName}',
      trailing: VeayosButton(
        label: 'Close',
        size: VeayosButtonSize.sm,
        variant: VeayosButtonVariant.ghost,
        onPressed: widget.onCancel,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const VeayosAlertBanner(
            severity: VeayosAlertSeverity.info,
            title: 'Reference ranges are never invented',
            message:
                'Enter bounds exactly as printed on the lab report. Leaving bounds empty marks the flag as "Range not entered".',
          ),
          const SizedBox(height: VeayosSpace.s3),
          if (_fileError != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Check result entry or file',
              message: _fileError!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s3,
            children: [
              SizedBox(
                width: 200,
                child: VeayosField(
                  label: 'Result value (displayed)',
                  hint: 'e.g. 10.8 or Negative',
                  controller: _valueTextCtrl,
                ),
              ),
              SizedBox(
                width: 140,
                child: VeayosField(
                  label: 'Numeric (for trends)',
                  hint: 'e.g. 10.8',
                  isNumeric: true,
                  controller: _numericCtrl,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              SizedBox(
                width: 110,
                child: VeayosField(
                  label: 'Unit',
                  hint: 'g/dL, %, U/L',
                  controller: _unitCtrl,
                ),
              ),
              SizedBox(
                width: 180,
                child: VeayosField(
                  label: 'Report range label',
                  hint: 'e.g. 12.0 - 15.5 g/dL',
                  controller: _rangeLabelCtrl,
                ),
              ),
              SizedBox(
                width: 115,
                child: VeayosField(
                  label: 'Ref low',
                  isNumeric: true,
                  controller: _refLowCtrl,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              SizedBox(
                width: 115,
                child: VeayosField(
                  label: 'Ref high',
                  isNumeric: true,
                  controller: _refHighCtrl,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s3),
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Computed flag:',
                style: VeayosTypography.label.copyWith(
                  color: context.veayosColors.textSecondary,
                ),
              ),
              VeayosChip(label: previewFlag.label, tone: flagTone),
              FilterChip(
                label: const Text('Flag Critical'),
                selected: _markCritical,
                onSelected: (v) => setState(() => _markCritical = v),
              ),
              VeayosButton(
                label: 'Attach PDF / JPEG / PNG',
                size: VeayosButtonSize.sm,
                variant: VeayosButtonVariant.secondary,
                onPressed: widget.isOffline ? null : _pickFile,
              ),
              if (_selectedFile != null)
                VeayosChip(
                  label:
                      '${_selectedFile!.fileName} (${(_selectedFile!.bytes.length / 1024).ceil()} KB)',
                  tone: VeayosChipTone.brand,
                ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s4),
          VeayosButton(
            label: widget.isSubmitting
                ? 'Saving & uploading...'
                : 'Save Lab Result',
            onPressed: (widget.isOffline || widget.isSubmitting)
                ? null
                : _handleSubmit,
          ),
        ],
      ),
    );
  }
}
