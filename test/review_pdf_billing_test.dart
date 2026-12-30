// File: test/review_pdf_billing_test.dart
// Purpose: Tests for Review screen, A4/A5 PDF generation, private note exclusion, Devanagari glyph coverage, and Billing UI/PDF.

import 'dart:convert';
import 'dart:io';

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:allopathy_veayos/core/widgets/veayos_widgets.dart';
import 'package:allopathy_veayos/features/admin/data/admin_repository.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/admin/domain/branch_models.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/billing/data/billing_repository.dart';
import 'package:allopathy_veayos/features/billing/data/receipt_pdf_builder.dart';
import 'package:allopathy_veayos/features/billing/domain/billing_models.dart';
import 'package:allopathy_veayos/features/billing/presentation/billing_screen.dart';
import 'package:allopathy_veayos/features/consultation/data/consultation_repository.dart';
import 'package:allopathy_veayos/features/consultation/data/encrypted_draft_store.dart';
import 'package:allopathy_veayos/features/consultation/data/medicine_master.dart';
import 'package:allopathy_veayos/features/consultation/data/rx_pdf_builder.dart';
import 'package:allopathy_veayos/features/consultation/data/rx_phrase_catalog.dart';
import 'package:allopathy_veayos/features/consultation/domain/consultation_models.dart';
import 'package:allopathy_veayos/features/consultation/presentation/consultation_review_screen.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:allopathy_veayos/features/vitals/data/vitals_repository.dart';
import 'package:allopathy_veayos/features/vitals/domain/vitals_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show TtfParser;

/// Extracts rendered text from compressed `dart_pdf` CID-TTF PDFs using per-font `/ToUnicode` CMaps.
String _extractPdfStreamText(Uint8List pdfBytes) {
  final raw = latin1.decode(pdfBytes, allowInvalid: true);
  final objStreams = <int, String>{};
  final objHeaders = <int, String>{};

  // Match PDF indirect objects by byte-safe Latin-1 index (1:1 byte-to-char mapping).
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
          final decoded = zlib.decode(slice);
          objStreams[objNum] = latin1.decode(decoded, allowInvalid: true);
        } catch (_) {
          objStreams[objNum] = latin1.decode(slice, allowInvalid: true);
        }
      }
    }
  }

  // Parse `/ToUnicode` CMap objects (`beginbfchar` and `beginbfrange`).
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

  final out = StringBuffer(raw);
  final tokenReg = RegExp(r'/(F\d+)\s+[\d.]+\s+Tf|<([0-9A-Fa-f]+)>');
  for (final stream in objStreams.values) {
    out.write(stream);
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
  return out.toString();
}

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo([this.role = ClinicRole.doctor]);
  final ClinicRole role;

  @override
  Future<AuthSession?> getCurrentSession() async => AuthSession(
    userId: 'user-1',
    email: '${role.name}@clinic-a.veayos.test',
    clinicId: 'clinic-a',
    role: role,
  );
  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async => (await getCurrentSession())!;
  @override
  Future<void> signOut() async {}
}

class _FakeAdminRepo implements AdminRepository {
  @override
  Future<ClinicSettingsModel> getClinicSettings({String? branchId}) async =>
      const ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Shreeji Clinic TEST',
        defaultConsultFeePaise: 50000,
        gstRatePct: 5,
        gstin: '27TESTG1234F1Z5',
        address: '12 Test Road, Bhopal',
        phone: '9876500000',
        doctorName: 'Dr Test Mehta',
        doctorRegNumber: 'MP/2026/TEST1',
      );
  @override
  Future<List<BranchModel>> listMyBranches({String? clinicId}) async =>
      const [];
  @override
  Future<List<BranchModel>> listClinicBranches({String? clinicId}) async =>
      const [];
  @override
  Future<BranchModel> saveBranch({
    String? id,
    required String clinicId,
    required String name,
    required String code,
    String? address,
    String? phone,
    String? opdTimings,
    bool isDefault = false,
    bool isActive = true,
  }) => throw UnimplementedError();
  @override
  Future<List<ClinicSettingsModel>> listAllClinics() async => const [];
  @override
  Future<ClinicSettingsModel> saveClinic({
    required String clinicId,
    required String name,
    required int defaultConsultFeePaise,
    int gstRatePct = 0,
    String? branchName,
    String? address,
    String? phone,
    String? letterheadText,
    String? opdTimings,
    String? gstin,
  }) => throw UnimplementedError();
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
    List<String> assignedBranchIds = const [],
    String? defaultBranchId,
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
    List<String>? assignedBranchIds,
    String? defaultBranchId,
  }) => throw UnimplementedError();
  @override
  Future<List<AuditLogModel>> listAuditLogs({
    String? clinicId,
    String? branchId,
  }) async => const [];
  @override
  Future<ClinicReportModel> getClinicReports({
    String? clinicId,
    String? branchId,
    String? fromDate,
    String? toDate,
  }) async => const ClinicReportModel();
  @override
  Future<BackupStatusModel> getBackupStatus() async =>
      const BackupStatusModel();
}

class _FakePatientRepo implements PatientRepository {
  @override
  Future<List<PatientModel>> listPatients() async => const [
    PatientModel(
      id: 'pat-1',
      clinicId: 'clinic-a',
      uhid: 'TEST-001',
      name: 'Test Patient',
      ageYears: 34,
      sex: 'Female',
      phone: '9000000001',
    ),
  ];
  @override
  Future<PatientClinicalHistory> getClinicalHistory(String patientId) async =>
      const PatientClinicalHistory();
  @override
  Future<PatientModel> createPatient({
    required String uhid,
    required String name,
    required int ageYears,
    required String sex,
    required String phone,
    String? address,
    String? emergencyContact,
    String? abhaNumber,
    bool consentAccepted = true,
  }) => throw UnimplementedError();
  @override
  Future<void> addAllergy({
    required String patientId,
    required String allergen,
    required String type,
    required String severity,
  }) => throw UnimplementedError();
  @override
  Future<void> addChronicCondition({
    required String patientId,
    required String conditionName,
    required String status,
  }) => throw UnimplementedError();
  @override
  Future<void> addFamilyHistory({
    required String patientId,
    required String relation,
    required String condition,
  }) => throw UnimplementedError();
  @override
  Future<void> addCurrentMedicine({
    required String patientId,
    required String medicineName,
    required String dose,
    required String frequency,
  }) => throw UnimplementedError();
  @override
  Future<PatientModel> updatePatient({
    required String patientId,
    String? uhid,
    String? name,
    int? ageYears,
    String? sex,
    String? phone,
    String? address,
    String? emergencyContact,
    String? abhaNumber,
  }) => throw UnimplementedError();
  @override
  Future<void> addPastHistory({
    required String patientId,
    required String category,
    required String description,
    String? yearOrDate,
    String? notes,
  }) async {}
}

class _FakeVitalsRepo implements VitalsRepository {
  @override
  Future<List<VitalsModel>> getVitalsHistory(String patientId) async =>
      const [];
  @override
  Future<VitalsModel> recordVitals({
    required String patientId,
    int? bpSystolic,
    int? bpDiastolic,
    int? pulseBpm,
    double? tempF,
    int? spo2Pct,
    double? weightKg,
    double? heightCm,
    double? bloodSugarMgDl,
    String? sugarType,
  }) => throw UnimplementedError();
}

class _FakeConsultRepo implements ConsultationRepository {
  @override
  Future<List<PrescriptionTemplateModel>> listTemplates() async => const [];
  @override
  Future<List<MedicineMasterItem>> listMedicines() async =>
      kLabelledTestMedicines;
  @override
  Future<ConsultationDraft> saveDraftRemote(ConsultationDraft draft) async =>
      draft.copyWith(visitId: 'visit-1', queuedForSync: false);
  @override
  Future<PrescriptionTemplateModel> saveTemplate({
    required String name,
    required String advice,
    required List<DraftRxLine> items,
  }) => throw UnimplementedError();
  @override
  Future<void> signVisitRemote(String visitId) async {}
  @override
  Future<void> createAndSignPrescription({
    required String visitId,
    required String patientId,
    required List<DraftRxLine> items,
    String? allergyOverrideReason,
  }) async {}
  @override
  Future<Map<String, dynamic>> getVisitBundle(String visitId) async => const {};
}

class _FakeBillingRepo implements BillingRepository {
  final List<BillModel> bills = [];

  @override
  Future<List<BillModel>> listBills() async => [...bills];

  @override
  Future<BillModel> createBill({
    required String patientId,
    required List<BillLineItemModel> items,
    String? visitId,
    String? dispenseId,
  }) async {
    const gstPct = 5;
    var sub = 0;
    var gst = 0;
    for (final it in items) {
      final lineSub = it.qty * it.unitPricePaise - it.discountPaise;
      sub += lineSub;
      gst += ((lineSub * gstPct) / 100).round();
    }
    final bill = BillModel(
      id: 'bill-${bills.length + 1}',
      clinicId: 'clinic-a',
      patientId: patientId,
      billNumber: 'INV-TEST-1',
      clinicGstin: '27TESTG1234F1Z5',
      gstRatePct: gstPct,
      subtotalPaise: sub,
      gstPaise: gst,
      totalPaise: sub + gst,
      paidPaise: 0,
      refundedPaise: 0,
      duePaise: sub + gst,
      status: 'Unpaid',
      items: items,
      payments: const [],
    );
    bills.add(bill);
    return bill;
  }

  @override
  Future<void> recordPayment({
    required String billId,
    required String mode,
    required int amountPaise,
    String? referenceNumber,
  }) async {
    final idx = bills.indexWhere((b) => b.id == billId);
    final old = bills[idx];
    final nextPaid = old.paidPaise + amountPaise;
    final nextDue = old.duePaise - amountPaise;
    bills[idx] = BillModel(
      id: old.id,
      clinicId: old.clinicId,
      patientId: old.patientId,
      billNumber: old.billNumber,
      clinicGstin: old.clinicGstin,
      gstRatePct: old.gstRatePct,
      subtotalPaise: old.subtotalPaise,
      gstPaise: old.gstPaise,
      totalPaise: old.totalPaise,
      paidPaise: nextPaid,
      refundedPaise: old.refundedPaise,
      duePaise: nextDue,
      status: nextDue == 0 ? 'Paid' : 'Partial',
      items: old.items,
      payments: [
        ...old.payments,
        PaymentRecordModel(
          id: 'pay-1',
          billId: billId,
          type: 'Payment',
          mode: mode,
          amountPaise: amountPaise,
          recordedAt: '2026-12-29T18:00:00Z',
          receiptNumber: 'RCPT-1',
          referenceNumber: referenceNumber,
        ),
      ],
    );
  }

  @override
  Future<void> recordRefund({
    required String billId,
    required String mode,
    required int amountPaise,
    required String reason,
    String? referenceNumber,
  }) async {
    final idx = bills.indexWhere((b) => b.id == billId);
    final old = bills[idx];
    final nextRef = old.refundedPaise + amountPaise;
    bills[idx] = BillModel(
      id: old.id,
      clinicId: old.clinicId,
      patientId: old.patientId,
      billNumber: old.billNumber,
      clinicGstin: old.clinicGstin,
      gstRatePct: old.gstRatePct,
      subtotalPaise: old.subtotalPaise,
      gstPaise: old.gstPaise,
      totalPaise: old.totalPaise,
      paidPaise: old.paidPaise,
      refundedPaise: nextRef,
      duePaise: old.duePaise,
      status: nextRef >= old.paidPaise ? 'Refunded' : old.status,
      items: old.items,
      payments: [
        ...old.payments,
        PaymentRecordModel(
          id: 'ref-1',
          billId: billId,
          type: 'Refund',
          mode: mode,
          amountPaise: amountPaise,
          recordedAt: '2026-12-29T18:05:00Z',
          receiptNumber: 'RFND-1',
          reason: reason,
        ),
      ],
    );
  }
}

class _SwitchableAuthRepo implements AuthRepository {
  AuthSession? active = const AuthSession(
    userId: 'doc-a',
    email: 'doctor@clinic-a.veayos.test',
    clinicId: 'clinic-a',
    role: ClinicRole.doctor,
  );
  @override
  Future<AuthSession?> getCurrentSession() async => active;
  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    active = AuthSession(
      userId: 'doc-b',
      email: email,
      clinicId: 'clinic-b',
      role: ClinicRole.doctor,
    );
    return active!;
  }

  @override
  Future<void> signOut() async {
    active = null;
  }
}

class _ClinicScopedPatientRepo extends _FakePatientRepo {
  _ClinicScopedPatientRepo(this._auth);
  final _SwitchableAuthRepo _auth;

  @override
  Future<List<PatientModel>> listPatients() async {
    final c = _auth.active?.clinicId;
    if (c == 'clinic-a') {
      return const [
        PatientModel(
          id: 'p-a',
          clinicId: 'clinic-a',
          uhid: 'A-1',
          name: 'Clinic A Patient',
          ageYears: 30,
          sex: 'Female',
          phone: '9000000001',
        ),
      ];
    }
    if (c == 'clinic-b') {
      return const [
        PatientModel(
          id: 'p-b',
          clinicId: 'clinic-b',
          uhid: 'B-1',
          name: 'Clinic B Patient',
          ageYears: 40,
          sex: 'Male',
          phone: '9000000002',
        ),
      ];
    }
    return const [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'A4 & A5 PDFs include clinic letterhead, doctor reg, patient, Rx & NEVER contain private notes',
    () async {
      const secretPrivateNote = 'PRIVATE_CONFIDENTIAL_DOCTOR_NOTE_987654';
      const clinic = ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Shreeji Clinic TEST',
        branchName: 'Bhopal OPD',
        address: '12 Test Street',
        phone: '9876500000',
        defaultConsultFeePaise: 50000,
      );
      const patient = PatientModel(
        id: 'pat-1',
        clinicId: 'clinic-a',
        uhid: 'TEST-001',
        name: 'Test Patient',
        ageYears: 34,
        sex: 'Female',
        phone: '9000000001',
      );
      const draft = ConsultationDraft(
        patientId: 'pat-1',
        chiefComplaint: 'Fever for 3 days',
        diagnosisText: 'Acute viral fever',
        icd10Code: 'TEST-B34',
        advice: 'Rest well and stay hydrated.',
        followUpDate: '2027-01-03',
        privateNoteText: secretPrivateNote,
        rxLines: [
          DraftRxLine(
            medicineId: 'test-med-para',
            medicineName: 'TEST-Crocin 650',
            genericName: 'Paracetamol',
            drugClass: 'Analgesic',
            strength: '650 mg',
            form: 'Tablet',
            dose: '650 mg',
            route: 'Oral',
            frequency: '1-0-1',
            mealTiming: 'After food',
            durationDays: 3,
            quantity: 6,
          ),
        ],
      );

      final docData = PrintableRxDocument.fromDraft(
        clinic: clinic,
        patient: patient,
        draft: draft,
        doctorName: 'Dr Test Mehta',
        doctorRegNumber: 'MP/2026/TEST1',
        language: RxInstructionLanguage.english,
        printedAtDate: '2026-12-29',
      );

      for (final size in [RxPdfPaperSize.a4, RxPdfPaperSize.a5]) {
        final bytes = await RxPdfBuilder.buildPdf(
          docData: docData,
          paperSize: size,
        );
        expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');

        final extracted = _extractPdfStreamText(bytes);
        final noSpaces = extracted.replaceAll(RegExp(r'\s+'), '');
        expect(noSpaces, contains('ShreejiClinicTEST'));
        expect(noSpaces, contains('DrTestMehta'));
        expect(noSpaces, contains('MP/2026/TEST1'));
        expect(noSpaces, contains('TEST-001'));
        expect(noSpaces, contains('Acuteviralfever'));
        expect(noSpaces, contains('TEST-Crocin650'));
        expect(noSpaces, contains('2027-01-03'));
        // CRITICAL SAFETY CHECK: Private notes must NEVER appear in A4 or A5 PDF output.
        expect(extracted, isNot(contains(secretPrivateNote)));
        expect(noSpaces, isNot(contains(secretPrivateNote)));
      }
    },
  );

  test(
    'Fixed EN/HI/MR phrases never machine-translate free text and NotoSansDevanagari covers all Devanagari glyphs',
    () async {
      final hi = RxPhraseCatalog.formatDosageInstruction(
        language: RxInstructionLanguage.hindi,
        frequency: '1-0-1',
        mealTiming: 'After food',
        route: 'Oral',
        durationDays: 5,
        customInstructions: 'Untranslated Custom Note',
      );
      final mr = RxPhraseCatalog.formatDosageInstruction(
        language: RxInstructionLanguage.marathi,
        frequency: '1-0-1',
        mealTiming: 'After food',
        route: 'Oral',
        durationDays: 5,
        customInstructions: 'Untranslated Custom Note',
      );
      expect(hi, contains('सुबह १ और रात को १ खुराक लें'));
      expect(hi, contains('Untranslated Custom Note'));
      expect(mr, contains('सकाळी १ आणि रात्री १ मात्रा घ्या'));
      expect(mr, contains('Untranslated Custom Note'));

      final devaBytes = await rootBundle.load(
        'assets/fonts/NotoSansDevanagari-Regular.ttf',
      );
      final charToGlyph = TtfParser(devaBytes).charToGlyphIndexMap;

      // Collect every Devanagari character (U+0900..U+097F) in fixed Hindi & Marathi phrases.
      final allStrings = <String>[
        for (final m in RxPhraseCatalog.frequencies.values) ...[
          m[RxInstructionLanguage.hindi]!,
          m[RxInstructionLanguage.marathi]!,
        ],
        for (final m in RxPhraseCatalog.mealTimings.values) ...[
          m[RxInstructionLanguage.hindi]!,
          m[RxInstructionLanguage.marathi]!,
        ],
        for (final m in RxPhraseCatalog.routes.values) ...[
          m[RxInstructionLanguage.hindi]!,
          m[RxInstructionLanguage.marathi]!,
        ],
        for (final m in RxPhraseCatalog.fixedAdvicePresets) ...[
          m[RxInstructionLanguage.hindi]!,
          m[RxInstructionLanguage.marathi]!,
        ],
      ];

      for (final s in allStrings) {
        for (final rune in s.runes) {
          if (rune >= 0x0900 && rune <= 0x097F) {
            expect(
              charToGlyph[rune] ?? 0,
              greaterThan(0),
              reason:
                  'Missing Devanagari glyph for U+${rune.toRadixString(16)} in "$s"',
            );
          }
        }
      }

      // Also build Hindi & Marathi PDFs and confirm NotoSansDevanagari font is embedded.
      const clinic = ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Shreeji Clinic TEST',
        defaultConsultFeePaise: 50000,
      );
      const patient = PatientModel(
        id: 'pat-1',
        clinicId: 'clinic-a',
        uhid: 'TEST-001',
        name: 'Test Patient',
        ageYears: 34,
        sex: 'Female',
        phone: '9000000001',
      );
      const draft = ConsultationDraft(
        patientId: 'pat-1',
        diagnosisText: 'Test',
        rxLines: [
          DraftRxLine(
            medicineId: 'test-med-para',
            medicineName: 'TEST-Crocin 650',
            genericName: 'Paracetamol',
            drugClass: 'Analgesic',
            dose: '650 mg',
            frequency: '1-0-1',
            durationDays: 5,
            quantity: 10,
          ),
        ],
      );

      for (final lang in [
        RxInstructionLanguage.hindi,
        RxInstructionLanguage.marathi,
      ]) {
        final pdfBytes = await RxPdfBuilder.buildPdf(
          docData: PrintableRxDocument.fromDraft(
            clinic: clinic,
            patient: patient,
            draft: draft,
            doctorName: 'Dr Test Mehta',
            doctorRegNumber: 'MP/2026/TEST1',
            language: lang,
          ),
          paperSize: RxPdfPaperSize.a5,
        );
        final rawText = latin1.decode(pdfBytes, allowInvalid: true);
        expect(rawText, contains('NotoSansDevanagari'));
      }
    },
  );

  testWidgets(
    'ConsultationReviewScreen renders clinic letterhead, excludes private note, and switches A4/A5 & EN/HI/MR',
    (WidgetTester tester) async {
      final kv = InMemorySecureKvStore();
      final store = EncryptedDraftStore(kv);
      await store.saveDraft(
        'clinic-a',
        const ConsultationDraft(
          patientId: 'pat-1',
          diagnosisText: 'Viral Fever TEST',
          privateNoteText: 'PRIVATE_SHOULD_NEVER_RENDER',
          advice: 'Stay hydrated.',
          followUpDate: '2027-01-05',
          rxLines: [
            DraftRxLine(
              medicineId: 'test-med-para',
              medicineName: 'TEST-Crocin 650',
              genericName: 'Paracetamol',
              drugClass: 'Analgesic',
              strength: '650 mg',
              form: 'Tablet',
              dose: '650 mg',
              route: 'Oral',
              frequency: '1-0-1',
              durationDays: 3,
              quantity: 6,
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
            adminRepositoryProvider.overrideWithValue(_FakeAdminRepo()),
            patientRepositoryProvider.overrideWithValue(_FakePatientRepo()),
            vitalsRepositoryProvider.overrideWithValue(_FakeVitalsRepo()),
            consultationRepositoryProvider.overrideWithValue(
              _FakeConsultRepo(),
            ),
            secureKvStoreProvider.overrideWithValue(kv),
            connectivityProvider.overrideWith((ref) {
              final c = ConnectivityController();
              c.setStateValue(VeayosConnectionState.online);
              return c;
            }),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(
              body: ConsultationReviewScreen(patientId: 'pat-1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Shreeji Clinic TEST'), findsOneWidget);
      expect(find.text('Reg. No: MP/2026/TEST1'), findsOneWidget);
      expect(find.textContaining('Viral Fever TEST'), findsOneWidget);
      expect(find.textContaining('PRIVATE_SHOULD_NEVER_RENDER'), findsNothing);

      await tester.tap(find.text('A5'));
      await tester.tap(find.text('हिन्दी (Hindi)'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('सुबह १ और रात को १ खुराक लें'),
        findsOneWidget,
      );
      expect(find.text('Sign & print (A5)'), findsOneWidget);
    },
  );

  testWidgets(
    'BillingScreen creates bill with clinic GST & consult fee, records Cash/UPI part payments and refunds',
    (WidgetTester tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;

      expect(formatPaise(50000), '₹500.00');
      expect(formatPaise(12550), '₹125.50');
      expect(formatPaise(-250), '-₹2.50');

      final billingRepo = _FakeBillingRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(ClinicRole.receptionist),
            ),
            adminRepositoryProvider.overrideWithValue(_FakeAdminRepo()),
            patientRepositoryProvider.overrideWithValue(_FakePatientRepo()),
            billingRepositoryProvider.overrideWithValue(billingRepo),
            connectivityProvider.overrideWith((ref) {
              final c = ConnectivityController();
              c.setStateValue(VeayosConnectionState.online);
              return c;
            }),
          ],
          child: MaterialApp(
            theme: VeayosTheme.light(),
            home: const Scaffold(body: BillingScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Clinic GSTIN & GST Rate chips appear.
      expect(find.text('GSTIN: 27TESTG1234F1Z5'), findsOneWidget);
      expect(find.text('GST Rate: 5%'), findsOneWidget);

      // Select patient and add default consult fee, then create bill.
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TEST-001 · Test Patient').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('+ Consult Fee (₹500.00)'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Bill'));
      await tester.pumpAndSettle();

      expect(billingRepo.bills.length, 1);
      expect(billingRepo.bills.first.totalPaise, 52500);
      expect(find.textContaining('INV-TEST-1'), findsOneWidget);
      expect(find.textContaining('Total ₹525.00'), findsOneWidget);

      // Record a UPI partial payment via repository flow & build Receipt PDF.
      await billingRepo.recordPayment(
        billId: billingRepo.bills.first.id,
        mode: 'UPI',
        amountPaise: 20000,
        referenceNumber: 'UTR-TEST-1',
      );
      await billingRepo.recordRefund(
        billId: billingRepo.bills.first.id,
        mode: 'Cash',
        amountPaise: 5000,
        reason: 'Overcharge test adjustment',
      );

      final receiptPdf = await ReceiptPdfBuilder.buildReceipt(
        clinic: await _FakeAdminRepo().getClinicSettings(),
        bill: billingRepo.bills.first,
        patient: (await _FakePatientRepo().listPatients()).first,
      );
      final receiptText = _extractPdfStreamText(receiptPdf);
      expect(receiptText, contains('27TESTG1234F1Z5'));
      expect(receiptText, contains('RCPT-1'));
      expect(receiptText, contains('RFND-1'));
    },
  );

  test(
    'patientListProvider clears stale clinic cache when signing out and signing into a different clinic',
    () async {
      final switchAuth = _SwitchableAuthRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(switchAuth),
          patientRepositoryProvider.overrideWithValue(
            _ClinicScopedPatientRepo(switchAuth),
          ),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(patientListProvider, (_, __) {});
      addTearDown(sub.close);

      await container.read(authControllerProvider.notifier).refresh();
      final listA = await container.read(patientListProvider.future);
      expect(listA.single.clinicId, 'clinic-a');

      await container.read(authControllerProvider.notifier).signOut();
      expect(await container.read(patientListProvider.future), isEmpty);

      await container
          .read(authControllerProvider.notifier)
          .signIn(email: 'doctor@clinic-b.veayos.test', password: 'pw');
      final listB = await container.read(patientListProvider.future);
      expect(listB.single.clinicId, 'clinic-b');
      expect(listB.single.name, 'Clinic B Patient');
    },
  );
}
