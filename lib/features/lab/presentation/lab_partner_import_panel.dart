// File: lib/features/lab/presentation/lab_partner_import_panel.dart
// Purpose: Replaceable TEST CSV/JSON lab partner importer and unmatched hold review queue for Doctor/Nurse.

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/lab_models.dart';
import '../domain/lab_partner_models.dart';

/// Injectable file picker for CSV/JSON partner import files so tests supply data without OS dialogs.
final labPartnerFilePickerProvider =
    Provider<Future<SelectedPartnerImportFile?> Function()>(
      (ref) => () async {
        final picked = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['csv', 'json'],
          withData: true,
        );
        if (picked == null || picked.files.isEmpty) return null;
        final file = picked.files.first;
        final fmt = partnerImportFormatForFileName(file.name);
        if (fmt == null) return null;
        return SelectedPartnerImportFile(
          fileName: file.name,
          format: fmt,
          rawText: decodePartnerImportBytes(file.bytes ?? Uint8List(0)),
        );
      },
    );

/// Clinician UI for importing TEST CSV/JSON partner results and reviewing held rows.
class LabPartnerImportPanel extends ConsumerStatefulWidget {
  /// Creates a [LabPartnerImportPanel].
  const LabPartnerImportPanel({
    super.key,
    required this.imports,
    required this.openOrders,
    required this.sampleUhid,
    required this.isOffline,
    required this.isSubmitting,
    required this.onImport,
    required this.onResolveHeld,
    required this.onRejectHeld,
  });

  final List<LabImportRowModel> imports;
  final List<LabOrderModel> openOrders;
  final String? sampleUhid;
  final bool isOffline;
  final bool isSubmitting;
  final Future<void> Function({
    required LabPartnerImportFormat format,
    required String rawPayload,
    required String partnerCode,
  })
  onImport;
  final Future<void> Function(String importId, String labOrderId) onResolveHeld;
  final Future<void> Function(String importId, String reason) onRejectHeld;

  @override
  ConsumerState<LabPartnerImportPanel> createState() =>
      _LabPartnerImportPanelState();
}

class _LabPartnerImportPanelState extends ConsumerState<LabPartnerImportPanel> {
  LabPartnerImportFormat _format = LabPartnerImportFormat.testCsvV1;
  final _partnerCtrl = TextEditingController(text: 'TEST_LAB_PARTNER');
  final _payloadCtrl = TextEditingController();
  final Map<String, String> _selectedOrderByImport = {};
  String? _localError;

  @override
  void dispose() {
    _partnerCtrl.dispose();
    _payloadCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    setState(() => _localError = null);
    try {
      final picked = await ref.read(labPartnerFilePickerProvider)();
      if (picked == null) return;
      setState(() {
        _format = picked.format;
        _payloadCtrl.text = picked.rawText;
      });
    } catch (e) {
      setState(() => _localError = e.toString());
    }
  }

  void _loadSample(LabPartnerImportFormat fmt) {
    final openId = widget.openOrders.isNotEmpty
        ? widget.openOrders.first.id
        : null;
    setState(() {
      _format = fmt;
      _localError = null;
      _payloadCtrl.text = fmt == LabPartnerImportFormat.testCsvV1
          ? buildFakeTestPartnerCsvSample(
              sampleUhid: widget.sampleUhid,
              sampleOrderId: openId,
            )
          : buildFakeTestPartnerJsonSample(
              sampleUhid: widget.sampleUhid,
              sampleOrderId: openId,
            );
    });
  }

  Future<void> _submitImport() async {
    final raw = _payloadCtrl.text.trim();
    if (raw.isEmpty) {
      setState(
        () => _localError =
            'Paste or load a TEST CSV/JSON partner payload before importing.',
      );
      return;
    }
    setState(() => _localError = null);
    await widget.onImport(
      format: _format,
      rawPayload: raw,
      partnerCode: _partnerCtrl.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final held = widget.imports.where((r) => r.matchStatus.isHeld).toList();
    final recentDone = widget.imports
        .where((r) => !r.matchStatus.isHeld)
        .take(10)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const VeayosAlertBanner(
          severity: VeayosAlertSeverity.info,
          title: 'TEST Lab Partner Format (Replaceable Adapter)',
          message:
              'Uses synthetic TEST_CSV_V1 / TEST_JSON_V1 formats designed for easy replacement when the real partner LIS spec arrives. Unmatched rows stay held for review, and reference ranges are never invented.',
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Import partner lab file (CSV / JSON)',
          state: widget.isOffline
              ? VeayosSectionState.offlineDisabled
              : VeayosSectionState.normal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ...LabPartnerImportFormat.values.map(
                    (f) => ChoiceChip(
                      label: Text(f.label),
                      selected: _format == f,
                      onSelected: widget.isOffline
                          ? null
                          : (_) => setState(() => _format = f),
                    ),
                  ),
                  SizedBox(
                    width: 210,
                    child: VeayosField(
                      label: 'Partner Code (TEST)',
                      controller: _partnerCtrl,
                    ),
                  ),
                  VeayosButton(
                    label: 'Pick CSV / JSON File',
                    size: VeayosButtonSize.sm,
                    variant: VeayosButtonVariant.secondary,
                    onPressed: widget.isOffline || widget.isSubmitting
                        ? null
                        : _pickFile,
                  ),
                  VeayosButton(
                    label: 'Load Fake CSV Sample',
                    size: VeayosButtonSize.sm,
                    variant: VeayosButtonVariant.ghost,
                    onPressed: widget.isOffline
                        ? null
                        : () => _loadSample(LabPartnerImportFormat.testCsvV1),
                  ),
                  VeayosButton(
                    label: 'Load Fake JSON Sample',
                    size: VeayosButtonSize.sm,
                    variant: VeayosButtonVariant.ghost,
                    onPressed: widget.isOffline
                        ? null
                        : () => _loadSample(LabPartnerImportFormat.testJsonV1),
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              TextField(
                controller: _payloadCtrl,
                minLines: 4,
                maxLines: 8,
                style: VeayosTypography.dataDefault.copyWith(
                  color: c.textPrimary,
                ),
                decoration: const InputDecoration(
                  labelText: 'Partner CSV or JSON payload (fake/TEST data)',
                  alignLabelWithHint: true,
                ),
              ),
              if (_localError != null) ...[
                const SizedBox(height: VeayosSpace.s2),
                Text(
                  _localError!,
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textCritical,
                  ),
                ),
              ],
              const SizedBox(height: VeayosSpace.s3),
              VeayosButton(
                label: widget.isSubmitting
                    ? 'Importing...'
                    : 'Import & Match Results',
                onPressed: widget.isOffline || widget.isSubmitting
                    ? null
                    : _submitImport,
              ),
            ],
          ),
        ),
        const SizedBox(height: VeayosSpace.s4),
        VeayosSectionCard(
          title: 'Held for Review (${held.length})',
          state: held.isEmpty
              ? VeayosSectionState.empty
              : VeayosSectionState.normal,
          emptyMessage:
              'No unmatched or ambiguous partner results awaiting review.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: held
                .map((row) => _buildHeldRowCard(context, row))
                .toList(),
          ),
        ),
        if (recentDone.isNotEmpty) ...[
          const SizedBox(height: VeayosSpace.s4),
          VeayosSectionCard(
            title: 'Recent Matched / Reviewed Imports (${recentDone.length})',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: recentDone
                  .map((r) => _buildDoneRow(context, r))
                  .toList(),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHeldRowCard(BuildContext context, LabImportRowModel row) {
    final c = context.veayosColors;
    final selectedOrderId = _selectedOrderByImport[row.id];
    final validSelected = widget.openOrders.any((o) => o.id == selectedOrderId)
        ? selectedOrderId
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: VeayosSpace.s3),
      padding: const EdgeInsets.all(VeayosSpace.s3),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: BorderRadius.circular(VeayosRadius.md),
        border: Border.all(
          color: c.borderDefault,
          width: VeayosStroke.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${row.testName} · ${row.valueText}${row.unit == null ? '' : ' ${row.unit}'}',
                style: VeayosTypography.headingH4.copyWith(
                  color: c.textPrimary,
                ),
              ),
              VeayosChip(
                label: row.matchStatus.label,
                tone: VeayosChipTone.warning,
              ),
              VeayosChip(
                label: row.abnormalFlag.label,
                tone: row.abnormalFlag == LabAbnormalFlag.notSpecified
                    ? VeayosChipTone.neutral
                    : VeayosChipTone.warning,
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s1),
          Text(
            'Ref: ${row.externalResultId} · UHID hint: ${row.patientUhidHint ?? 'None'} · Range: ${row.enteredRangeDisplay}',
            style: VeayosTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          if (row.matchReason != null) ...[
            const SizedBox(height: VeayosSpace.s1),
            Text(
              'Hold reason: ${row.matchReason}',
              style: VeayosTypography.bodySmall.copyWith(color: c.textPrimary),
            ),
          ],
          const SizedBox(height: VeayosSpace.s2),
          Wrap(
            spacing: VeayosSpace.s2,
            runSpacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 300,
                child: DropdownButtonFormField<String>(
                  value: validSelected,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Link to open clinic LabOrder',
                  ),
                  items: widget.openOrders
                      .map(
                        (o) => DropdownMenuItem(
                          value: o.id,
                          child: Text(
                            '${o.testName} (${o.status.label}) · ${o.id.substring(0, o.id.length > 8 ? 8 : o.id.length)}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: widget.isOffline
                      ? null
                      : (v) => setState(() {
                          if (v != null) _selectedOrderByImport[row.id] = v;
                        }),
                ),
              ),
              VeayosButton(
                label: 'Match & Record Result',
                size: VeayosButtonSize.sm,
                onPressed:
                    widget.isOffline ||
                        widget.isSubmitting ||
                        validSelected == null
                    ? null
                    : () => widget.onResolveHeld(row.id, validSelected),
              ),
              VeayosButton(
                label: 'Reject',
                size: VeayosButtonSize.sm,
                variant: VeayosButtonVariant.critical,
                onPressed: widget.isOffline || widget.isSubmitting
                    ? null
                    : () => widget.onRejectHeld(
                        row.id,
                        'Rejected after clinical review',
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDoneRow(BuildContext context, LabImportRowModel r) {
    final c = context.veayosColors;
    final tone = r.matchStatus == LabImportMatchStatus.rejected
        ? VeayosChipTone.critical
        : VeayosChipTone.success;
    return Padding(
      padding: const EdgeInsets.only(bottom: VeayosSpace.s2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${r.externalResultId} · ${r.testName} (${r.valueText}${r.unit == null ? '' : ' ${r.unit}'}) · ${r.abnormalFlag.label}',
              style: VeayosTypography.bodySmall.copyWith(color: c.textPrimary),
            ),
          ),
          VeayosChip(label: r.matchStatus.label, tone: tone),
        ],
      ),
    );
  }
}
