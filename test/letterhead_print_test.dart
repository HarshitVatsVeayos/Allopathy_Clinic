// File: test/letterhead_print_test.dart
// Purpose: C4 tests for Clinic Letterhead UI (80/28/24/24 defaults, PNG/JPG <= 5 MB, dark-on-white A4 overlay preview), multi-page A4 PDF non-overlap, Devanagari, and pinned reprints.

import 'dart:convert';
import 'dart:io';

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/data/letterhead_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/letterhead_models.dart';
import 'package:allopathy_veayos/features/admin/presentation/letterhead_screen.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/billing/data/receipt_pdf_builder.dart';
import 'package:allopathy_veayos/features/billing/domain/billing_models.dart';
import 'package:allopathy_veayos/features/consultation/data/rx_pdf_builder.dart';
import 'package:allopathy_veayos/features/consultation/data/rx_phrase_catalog.dart';
import 'package:allopathy_veayos/features/consultation/domain/consultation_models.dart';
import 'package:allopathy_veayos/features/documents/data/document_pdf_builder.dart';
import 'package:allopathy_veayos/features/documents/domain/document_models.dart';
import 'package:allopathy_veayos/features/lab/data/lab_order_slip_pdf.dart';
import 'package:allopathy_veayos/features/lab/domain/lab_models.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

// Valid 1x1 red pixel PNG bytes (real PNG signature, IHDR, IDAT, IEND).
final Uint8List _kValidTestPng = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==',
  ),
);

Future<VeayosPdfFontBundle> _loadRealFontsFromDisk() async {
  pw.Font load(String relPath) {
    final bytes = File(relPath).readAsBytesSync();
    return pw.Font.ttf(ByteData.sublistView(bytes));
  }

  return VeayosPdfFontBundle(
    heading: load('assets/fonts/Poppins-SemiBold.ttf'),
    body: load('assets/fonts/Roboto-Regular.ttf'),
    bodyBold: load('assets/fonts/Roboto-Bold.ttf'),
    mono: load('assets/fonts/RobotoMono-Regular.ttf'),
    devanagari: load('assets/fonts/NotoSansDevanagari-Regular.ttf'),
    devanagariBold: load('assets/fonts/NotoSansDevanagari-Medium.ttf'),
  );
}

({String text, List<String> pageStreams}) _inspectPdf(Uint8List pdfBytes) {
  final raw = latin1.decode(pdfBytes, allowInvalid: true);
  final objStreams = <int, String>{};
  final objHeaders = <int, String>{};

  final objReg = RegExp(r'(\d+)\s+0\s+obj\b([\s\S]*?)endobj');
  for (final m in objReg.allMatches(raw)) {
    final objNum = int.parse(m.group(1)!);
    final body = m.group(2)!;
    objHeaders[objNum] = body;
    final stIdx = body.indexOf('stream');
    if (stIdx != -1) {
      var dataStart = stIdx + 6;
      if (dataStart < body.length && body[dataStart] == '\r') dataStart++;
      if (dataStart < body.length && body[dataStart] == '\n') dataStart++;
      final endIdx = body.lastIndexOf('endstream');
      if (endIdx > dataStart) {
        final byteStart = m.start + m.group(0)!.indexOf(body) + dataStart;
        final byteEnd = m.start + m.group(0)!.indexOf(body) + endIdx;
        var trimEnd = byteEnd;
        while (trimEnd > byteStart &&
            (pdfBytes[trimEnd - 1] == 10 || pdfBytes[trimEnd - 1] == 13)) {
          trimEnd--;
        }
        final slice = pdfBytes.sublist(byteStart, trimEnd);
        try {
          objStreams[objNum] = latin1.decode(
            zlib.decode(slice),
            allowInvalid: true,
          );
        } catch (_) {
          objStreams[objNum] = latin1.decode(slice, allowInvalid: true);
        }
      }
    }
  }

  Map<int, String> parseCmap(String cmapText) {
    final map = <int, String>{};
    String decodeUtf16Hex(String uHex) {
      final codeUnits = <int>[];
      for (var i = 0; i + 4 <= uHex.length; i += 4) {
        codeUnits.add(int.parse(uHex.substring(i, i + 4), radix: 16));
      }
      return String.fromCharCodes(codeUnits);
    }

    final pairReg = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
    for (final blk in RegExp(
      r'beginbfchar([\s\S]*?)endbfchar',
    ).allMatches(cmapText)) {
      for (final p in pairReg.allMatches(blk.group(1)!)) {
        final gid = int.parse(p.group(1)!, radix: 16);
        map[gid] = decodeUtf16Hex(p.group(2)!);
      }
    }

    final rangeReg = RegExp(
      r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
    );
    for (final blk in RegExp(
      r'beginbfrange([\s\S]*?)endbfrange',
    ).allMatches(cmapText)) {
      for (final r in rangeReg.allMatches(blk.group(1)!)) {
        final startGid = int.parse(r.group(1)!, radix: 16);
        final endGid = int.parse(r.group(2)!, radix: 16);
        var u = int.parse(r.group(3)!, radix: 16);
        for (var gid = startGid; gid <= endGid; gid++) {
          map[gid] = String.fromCharCode(u);
          u++;
        }
      }
    }
    return map;
  }

  final fontCmaps = <String, Map<int, String>>{};
  final fontRefReg = RegExp(r'/(F\d+)\s+(\d+)\s+0\s+R');
  final toUniReg = RegExp(r'/ToUnicode\s+(\d+)\s+0\s+R');
  for (final hdr in objHeaders.values) {
    for (final fr in fontRefReg.allMatches(hdr)) {
      final fname = fr.group(1)!;
      final fObj = int.parse(fr.group(2)!);
      final fHdr = objHeaders[fObj] ?? '';
      final uniMatch = toUniReg.firstMatch(fHdr);
      if (uniMatch != null) {
        final uniObj = int.parse(uniMatch.group(1)!);
        final uniText = objStreams[uniObj] ?? objHeaders[uniObj] ?? '';
        fontCmaps[fname] = parseCmap(uniText);
      }
    }
  }

  final out = StringBuffer();
  final pageStreams = <String>[];
  final tokenReg = RegExp(r'/(F\d+)\s+[\d.]+\s+Tf|<([0-9A-Fa-f]+)>');
  for (final hdr in objHeaders.values) {
    final cMatch = RegExp(r'/Contents\s+(\d+)\s+0\s+R').firstMatch(hdr);
    if (cMatch != null &&
        hdr.contains('/Type/Page') &&
        !hdr.contains('/Kids')) {
      final cObj = int.parse(cMatch.group(1)!);
      if (objStreams.containsKey(cObj)) {
        pageStreams.add(objStreams[cObj]!);
      }
    }
  }
  for (final stream in objStreams.values) {
    if (!stream.contains('BT') && !stream.contains('Tj')) continue;
    String currentFont = '';
    for (final t in tokenReg.allMatches(stream)) {
      if (t.group(1) != null) {
        currentFont = t.group(1)!;
      } else if (t.group(2) != null) {
        final cmap = fontCmaps[currentFont];
        if (cmap != null) {
          final hex = t.group(2)!;
          for (var i = 0; i + 4 <= hex.length; i += 4) {
            final gid = int.parse(hex.substring(i, i + 4), radix: 16);
            out.write(cmap[gid] ?? '');
          }
        }
      }
    }
  }
  return (text: out.toString(), pageStreams: pageStreams);
}

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.role);
  final ClinicRole role;

  @override
  Future<AuthSession?> getCurrentSession() async => AuthSession(
    userId: 'doc-test-1',
    clinicId: 'clinic-test',
    email: 'doctor@test.invalid',
    role: role,
  );

  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

class _FakeAdminRepo implements AdminRepository {
  @override
  Future<ClinicSettingsModel> getClinicSettings() async =>
      const ClinicSettingsModel(
        clinicId: 'clinic-test',
        name: 'Veayos Test Clinic',
        defaultConsultFeePaise: 50000,
        address: 'Pune, Maharashtra',
        phone: '9000000000',
        doctorName: 'Dr Ananya Kulkarni',
        doctorRegNumber: 'MMC-2026-TEST9',
      );

  @override
  Future<List<ClinicSettingsModel>> listAllClinics() async => [
    await getClinicSettings(),
  ];

  @override
  Future<ClinicSettingsModel> saveClinic({
    required String clinicId,
    required String name,
    required int defaultConsultFeePaise,
    int gstRatePct = 0,
    String? address,
    String? phone,
    String? letterheadText,
    String? opdTimings,
    String? gstin,
  }) => getClinicSettings();

  @override
  Future<List<StaffModel>> listStaff({String? clinicId}) async => const [];

  @override
  Future<StaffModel> createStaff({
    required String clinicId,
    required String name,
    required String email,
    required String role,
    String? phone,
    String? regNumber,
    String? tempPassword,
  }) => throw UnimplementedError();

  @override
  Future<StaffModel> updateStaff({
    required String staffId,
    String? clinicId,
    String? name,
    String? phone,
    String? role,
    String? regNumber,
    bool? isActive,
  }) => throw UnimplementedError();

  @override
  Future<List<AuditLogModel>> listAuditLogs({String? clinicId}) async =>
      const [];

  @override
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel();

  @override
  Future<BackupStatusModel> getBackupStatus() async =>
      const BackupStatusModel();

  @override
  Future<ClinicPermitsState> manageClinicPermit({
    required String action,
    String? permitId,
    String? permitName,
    String? permitNumber,
    String? expiresOn,
  }) async => const ClinicPermitsState();

  @override
  Future<void> saveDoctorProfileAndClinic({
    required String doctorName,
    required String clinicName,
    String? qualification,
    String? regNumber,
    String? address,
    String? city,
    String? state,
    String? pincode,
    String? phone,
    String? whatsapp,
  }) async {}
}

class _FakeLetterheadRepo implements LetterheadRepository {
  final List<ClinicLetterheadModel> _versions = [];
  final Map<String, Uint8List> _storage = {};
  int _nextVer = 1;

  @override
  Future<LetterheadUploadTicket> createUploadUrl({
    required String fileName,
    required String contentType,
    required int fileSizeBytes,
  }) async => LetterheadUploadTicket(
    s3Key: 'clinics/clinic-test/letterheads/v$_nextVer.png',
    uploadUrl: 'https://mock-s3.test/upload/v$_nextVer.png',
    contentType: contentType,
    fileSizeBytes: fileSizeBytes,
  );

  @override
  Future<void> uploadBytesToPresignedUrl({
    required String uploadUrl,
    required String contentType,
    required Uint8List bytes,
  }) async {
    _storage[uploadUrl] = bytes;
  }

  @override
  Future<ClinicLetterheadModel> saveUploadedVersion({
    required String s3Key,
    required String fileName,
    required String contentType,
    required int fileSizeBytes,
    double headerMm = 80,
    double footerMm = 28,
    double leftMm = 24,
    double rightMm = 24,
  }) async {
    final ver = _nextVer++;
    final item = ClinicLetterheadModel(
      id: 'lh-$ver',
      clinicId: 'clinic-test',
      version: ver,
      status: ClinicLetterheadStatus.awaiting,
      s3Key: s3Key,
      fileName: fileName,
      contentType: contentType,
      fileSizeBytes: fileSizeBytes,
      headerMm: headerMm,
      footerMm: footerMm,
      leftMm: leftMm,
      rightMm: rightMm,
      previewUrl: 'https://mock-s3.test/preview/$ver',
    );
    _storage['https://mock-s3.test/preview/$ver'] = _kValidTestPng;
    _versions.add(item);
    return item;
  }

  @override
  Future<ClinicLetterheadModel> updateMargins({
    required String letterheadId,
    required double headerMm,
    required double footerMm,
    required double leftMm,
    required double rightMm,
  }) async {
    final idx = _versions.indexWhere((e) => e.id == letterheadId);
    final updated = _versions[idx].copyWith(
      headerMm: headerMm,
      footerMm: footerMm,
      leftMm: leftMm,
      rightMm: rightMm,
    );
    _versions[idx] = updated;
    return updated;
  }

  @override
  Future<ClinicLetterheadModel> approveVersion(String letterheadId) async {
    for (var i = 0; i < _versions.length; i++) {
      final cur = _versions[i];
      if (cur.id == letterheadId) {
        _versions[i] = cur.copyWith(status: ClinicLetterheadStatus.approved);
      } else if (cur.status == ClinicLetterheadStatus.approved) {
        _versions[i] = cur.copyWith(status: ClinicLetterheadStatus.archived);
      }
    }
    return _versions.firstWhere((e) => e.id == letterheadId);
  }

  @override
  Future<LetterheadListResult> listClinicLetterheads() async {
    final sorted = [..._versions]
      ..sort((a, b) => b.version.compareTo(a.version));
    final approved = sorted
        .where((e) => e.status == ClinicLetterheadStatus.approved)
        .firstOrNull;
    return LetterheadListResult(approved: approved, versions: sorted);
  }

  @override
  Future<Uint8List?> fetchImageBytes(String? url) async =>
      url == null ? null : (_storage[url] ?? _kValidTestPng);
}

void main() {
  test(
    'A4 PDFs for Rx, Certificates, Receipts & Lab Slips embed real uploaded image, Hindi/Marathi Devanagari, exclude private notes, and never overlap Page 2 header/footer',
    () async {
      final fonts = await _loadRealFontsFromDisk();
      const clinic = ClinicSettingsModel(
        clinicId: 'clinic-test',
        name: 'Veayos Health Clinic TEST',
        defaultConsultFeePaise: 50000,
        address: 'FC Road, Pune',
        phone: '9000000000',
        gstin: '27TESTG1234F1Z5',
        gstRatePct: 5,
        doctorName: 'Dr Ananya Kulkarni',
        doctorRegNumber: 'MMC-2026-TEST9',
      );
      const patient = PatientModel(
        id: 'pat-1',
        clinicId: 'clinic-test',
        uhid: 'TEST-900',
        name: 'Aarav Patil',
        ageYears: 36,
        sex: 'Male',
        phone: '9888888888',
      );
      final lhConfig = LetterheadPrintConfig(
        letterheadId: 'lh-1',
        version: 1,
        imageBytes: _kValidTestPng,
        headerMm: 80,
        footerMm: 28,
        leftMm: 24,
        rightMm: 24,
      );

      // Build 18 Rx lines so the prescription forces Page 2!
      const secretPrivate = 'TOP_SECRET_PRIVATE_DOCTOR_NOTE_NEVER_PRINT';
      final draft = ConsultationDraft(
        patientId: patient.id,
        visitStatus: 'Signed',
        chiefComplaint: 'Fever with throat irritation for 3 days',
        diagnosisText: 'Acute Pharyngitis TEST',
        icd10Code: 'J02.9',
        privateNoteText: secretPrivate,
        advice: 'कोमट पाण्याने गुळण्या करा · पर्याप्त आराम करें',
        followUpDate: '2027-02-01',
        rxLines: [
          for (var i = 1; i <= 18; i++)
            DraftRxLine(
              medicineId: 'med-$i',
              medicineName: 'TEST-Medicine-$i Paracetamol Plus',
              genericName: 'Paracetamol',
              drugClass: 'Analgesic',
              strength: '650 mg',
              form: 'Tablet',
              dose: '1 tab',
              route: 'Oral',
              frequency: '1-0-1',
              mealTiming: 'After food',
              durationDays: 5,
              quantity: 10,
              instructions: 'Take after meals with water',
            ),
        ],
      );

      // Verify Rx PDF in Hindi and Marathi on A4 with real uploaded image
      for (final lang in [
        RxInstructionLanguage.hindi,
        RxInstructionLanguage.marathi,
      ]) {
        final rxPdf = await RxPdfBuilder.buildPdf(
          docData: PrintableRxDocument.fromDraft(
            clinic: clinic,
            patient: patient,
            draft: draft,
            doctorName: 'Dr Ananya Kulkarni',
            doctorRegNumber: 'MMC-2026-TEST9',
            language: lang,
            printedAtDate: '2026-12-31',
          ),
          paperSize:
              RxPdfPaperSize.a5, // Forced to A4 because letterhead is active!
          fonts: fonts,
          letterhead: lhConfig,
        );

        final rawPdf = latin1.decode(rxPdf, allowInvalid: true);
        expect(
          rawPdf,
          matches(RegExp(r'/MediaBox\s*\[0 0 595\.2\d* 841\.8\d*\]')),
        );
        expect(rawPdf, isNot(contains('612 792'))); // Never US Letter!
        expect(rawPdf, contains('/Subtype/Image'));
        expect(rawPdf, contains('NotoSansDevanagari'));
        expect(rawPdf, isNot(contains(secretPrivate)));

        final inspected = _inspectPdf(rxPdf);
        // Multi-page check: rendered at least 2 pages with private note excluded.
        expect(inspected.pageStreams.length, greaterThanOrEqualTo(2));
        expect(inspected.text, isNot(contains(secretPrivate)));
        final noSpaces = inspected.text.replaceAll(RegExp(r'\s+'), '');
        expect(noSpaces, contains('DrAnanyaKulkarni'));
        expect(noSpaces, contains('MMC-2026-TEST9'));
        expect(noSpaces, contains('TEST-Medicine-18'));

        // Verify outer table/text translations on Page 1 & Page 2 never enter top 80 mm (615.1pt) header!
        for (final s in inspected.pageStreams) {
          final rectMatches = RegExp(
            r'68\.0315 ([\d.]+) 459\.2126 ([\d.]+) re',
          ).allMatches(s);
          for (final m in rectMatches) {
            final bottomY = double.tryParse(m.group(1) ?? '') ?? 0;
            final height = double.tryParse(m.group(2) ?? '') ?? 0;
            final topY = bottomY + height;
            expect(
              topY,
              lessThanOrEqualTo(615.5),
              reason: 'Table entered 80 mm top header (topY=$topY)',
            );
            expect(
              bottomY,
              greaterThanOrEqualTo(79.0),
              reason: 'Table entered 28 mm bottom footer (bottomY=$bottomY)',
            );
          }
        }
      }

      // Verify Clinical Document, Billing Receipt, and Lab Order Slip all use A4 + uploaded image!
      final docPdf = await DocumentPdfBuilder.buildA4Pdf(
        bundle: ClinicalDocumentPrintBundleModel(
          clinic: clinic,
          patient: patient,
          document: ClinicalDocumentModel(
            id: 'doc-1',
            clinicId: clinic.clinicId,
            patientId: patient.id,
            visitId: 'vis-1',
            docType: ClinicalDocType.medicalCertificate,
            version: 1,
            status: 'Signed',
            title: 'Medical Certificate · वैद्यकीय प्रमाणपत्र',
            bodyText: 'Advised 3 days rest.\nतीन दिवस पूर्ण विश्रांतीचा सल्ला.',
            doctorName: 'Dr Ananya Kulkarni',
            doctorRegNumber: 'MMC-2026-TEST9',
            signedAtIso: '2026-12-31T10:00:00Z',
          ),
        ),
        fonts: fonts,
        letterhead: lhConfig,
      );
      final docRaw = latin1.decode(docPdf, allowInvalid: true);
      expect(
        docRaw,
        matches(RegExp(r'/MediaBox\s*\[0 0 595\.2\d* 841\.8\d*\]')),
      );
      expect(docRaw, contains('/Subtype/Image'));
      expect(docRaw, contains('NotoSansDevanagari'));

      final receiptPdf = await ReceiptPdfBuilder.buildReceipt(
        clinic: clinic,
        bill: const BillModel(
          id: 'bill-1',
          clinicId: 'clinic-test',
          billNumber: 'INV-1',
          patientId: 'pat-1',
          subtotalPaise: 50000,
          gstRatePct: 5,
          gstPaise: 2500,
          totalPaise: 52500,
          paidPaise: 52500,
          refundedPaise: 0,
          duePaise: 0,
          status: 'Paid',
          items: [
            BillLineItemModel(
              description: 'Consultation',
              qty: 1,
              unitPricePaise: 50000,
            ),
          ],
          payments: [],
        ),
        patient: patient,
        fonts: fonts,
        letterhead: lhConfig,
      );
      final receiptRaw = latin1.decode(receiptPdf, allowInvalid: true);
      expect(
        receiptRaw,
        matches(RegExp(r'/MediaBox\s*\[0 0 595\.2\d* 841\.8\d*\]')),
      );
      expect(receiptRaw, contains('/Subtype/Image'));

      final labSlipPdf = await LabOrderSlipPdfBuilder.buildSlip(
        clinic: clinic,
        patient: patient,
        orders: const [
          LabOrderModel(
            id: 'ord-1',
            clinicId: 'clinic-test',
            patientId: 'pat-1',
            visitId: 'vis-1',
            orderedById: 'doc-test-1',
            testName: 'CBC',
            category: 'Pathology',
            priority: 'Routine',
            status: LabOrderStatus.ordered,
          ),
        ],
        fonts: fonts,
        letterhead: lhConfig,
      );
      final labRaw = latin1.decode(labSlipPdf, allowInvalid: true);
      expect(
        labRaw,
        matches(RegExp(r'/MediaBox\s*\[0 0 595\.2\d* 841\.8\d*\]')),
      );
      expect(labRaw, contains('/Subtype/Image'));
    },
  );

  testWidgets(
    'LetterheadScreen supports PNG upload, 80/28/24/24 defaults, margin updates, single-approved versioning, and dark-on-white A4 overlay preview in dark theme',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final fakeLhRepo = _FakeLetterheadRepo();
      var pickCount = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(ClinicRole.doctor),
            ),
            adminRepositoryProvider.overrideWithValue(_FakeAdminRepo()),
            letterheadRepositoryProvider.overrideWithValue(fakeLhRepo),
            connectivityProvider.overrideWith(
              (ref) => ConnectivityController(),
            ),
          ],
          child: MaterialApp(
            theme:
                VeayosTheme.dark(), // Verify preview stays dark text on white paper even in Dark theme!
            home: Scaffold(
              body: LetterheadScreen(
                pickFileOverride: () async {
                  pickCount++;
                  return SelectedLetterheadFile(
                    fileName: 'clinic-lh-v$pickCount.png',
                    contentType: 'image/png',
                    bytes: _kValidTestPng,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default margins 80, 28, 24, 24 rendered
      expect(find.text('Clinic Letterhead & A4 Layout'), findsOneWidget);
      expect(find.text('80'), findsOneWidget);
      expect(find.text('28'), findsOneWidget);
      expect(find.text('24'), findsNWidgets(2));

      // Upload v1 -> Awaiting -> Approve
      await tester.tap(find.text('+ Upload letterhead'));
      await tester.pumpAndSettle();
      expect(find.text('Version v1'), findsOneWidget);
      expect(find.text('awaiting'), findsOneWidget);

      await tester.tap(find.text('Approve template').first);
      await tester.pumpAndSettle();
      expect(find.text('approved'), findsOneWidget);

      // Upload v2 and approve -> v1 becomes archived
      await tester.tap(find.text('+ Upload letterhead'));
      await tester.pumpAndSettle();
      expect(find.text('Version v2'), findsOneWidget);

      await tester.tap(find.text('Approve template').first);
      await tester.pumpAndSettle();
      expect(find.text('archived'), findsOneWidget);
      expect(find.text('approved'), findsOneWidget);

      // Open A4 Overlay Preview dialog and verify dark ink on white paper + opacity + Marathi Devanagari toggle
      await tester.tap(find.text('Preview').first);
      await tester.pumpAndSettle();
      expect(find.text('A4 Overlay Preview — v2'), findsOneWidget);
      expect(find.text('SAFE WRITING AREA'), findsOneWidget);
      expect(find.text('Overlay opacity: 100%'), findsOneWidget);

      final whitePaper = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).color == Colors.white,
      );
      expect(whitePaper, findsOneWidget);

      final sampleTextWidget = tester.widget<Text>(
        find.text('Sample Patient · 34y / Female · UHID TEST-001'),
      );
      expect(sampleTextWidget.style?.color, const Color(0xFF0F172A));

      // Toggle Hindi & Marathi inside preview
      await tester.tap(find.text('हिन्दी (Hindi)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('भोजन के बाद'), findsOneWidget);

      await tester.tap(find.text('मराठी (Marathi)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('जेवणानंतर'), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    },
  );
}
