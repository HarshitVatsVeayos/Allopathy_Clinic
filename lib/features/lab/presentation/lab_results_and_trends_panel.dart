// File: lib/features/lab/presentation/lab_results_and_trends_panel.dart
// Purpose: Doctor/Nurse lab result cards, private PDF/JPEG/PNG report viewer, and unit-safe trend charts.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_trend_chart.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../domain/lab_models.dart';

/// Displays recorded lab results with abnormal flags derived strictly from entered bounds.
class LabResultsListSection extends StatelessWidget {
  /// Creates a [LabResultsListSection].
  const LabResultsListSection({
    super.key,
    required this.results,
    required this.isOffline,
    required this.onViewReport,
  });

  final List<LabResultModel> results;
  final bool isOffline;
  final ValueChanged<LabResultModel> onViewReport;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final newestFirst = results.reversed.toList();

    return VeayosSectionCard(
      title: 'Recorded lab results (${results.length})',
      state: results.isEmpty
          ? VeayosSectionState.empty
          : VeayosSectionState.normal,
      emptyMessage: 'No lab results recorded for this patient yet.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: newestFirst.map((r) {
          final tone = switch (r.abnormalFlag) {
            LabAbnormalFlag.critical => VeayosChipTone.critical,
            LabAbnormalFlag.low ||
            LabAbnormalFlag.high => VeayosChipTone.warning,
            LabAbnormalFlag.normal => VeayosChipTone.success,
            LabAbnormalFlag.notSpecified => VeayosChipTone.neutral,
          };
          final dateShort = r.resultDateIso.length >= 10
              ? r.resultDateIso.substring(0, 10)
              : r.resultDateIso;

          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
            padding: const EdgeInsets.all(VeayosSpace.s3),
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: BorderRadius.circular(VeayosRadius.md),
              border: Border.all(
                color: r.abnormalFlag == LabAbnormalFlag.critical
                    ? c.borderCritical
                    : c.borderDefault,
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
                      r.testName,
                      style: VeayosTypography.headingH4.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: VeayosSpace.s1),
                    Text(
                      '${r.valueText}${r.unit == null || r.unit!.isEmpty ? '' : ' ${r.unit}'} · Range: ${r.enteredRangeDisplay}',
                      style: VeayosTypography.dataDefault.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    if (dateShort.isNotEmpty)
                      Text(
                        'Date: $dateShort',
                        style: VeayosTypography.bodySmall.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                  ],
                ),
                Wrap(
                  spacing: VeayosSpace.s2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    VeayosChip(label: r.abnormalFlag.label, tone: tone),
                    if (r.reportS3Key != null && r.reportS3Key!.isNotEmpty)
                      VeayosButton(
                        label: 'View Report',
                        size: VeayosButtonSize.sm,
                        variant: VeayosButtonVariant.secondary,
                        onPressed: isOffline ? null : () => onViewReport(r),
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

/// Groups chronological numeric lab results by test name and unit for safe trend charts.
class LabTrendsSection extends StatelessWidget {
  /// Creates a [LabTrendsSection].
  const LabTrendsSection({super.key, required this.results});

  final List<LabResultModel> results;

  @override
  Widget build(BuildContext context) {
    // Why: Group by testName + unit so incompatible units are never plotted on the same axis.
    final series =
        <String, ({String title, String unit, List<double> values})>{};
    for (final r in results) {
      if (r.valueNumeric == null) continue;
      final unit = (r.unit ?? '').trim();
      final key = '${r.testName.trim().toLowerCase()}|${unit.toLowerCase()}';
      final entry = series.putIfAbsent(
        key,
        () => (
          title: r.testName,
          unit: unit.isEmpty ? 'value' : unit,
          values: [],
        ),
      );
      entry.values.add(r.valueNumeric!);
    }

    return VeayosSectionCard(
      title: 'Result trends',
      state: series.isEmpty
          ? VeayosSectionState.empty
          : VeayosSectionState.normal,
      emptyMessage: 'Enter numeric lab values to view chronological trends.',
      child: Wrap(
        spacing: VeayosSpace.s3,
        runSpacing: VeayosSpace.s3,
        children: series.values
            .map(
              (s) => SizedBox(
                width: 320,
                child: VeayosTrendChart(
                  title: s.title,
                  unit: s.unit,
                  values: s.values,
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

/// Displays a private PDF, JPEG, or PNG report downloaded from a pre-signed S3 URL.
class LabReportPreviewDialog extends StatelessWidget {
  /// Creates a [LabReportPreviewDialog].
  const LabReportPreviewDialog({
    super.key,
    required this.title,
    required this.s3Key,
    required this.bytes,
  });

  final String title;
  final String s3Key;
  final Uint8List bytes;

  bool _looksLikeRenderablePdf(Uint8List raw) {
    if (raw.length < 32) return false;
    final head = String.fromCharCodes(raw.take(16));
    if (!head.startsWith('%PDF-')) return false;
    final front = String.fromCharCodes(raw.take(4096));
    final back = String.fromCharCodes(
      raw.length > 4096 ? raw.sublist(raw.length - 4096) : raw,
    );
    final window = '$front\n$back';
    // Why: Guard pdf.js/printing rasterizer against malformed/incomplete PDF stubs.
    return window.contains('%%EOF') &&
        (window.contains('/Catalog') ||
            window.contains('/Root') ||
            window.contains('/Pages'));
  }

  @override
  Widget build(BuildContext context) {
    final lower = s3Key.toLowerCase();
    final isPdf = lower.endsWith('.pdf');
    final canRenderPdf = !isPdf || _looksLikeRenderablePdf(bytes);

    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 720,
        height: 520,
        child: isPdf
            ? (canRenderPdf
                  ? PdfPreview(
                      build: (_) async => bytes,
                      canChangePageFormat: false,
                      canChangeOrientation: false,
                      onError: (_, __) => const Center(
                        child: VeayosAlertBanner(
                          severity: VeayosAlertSeverity.warning,
                          title: 'Cannot preview PDF report',
                          message:
                              'This uploaded PDF file could not be rendered. Please re-upload a valid PDF report.',
                        ),
                      ),
                    )
                  : const Center(
                      child: VeayosAlertBanner(
                        severity: VeayosAlertSeverity.warning,
                        title: 'Cannot preview PDF report',
                        message:
                            'This file does not contain valid PDF page structure (e.g. an incomplete test upload). Please upload a valid PDF.',
                      ),
                    ))
            : InteractiveViewer(
                child: Center(
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const VeayosAlertBanner(
                      severity: VeayosAlertSeverity.warning,
                      title: 'Cannot preview image report',
                      message:
                          'This image file appears corrupted or unreadable.',
                    ),
                  ),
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
}
