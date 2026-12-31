// File: lib/features/billing/data/receipt_pdf_builder.dart
// Purpose: Clinic receipt/invoice PDF builder showing GSTIN, GST rate, integer paise totals, payments & refunds.

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../admin/domain/admin_models.dart';
import '../../admin/domain/letterhead_models.dart';
import '../../consultation/data/rx_pdf_builder.dart';
import '../../patients/domain/patient_models.dart';
import '../domain/billing_models.dart';

/// Builds an A4 clinic receipt PDF (with clinic letterhead, GSTIN, Cash/UPI payments & refunds).
abstract final class ReceiptPdfBuilder {
  /// Generates A4 PDF bytes for [bill] using [clinic] and [patient].
  static Future<Uint8List> buildReceipt({
    required ClinicSettingsModel clinic,
    required BillModel bill,
    PatientModel? patient,
    VeayosPdfFontBundle? fonts,
    LetterheadPrintConfig? letterhead,
  }) async {
    final f = fonts ?? await VeayosPdfFontBundle.loadFromAssets();
    final baseTheme = pw.ThemeData.withFont(
      base: f.body,
      bold: f.bodyBold,
      fontFallback: [f.devanagari, f.devanagariBold],
    );
    final pdf = pw.Document(theme: baseTheme);
    final gstin = bill.clinicGstin ?? clinic.gstin ?? '';
    final hasImage =
        letterhead?.imageBytes != null && letterhead!.imageBytes!.isNotEmpty;
    final bgImage = hasImage ? pw.MemoryImage(letterhead.imageBytes!) : null;
    final pageTheme = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      theme: baseTheme,
      margin: letterhead != null
          ? pw.EdgeInsets.fromLTRB(
              letterhead.leftMm * PdfPageFormat.mm,
              letterhead.headerMm * PdfPageFormat.mm,
              letterhead.rightMm * PdfPageFormat.mm,
              letterhead.footerMm * PdfPageFormat.mm,
            )
          : const pw.EdgeInsets.all(28),
      buildBackground: (_) => pw.FullPage(
        ignoreMargins: true,
        child: bgImage != null
            ? pw.Container(
                color: PdfColors.white,
                child: pw.Image(bgImage, fit: pw.BoxFit.contain),
              )
            : pw.Container(color: PdfColors.white),
      ),
    );

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pageTheme,
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    clinic.name,
                    style: pw.TextStyle(
                      font: f.heading,
                      fontSize: 14,
                      color: PdfColor.fromInt(0xFF04215A),
                    ),
                  ),
                  if ((clinic.address ?? '').isNotEmpty)
                    pw.Text(
                      clinic.address!,
                      style: const pw.TextStyle(fontSize: 8.5),
                    ),
                  if (gstin.isNotEmpty)
                    pw.Text(
                      'GSTIN: $gstin',
                      style: pw.TextStyle(font: f.mono, fontSize: 8),
                    ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'RECEIPT / BILL',
                    style: pw.TextStyle(font: f.bodyBold, fontSize: 10),
                  ),
                  pw.Text(
                    bill.billNumber,
                    style: pw.TextStyle(font: f.mono, fontSize: 8.5),
                  ),
                  pw.Text(
                    'Status: ${bill.status}',
                    style: pw.TextStyle(font: f.bodyBold, fontSize: 8.5),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            'Patient: ${patient?.name ?? bill.patientId} (${patient?.uhid ?? '—'})',
            style: pw.TextStyle(font: f.bodyBold, fontSize: 9.5),
          ),
          pw.SizedBox(height: 8),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  for (final h in ['Item', 'Qty', 'Rate', 'Disc', 'Line Total'])
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        h,
                        style: pw.TextStyle(font: f.bodyBold, fontSize: 8),
                      ),
                    ),
                ],
              ),
              for (final item in bill.items)
                pw.TableRow(
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        item.description,
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        '${item.qty}',
                        style: pw.TextStyle(font: f.mono, fontSize: 8),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        formatPaise(item.unitPricePaise),
                        style: pw.TextStyle(font: f.mono, fontSize: 8),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        formatPaise(item.discountPaise),
                        style: pw.TextStyle(font: f.mono, fontSize: 8),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        formatPaise(
                          item.qty * item.unitPricePaise - item.discountPaise,
                        ),
                        style: pw.TextStyle(font: f.mono, fontSize: 8),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'Subtotal: ${formatPaise(bill.subtotalPaise)}',
                  style: pw.TextStyle(font: f.mono, fontSize: 8.5),
                ),
                pw.Text(
                  'GST (${bill.gstRatePct}%): ${formatPaise(bill.gstPaise)}',
                  style: pw.TextStyle(font: f.mono, fontSize: 8.5),
                ),
                pw.Text(
                  'Server Total: ${formatPaise(bill.totalPaise)}',
                  style: pw.TextStyle(font: f.bodyBold, fontSize: 9.5),
                ),
                pw.Text(
                  'Paid: ${formatPaise(bill.paidPaise)} · Refunded: ${formatPaise(bill.refundedPaise)} · Due: ${formatPaise(bill.duePaise)}',
                  style: pw.TextStyle(font: f.mono, fontSize: 8.5),
                ),
              ],
            ),
          ),
          if (bill.payments.isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Text(
              'Payments & Refunds Ledger',
              style: pw.TextStyle(font: f.bodyBold, fontSize: 9),
            ),
            for (final p in bill.payments)
              pw.Text(
                '${p.receiptNumber ?? p.id} · ${p.type} (${p.mode}) · ${formatPaise(p.amountPaise)}'
                '${p.referenceNumber != null ? ' · Ref ${p.referenceNumber}' : ''}'
                '${p.reason != null ? ' · Reason: ${p.reason}' : ''}',
                style: pw.TextStyle(font: f.mono, fontSize: 8),
              ),
          ],
        ],
      ),
    );
    return pdf.save();
  }
}
