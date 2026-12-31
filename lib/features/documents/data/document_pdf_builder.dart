// File: lib/features/documents/data/document_pdf_builder.dart
// Purpose: Generates A4 PDFs on clinic letterhead with Doctor registration number & signature (never private notes).

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../admin/domain/letterhead_models.dart';
import '../../consultation/data/rx_pdf_builder.dart';
import '../domain/document_models.dart';

/// Builds A4 PDFs for Medical Certificates, Fitness Certificates, and Referral Letters.
abstract final class DocumentPdfBuilder {
  /// Generates A4 PDF bytes from a strictly non-private [bundle].
  static Future<Uint8List> buildA4Pdf({
    required ClinicalDocumentPrintBundleModel bundle,
    VeayosPdfFontBundle? fonts,
    LetterheadPrintConfig? letterhead,
  }) async {
    final f = fonts ?? await VeayosPdfFontBundle.loadFromAssets();
    final clinic = bundle.clinic;
    final patient = bundle.patient;
    final doc = bundle.document;
    final lh =
        letterhead ??
        (bundle.letterhead != null
            ? LetterheadPrintConfig(
                letterheadId: bundle.letterhead!.id,
                version: bundle.letterhead!.version,
                headerMm: bundle.letterhead!.headerMm,
                footerMm: bundle.letterhead!.footerMm,
                leftMm: bundle.letterhead!.leftMm,
                rightMm: bundle.letterhead!.rightMm,
              )
            : null);
    final hasImage = lh?.imageBytes != null && lh!.imageBytes!.isNotEmpty;

    final docName = (doc.doctorName ?? '').isNotEmpty
        ? doc.doctorName!
        : (clinic.doctorName ?? 'Clinic Doctor');
    final regNo = (doc.doctorRegNumber ?? '').isNotEmpty
        ? doc.doctorRegNumber!
        : (clinic.doctorRegNumber ?? 'Reg. Pending');
    final sigText = (doc.signatureLabel ?? '').isNotEmpty
        ? doc.signatureLabel!
        : (doc.isSigned ? 'Digitally signed by $docName' : 'Unsigned Draft');
    final dateStr = (doc.signedAtIso ?? '').length >= 10
        ? doc.signedAtIso!.substring(0, 10)
        : DateTime.now().toIso8601String().substring(0, 10);

    final baseTheme = pw.ThemeData.withFont(
      base: f.body,
      bold: f.bodyBold,
      fontFallback: [f.devanagari, f.devanagariBold],
    );
    final pdf = pw.Document(theme: baseTheme);
    final bgImage = hasImage ? pw.MemoryImage(lh.imageBytes!) : null;
    final pageTheme = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      theme: baseTheme,
      margin: lh != null
          ? pw.EdgeInsets.fromLTRB(
              lh.leftMm * PdfPageFormat.mm,
              lh.headerMm * PdfPageFormat.mm,
              lh.rightMm * PdfPageFormat.mm,
              lh.footerMm * PdfPageFormat.mm,
            )
          : const pw.EdgeInsets.all(32),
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
          if (hasImage) ...[
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                'Date: $dateStr · Reg. No: $regNo',
                style: pw.TextStyle(
                  font: f.mono,
                  fontSize: 8.5,
                  color: PdfColors.black,
                ),
              ),
            ),
            pw.SizedBox(height: 6),
          ],
          // Clinic Header (compact safe-area strip when uploaded A4 image is active)
          if (!hasImage)
            pw.Container(
              padding: const pw.EdgeInsets.only(bottom: 10),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(
                    color: PdfColors.blueGrey800,
                    width: 1.2,
                  ),
                ),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          clinic.name,
                          style: pw.TextStyle(
                            font: f.heading,
                            fontSize: 16,
                            color: PdfColor.fromInt(0xFF04215A),
                          ),
                        ),
                        if ((clinic.address ?? '').isNotEmpty)
                          pw.Text(
                            clinic.address!,
                            style: const pw.TextStyle(
                              fontSize: 9,
                              color: PdfColors.black,
                            ),
                          ),
                        if ((clinic.phone ?? '').isNotEmpty ||
                            (clinic.opdTimings ?? '').isNotEmpty)
                          pw.Text(
                            [
                              if ((clinic.phone ?? '').isNotEmpty)
                                'Ph: ${clinic.phone}',
                              if ((clinic.opdTimings ?? '').isNotEmpty)
                                'OPD: ${clinic.opdTimings}',
                            ].join(' · '),
                            style: const pw.TextStyle(fontSize: 8.5),
                          ),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        docName,
                        style: pw.TextStyle(font: f.bodyBold, fontSize: 11),
                      ),
                      pw.Text(
                        'Reg. No: $regNo',
                        style: pw.TextStyle(font: f.mono, fontSize: 9),
                      ),
                      pw.Text(
                        'Date: $dateStr',
                        style: pw.TextStyle(font: f.mono, fontSize: 9),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          pw.SizedBox(height: 14),

          // Title & Version / Status Banner
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                doc.title,
                style: pw.TextStyle(
                  font: f.heading,
                  fontSize: 14,
                  color: PdfColor.fromInt(0xFF0B7A73),
                ),
              ),
              pw.Text(
                '${doc.docType.label} · v${doc.version} · ${doc.status}',
                style: pw.TextStyle(font: f.mono, fontSize: 9),
              ),
            ],
          ),
          if (doc.status == 'Superseded') ...[
            pw.SizedBox(height: 6),
            pw.Container(
              padding: const pw.EdgeInsets.all(6),
              color: PdfColors.red50,
              child: pw.Text(
                'SUPERSEDED VERSION — Replaced by a newer corrected version. Not valid for issue.',
                style: pw.TextStyle(
                  font: f.bodyBold,
                  fontSize: 9,
                  color: PdfColors.red800,
                ),
              ),
            ),
          ],
          pw.SizedBox(height: 10),

          // Patient Identification Box
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Patient: ${patient.name} (${patient.ageYears}y / ${patient.sex})',
                  style: pw.TextStyle(font: f.bodyBold, fontSize: 10),
                ),
                pw.Text(
                  'UHID: ${patient.uhid} · Ph: ${patient.phone}',
                  style: pw.TextStyle(font: f.mono, fontSize: 9),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),

          if ((doc.diagnosisSummary ?? '').isNotEmpty) ...[
            pw.Text(
              'Diagnosis / Clinical Assessment: ${doc.diagnosisSummary}',
              style: pw.TextStyle(font: f.bodyBold, fontSize: 10),
            ),
            pw.SizedBox(height: 8),
          ],

          if (doc.docType == ClinicalDocType.medicalCertificate &&
              (doc.restDays != null ||
                  (doc.unfitFrom ?? '').isNotEmpty ||
                  (doc.unfitTo ?? '').isNotEmpty)) ...[
            pw.Text(
              [
                if (doc.restDays != null)
                  'Recommended Rest: ${doc.restDays} day(s)',
                if ((doc.unfitFrom ?? '').isNotEmpty) 'From: ${doc.unfitFrom}',
                if ((doc.unfitTo ?? '').isNotEmpty) 'To: ${doc.unfitTo}',
              ].join(' · '),
              style: pw.TextStyle(font: f.mono, fontSize: 9.5),
            ),
            pw.SizedBox(height: 8),
          ],

          if (doc.docType == ClinicalDocType.fitnessCertificate &&
              (doc.fitFrom ?? '').isNotEmpty) ...[
            pw.Text(
              'Fit to resume duties from: ${doc.fitFrom}',
              style: pw.TextStyle(font: f.mono, fontSize: 9.5),
            ),
            pw.SizedBox(height: 8),
          ],

          if (doc.docType == ClinicalDocType.referralLetter) ...[
            if ((doc.referredTo ?? '').isNotEmpty)
              pw.Text(
                'Referred To: ${doc.referredTo}',
                style: pw.TextStyle(font: f.bodyBold, fontSize: 10),
              ),
            if ((doc.referralReason ?? '').isNotEmpty)
              pw.Text(
                'Reason for Referral: ${doc.referralReason}',
                style: const pw.TextStyle(fontSize: 9.5),
              ),
            pw.SizedBox(height: 8),
          ],

          // Body text
          pw.Text(
            doc.bodyText,
            style: const pw.TextStyle(fontSize: 10.5, lineSpacing: 4),
          ),

          if ((doc.correctionReason ?? '').isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Text(
              'Correction Note (v${doc.version}): ${doc.correctionReason}',
              style: pw.TextStyle(
                font: f.mono,
                fontSize: 8.5,
                color: PdfColors.grey700,
              ),
            ),
          ],

          pw.SizedBox(height: 32),

          // Signature & Doctor Registration Footer
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Expanded(
                child: pw.Text(
                  (clinic.letterheadText ?? '').isNotEmpty
                      ? clinic.letterheadText!
                      : 'VEAYOS Allopathy ClinicalOS · Private clinical notes excluded.',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey600,
                  ),
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    sigText,
                    style: pw.TextStyle(
                      font: f.heading,
                      fontSize: 10,
                      color: PdfColor.fromInt(0xFF04215A),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Container(
                    width: 170,
                    height: 0.8,
                    color: PdfColors.grey600,
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    docName,
                    style: pw.TextStyle(font: f.bodyBold, fontSize: 10),
                  ),
                  pw.Text(
                    'Reg. No: $regNo',
                    style: pw.TextStyle(font: f.mono, fontSize: 8.5),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    return pdf.save();
  }
}
