// File: lib/features/consultation/data/rx_pdf_builder.dart
// Purpose: A4 and A5 Prescription PDF generator on clinic letterhead (excludes Doctor private notes).

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../admin/domain/admin_models.dart';
import '../../admin/domain/letterhead_models.dart';
import '../../patients/domain/patient_models.dart';
import '../domain/consultation_models.dart';
import 'rx_phrase_catalog.dart';

/// Supported paper sizes for Prescription PDF printing.
enum RxPdfPaperSize {
  a4('A4', PdfPageFormat.a4),
  a5('A5', PdfPageFormat.a5);

  const RxPdfPaperSize(this.label, this.format);
  final String label;
  final PdfPageFormat format;
}

/// Bundled offline font set passed into PDF builders for Latin & Devanagari rendering.
class VeayosPdfFontBundle {
  /// Creates a [VeayosPdfFontBundle].
  const VeayosPdfFontBundle({
    required this.heading,
    required this.body,
    required this.bodyBold,
    required this.mono,
    required this.devanagari,
    required this.devanagariBold,
  });

  final pw.Font heading;
  final pw.Font body;
  final pw.Font bodyBold;
  final pw.Font mono;
  final pw.Font devanagari;
  final pw.Font devanagariBold;

  /// Loads fonts from bundled `assets/fonts/` so PDFs work completely offline.
  static Future<VeayosPdfFontBundle> loadFromAssets() async {
    Future<pw.Font> load(String path) async {
      final data = await rootBundle.load(path);
      return pw.Font.ttf(data);
    }

    return VeayosPdfFontBundle(
      heading: await load('assets/fonts/Poppins-SemiBold.ttf'),
      body: await load('assets/fonts/Roboto-Regular.ttf'),
      bodyBold: await load('assets/fonts/Roboto-Bold.ttf'),
      mono: await load('assets/fonts/RobotoMono-Regular.ttf'),
      devanagari: await load('assets/fonts/NotoSansDevanagari-Regular.ttf'),
      devanagariBold: await load('assets/fonts/NotoSansDevanagari-Medium.ttf'),
    );
  }
}

/// Strict printable prescription payload containing NO `privateNote` field.
/// Why: Structural separation guarantees Doctor-only private notes can never
/// accidentally leak into A4/A5 prints, PDFs, or exports.
class PrintableRxDocument {
  /// Creates a [PrintableRxDocument] from consultation data, excluding private notes.
  factory PrintableRxDocument.fromDraft({
    required ClinicSettingsModel clinic,
    required PatientModel patient,
    required ConsultationDraft draft,
    required String doctorName,
    required String doctorRegNumber,
    required RxInstructionLanguage language,
    String printedAtDate = '',
  }) => PrintableRxDocument._(
    clinicName: clinic.name,
    clinicAddress: clinic.address ?? '',
    clinicPhone: clinic.phone ?? '',
    clinicTimings: clinic.opdTimings ?? '',
    clinicLetterhead: clinic.letterheadText ?? '',
    doctorName: doctorName,
    doctorRegNumber: doctorRegNumber,
    patientName: patient.name,
    patientAgeSex: '${patient.ageYears}y / ${patient.sex}',
    patientUhid: patient.uhid,
    patientPhone: patient.phone,
    visitVersion: 1,
    visitStatus: draft.visitStatus,
    chiefComplaint: draft.noteMode == ConsultationNoteMode.freeText
        ? draft.complaintsFreeText.trim()
        : draft.chiefComplaint.trim(),
    diagnosis: draft.diagnosisText.trim(),
    icd10Code: draft.icd10Code.trim(),
    advice: draft.advice.trim(),
    followUpDate: draft.followUpDate.trim(),
    rxLines: List<DraftRxLine>.unmodifiable(draft.rxLines),
    language: language,
    printedAtDate: printedAtDate.isEmpty
        ? DateTime.now().toIso8601String().substring(0, 10)
        : printedAtDate,
  );

  /// Creates a [PrintableRxDocument] from a finalised server Rx summary (never includes private notes).
  factory PrintableRxDocument.fromFinalisedSummary({
    required String clinicName,
    required String clinicAddress,
    required String clinicPhone,
    required String clinicTimings,
    required String clinicLetterhead,
    required String doctorName,
    required String doctorRegNumber,
    required String patientName,
    required int patientAgeYears,
    required String patientSex,
    required String patientUhid,
    required String patientPhone,
    required String diagnosis,
    required String icd10Code,
    required String advice,
    required String followUpDate,
    required List<DraftRxLine> rxLines,
    required RxInstructionLanguage language,
    String printedAtDate = '',
  }) => PrintableRxDocument._(
    clinicName: clinicName,
    clinicAddress: clinicAddress,
    clinicPhone: clinicPhone,
    clinicTimings: clinicTimings,
    clinicLetterhead: clinicLetterhead,
    doctorName: doctorName,
    doctorRegNumber: doctorRegNumber,
    patientName: patientName,
    patientAgeSex: '${patientAgeYears}y / $patientSex',
    patientUhid: patientUhid,
    patientPhone: patientPhone,
    visitVersion: 1,
    visitStatus: 'Signed',
    chiefComplaint: '',
    diagnosis: diagnosis,
    icd10Code: icd10Code,
    advice: advice,
    followUpDate: followUpDate,
    rxLines: List<DraftRxLine>.unmodifiable(rxLines),
    language: language,
    printedAtDate: printedAtDate.isEmpty
        ? DateTime.now().toIso8601String().substring(0, 10)
        : printedAtDate,
  );

  const PrintableRxDocument._({
    required this.clinicName,
    required this.clinicAddress,
    required this.clinicPhone,
    required this.clinicTimings,
    required this.clinicLetterhead,
    required this.doctorName,
    required this.doctorRegNumber,
    required this.patientName,
    required this.patientAgeSex,
    required this.patientUhid,
    required this.patientPhone,
    required this.visitVersion,
    required this.visitStatus,
    required this.chiefComplaint,
    required this.diagnosis,
    required this.icd10Code,
    required this.advice,
    required this.followUpDate,
    required this.rxLines,
    required this.language,
    required this.printedAtDate,
  });

  final String clinicName;
  final String clinicAddress;
  final String clinicPhone;
  final String clinicTimings;
  final String clinicLetterhead;
  final String doctorName;
  final String doctorRegNumber;
  final String patientName;
  final String patientAgeSex;
  final String patientUhid;
  final String patientPhone;
  final int visitVersion;
  final String visitStatus;
  final String chiefComplaint;
  final String diagnosis;
  final String icd10Code;
  final String advice;
  final String followUpDate;
  final List<DraftRxLine> rxLines;
  final RxInstructionLanguage language;
  final String printedAtDate;
}

/// Builds A4 and A5 PDF bytes for [PrintableRxDocument] using clinic letterhead and Devanagari-capable fonts.
abstract final class RxPdfBuilder {
  /// Generates PDF bytes for [docData] in A4 (or [paperSize] when no A4 letterhead is active) using [fonts].
  static Future<Uint8List> buildPdf({
    required PrintableRxDocument docData,
    RxPdfPaperSize paperSize = RxPdfPaperSize.a4,
    VeayosPdfFontBundle? fonts,
    LetterheadPrintConfig? letterhead,
  }) async {
    final f = fonts ?? await VeayosPdfFontBundle.loadFromAssets();
    final hasLetterhead = letterhead != null;
    final hasImage =
        letterhead?.imageBytes != null && letterhead!.imageBytes!.isNotEmpty;
    final isA5 = !hasLetterhead && paperSize == RxPdfPaperSize.a5;
    final compact = isA5 ? 0.88 : 1.0;

    final baseTheme = pw.ThemeData.withFont(
      base: f.body,
      bold: f.bodyBold,
      fontFallback: [f.devanagari, f.devanagariBold],
    );
    final pdf = pw.Document(theme: baseTheme);
    final bgImage = hasImage ? pw.MemoryImage(letterhead.imageBytes!) : null;
    final pageTheme = pw.PageTheme(
      pageFormat: hasLetterhead ? PdfPageFormat.a4 : paperSize.format,
      theme: baseTheme,
      margin: hasLetterhead
          ? pw.EdgeInsets.fromLTRB(
              letterhead.leftMm * PdfPageFormat.mm,
              letterhead.headerMm * PdfPageFormat.mm,
              letterhead.rightMm * PdfPageFormat.mm,
              letterhead.footerMm * PdfPageFormat.mm,
            )
          : pw.EdgeInsets.all(isA5 ? 18 : 28),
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

    final devaStyle = pw.TextStyle(
      font: f.devanagari,
      fontFallback: [f.body, f.devanagari],
      fontSize: 9.5 * compact,
      color: PdfColors.black,
    );

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pageTheme,
        build: (context) => [
          if (hasImage) ...[
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                'Date: ${docData.printedAtDate}',
                style: pw.TextStyle(
                  font: f.mono,
                  fontSize: 8.5 * compact,
                  color: PdfColors.black,
                ),
              ),
            ),
            pw.SizedBox(height: 6),
          ],
          // Clinic Header (compact safe-area strip when uploaded A4 image is active)
          if (!hasImage)
            pw.Container(
              padding: const pw.EdgeInsets.only(bottom: 8),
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
                          docData.clinicName,
                          style: pw.TextStyle(
                            font: f.heading,
                            fontSize: 16 * compact,
                            color: PdfColor.fromInt(0xFF04215A),
                          ),
                        ),
                        if (docData.clinicAddress.isNotEmpty)
                          pw.Text(
                            docData.clinicAddress,
                            style: pw.TextStyle(
                              fontSize: 9 * compact,
                              color: PdfColors.black,
                            ),
                          ),
                        if (docData.clinicPhone.isNotEmpty)
                          pw.Text(
                            'Ph: ${docData.clinicPhone}',
                            style: pw.TextStyle(
                              font: f.mono,
                              fontSize: 8.5 * compact,
                            ),
                          ),
                        if (docData.clinicTimings.isNotEmpty)
                          pw.Text(
                            'OPD: ${docData.clinicTimings}',
                            style: pw.TextStyle(
                              font: f.mono,
                              fontSize: 8.5 * compact,
                            ),
                          ),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        docData.doctorName,
                        style: pw.TextStyle(
                          font: f.bodyBold,
                          fontSize: 11 * compact,
                        ),
                      ),
                      pw.Text(
                        'Reg. No: ${docData.doctorRegNumber.isEmpty ? 'Pending' : docData.doctorRegNumber}',
                        style: pw.TextStyle(
                          font: f.mono,
                          fontSize: 8.5 * compact,
                        ),
                      ),
                      pw.Text(
                        'Date: ${docData.printedAtDate}',
                        style: pw.TextStyle(
                          font: f.mono,
                          fontSize: 8.5 * compact,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          pw.SizedBox(height: 8),

          // Patient Details Row
          pw.Container(
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Patient: ${docData.patientName} (${docData.patientAgeSex})',
                  style: pw.TextStyle(
                    font: f.bodyBold,
                    fontSize: 9.5 * compact,
                  ),
                ),
                pw.Text(
                  'UHID: ${docData.patientUhid} · Ph: ${docData.patientPhone}',
                  style: pw.TextStyle(font: f.mono, fontSize: 8.5 * compact),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),

          if (docData.chiefComplaint.isNotEmpty) ...[
            pw.Text(
              'Complaints: ${docData.chiefComplaint}',
              style: pw.TextStyle(fontSize: 9.5 * compact),
            ),
            pw.SizedBox(height: 4),
          ],

          if (docData.diagnosis.isNotEmpty) ...[
            pw.Text(
              'Diagnosis: ${docData.diagnosis}${docData.icd10Code.isNotEmpty ? ' [${docData.icd10Code}]' : ''}',
              style: pw.TextStyle(font: f.bodyBold, fontSize: 10 * compact),
            ),
            pw.SizedBox(height: 8),
          ],

          // Rx Header + Instruction Language tag
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Rx (Prescribed Medicines)',
                style: pw.TextStyle(
                  font: f.heading,
                  fontSize: 11 * compact,
                  color: PdfColor.fromInt(0xFF0B7A73),
                ),
              ),
              pw.Text(
                'Instructions: ${docData.language.label}',
                style: devaStyle,
              ),
            ],
          ),
          pw.SizedBox(height: 4),

          if (docData.rxLines.isEmpty)
            pw.Text(
              'No medicines prescribed.',
              style: pw.TextStyle(fontSize: 9 * compact),
            )
          else
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
              columnWidths: {
                0: const pw.FlexColumnWidth(2.6),
                1: const pw.FlexColumnWidth(3.4),
                2: const pw.FlexColumnWidth(0.9),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        'Medicine',
                        style: pw.TextStyle(
                          font: f.bodyBold,
                          fontSize: 8.5 * compact,
                        ),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        'Dosage & Instructions',
                        style: pw.TextStyle(
                          font: f.bodyBold,
                          fontSize: 8.5 * compact,
                        ),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(
                        'Qty',
                        style: pw.TextStyle(
                          font: f.bodyBold,
                          fontSize: 8.5 * compact,
                        ),
                      ),
                    ),
                  ],
                ),
                for (var i = 0; i < docData.rxLines.length; i++)
                  pw.TableRow(
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(4),
                        child: pw.Text(
                          '${i + 1}. ${docData.rxLines[i].medicineName} ${docData.rxLines[i].strength}\n'
                          '${docData.rxLines[i].form} (${docData.rxLines[i].genericName})',
                          style: pw.TextStyle(fontSize: 8.5 * compact),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(4),
                        child: pw.Text(
                          '${docData.rxLines[i].dose} · '
                          '${RxPhraseCatalog.formatDosageInstruction(language: docData.language, frequency: docData.rxLines[i].frequency, mealTiming: docData.rxLines[i].mealTiming, route: docData.rxLines[i].route, durationDays: docData.rxLines[i].durationDays, customInstructions: docData.rxLines[i].instructions)}',
                          style: devaStyle,
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(4),
                        child: pw.Text(
                          '${docData.rxLines[i].quantity}',
                          style: pw.TextStyle(
                            font: f.mono,
                            fontSize: 8.5 * compact,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),

          if (docData.advice.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              'Advice:',
              style: pw.TextStyle(font: f.bodyBold, fontSize: 9.5 * compact),
            ),
            pw.Text(docData.advice, style: devaStyle),
          ],

          if (docData.followUpDate.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text(
              'Follow-up Date: ${docData.followUpDate}',
              style: pw.TextStyle(font: f.mono, fontSize: 9 * compact),
            ),
          ],

          pw.SizedBox(height: 16),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Expanded(
                child: pw.Text(
                  docData.clinicLetterhead.isNotEmpty
                      ? docData.clinicLetterhead
                      : 'VEAYOS Allopathy ClinicalOS · Private clinical notes excluded.',
                  style: pw.TextStyle(
                    fontSize: 7.5 * compact,
                    color: PdfColors.grey600,
                  ),
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    docData.doctorName,
                    style: pw.TextStyle(
                      font: f.bodyBold,
                      fontSize: 9 * compact,
                    ),
                  ),
                  pw.Text(
                    'Reg. No: ${docData.doctorRegNumber.isEmpty ? 'Pending' : docData.doctorRegNumber}',
                    style: pw.TextStyle(font: f.mono, fontSize: 8 * compact),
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
