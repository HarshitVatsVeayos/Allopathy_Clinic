// File: lib/features/lab/data/lab_order_slip_pdf.dart
// Purpose: Non-clinical A5/A4 Lab Requisition Slip PDF printed by Receptionist or Doctor (excludes notes/results).

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../admin/domain/admin_models.dart';
import '../../consultation/data/rx_pdf_builder.dart';
import '../../patients/domain/patient_models.dart';
import '../domain/lab_models.dart';

/// Builds a printable lab requisition slip excluding doctor clinical notes, diagnoses, and results.
abstract final class LabOrderSlipPdfBuilder {
  /// Generates an A5 PDF copy of ordered lab tests for handoff at reception.
  /// Why: Receptionists provide a clean requisition copy without ever reading clinical notes or results.
  static Future<Uint8List> buildSlip({
    required ClinicSettingsModel clinic,
    required PatientModel? patient,
    required List<LabOrderModel> orders,
    VeayosPdfFontBundle? fonts,
  }) async {
    final f = fonts ?? await VeayosPdfFontBundle.loadFromAssets();
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(
        base: f.body,
        bold: f.bodyBold,
        fontFallback: [f.devanagari, f.devanagariBold],
      ),
    );
    final activeOrders = orders
        .where((o) => o.status != LabOrderStatus.cancelled)
        .toList();
    final dateStr = DateTime.now().toIso8601String().substring(0, 10);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => [
          pw.Text(
            clinic.name,
            style: pw.TextStyle(
              font: f.heading,
              fontSize: 14,
              color: PdfColor.fromInt(0xFF04215A),
            ),
          ),
          if ((clinic.branchName ?? '').isNotEmpty)
            pw.Text(
              clinic.branchName!,
              style: pw.TextStyle(font: f.bodyBold, fontSize: 9.5),
            ),
          if ((clinic.address ?? '').isNotEmpty ||
              (clinic.phone ?? '').isNotEmpty)
            pw.Text(
              [
                if ((clinic.address ?? '').isNotEmpty) clinic.address,
                if ((clinic.phone ?? '').isNotEmpty) 'Ph: ${clinic.phone}',
              ].join(' · '),
              style: const pw.TextStyle(fontSize: 8.5),
            ),
          pw.SizedBox(height: 8),
          pw.Divider(color: PdfColors.blueGrey600),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'LABORATORY REQUISITION SLIP',
                style: pw.TextStyle(font: f.bodyBold, fontSize: 11),
              ),
              pw.Text('Date: $dateStr', style: const pw.TextStyle(fontSize: 9)),
            ],
          ),
          pw.SizedBox(height: 6),
          if (patient != null)
            pw.Text(
              'Patient: ${patient.name} · ${patient.ageYears}y / ${patient.sex} · UHID: ${patient.uhid}',
              style: const pw.TextStyle(fontSize: 9.5),
            ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: const ['#', 'Test Name', 'Category', 'Priority', 'Status'],
            data: [
              for (var i = 0; i < activeOrders.length; i++)
                [
                  '${i + 1}',
                  activeOrders[i].testName,
                  activeOrders[i].category,
                  activeOrders[i].priority,
                  activeOrders[i].status.label,
                ],
            ],
            headerStyle: pw.TextStyle(font: f.bodyBold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Issued by Reception/Clinic Desk · Diagnostic copy only (clinical notes & results excluded).',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
        ],
      ),
    );
    return pdf.save();
  }
}
