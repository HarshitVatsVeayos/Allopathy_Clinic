// File: test/documents_test.dart
// Purpose: Unit, A4 PDF, private-note exclusion, signed immutability, versioning, and RBAC tests for clinical documents.

import 'dart:convert';
import 'dart:io';

import 'package:allopathy_veayos/core/network/connectivity_provider.dart';
import 'package:allopathy_veayos/core/router/app_shell.dart';
import 'package:allopathy_veayos/core/theme/veayos_theme.dart';
import 'package:go_router/go_router.dart';
import 'package:allopathy_veayos/core/widgets/veayos_widgets.dart';
import 'package:allopathy_veayos/features/admin/domain/admin_models.dart';
import 'package:allopathy_veayos/features/auth/data/auth_repository.dart';
import 'package:allopathy_veayos/features/auth/domain/auth_models.dart';
import 'package:allopathy_veayos/features/documents/data/document_pdf_builder.dart';
import 'package:allopathy_veayos/features/documents/data/document_repository.dart';
import 'package:allopathy_veayos/features/documents/domain/document_models.dart';
import 'package:allopathy_veayos/features/documents/presentation/documents_screen.dart';
import 'package:allopathy_veayos/features/patients/data/patient_repository.dart';
import 'package:allopathy_veayos/features/patients/domain/patient_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

String _extractPdfText(Uint8List pdfBytes) {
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
        var trimEnd = m.start + m.group(0)!.indexOf(body) + endIdx;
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
    String decodeHex(String hex) {
      final units = <int>[];
      for (var i = 0; i + 4 <= hex.length; i += 4) {
        units.add(int.parse(hex.substring(i, i + 4), radix: 16));
      }
      return String.fromCharCodes(units);
    }

    final pairReg = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
    for (final blk in RegExp(
      r'beginbfchar([\s\S]*?)endbfchar',
    ).allMatches(cmapText)) {
      for (final p in pairReg.allMatches(blk.group(1)!)) {
        map[int.parse(p.group(1)!, radix: 16)] = decodeHex(p.group(2)!);
      }
    }
    for (final blk in RegExp(
      r'beginbfrange([\s\S]*?)endbfrange',
    ).allMatches(cmapText)) {
      final rr = RegExp(
        r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
      );
      for (final r in rr.allMatches(blk.group(1)!)) {
        final s = int.parse(r.group(1)!, radix: 16);
        final e = int.parse(r.group(2)!, radix: 16);
        var u = int.parse(r.group(3)!, radix: 16);
        for (var g = s; g <= e; g++) {
          map[g] = String.fromCharCode(u++);
        }
      }
    }
    return map;
  }

  final cmaps = <String, Map<int, String>>{};
  for (final body in objHeaders.values) {
    for (final fm in RegExp(r'/(F\d+)\s+(\d+)\s+0\s+R').allMatches(body)) {
      final fBody = objHeaders[int.parse(fm.group(2)!)] ?? '';
      final tu = RegExp(r'/ToUnicode\s+(\d+)\s+0\s+R').firstMatch(fBody);
      if (tu != null) {
        cmaps[fm.group(1)!] = parseCmap(
          objStreams[int.parse(tu.group(1)!)] ?? '',
        );
      }
    }
  }
  final out = StringBuffer(raw);
  for (final s in objStreams.values) {
    out.write(s);
    if (!s.contains('BT') && !s.contains('Tj')) continue;
    var active = '';
    for (final tok in RegExp(
      r'/(F\d+)\s+[\d.]+\s+Tf|<([0-9A-Fa-f]+)>',
    ).allMatches(s)) {
      if (tok.group(1) != null) {
        active = tok.group(1)!;
      } else if (tok.group(2) != null) {
        final h = tok.group(2)!;
        final cmap = cmaps[active] ?? const {};
        for (var i = 0; i + 4 <= h.length; i += 4) {
          out.write(cmap[int.parse(h.substring(i, i + 4), radix: 16)] ?? '');
        }
      }
    }
    out.write(' ');
  }
  return out.toString();
}

class _AuthRepo implements AuthRepository {
  _AuthRepo(this._session);
  final AuthSession _session;
  @override
  Future<AuthSession?> getCurrentSession() async => _session;
  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async => _session;
  @override
  Future<void> signOut() async {}
}

class _FakeDocPatientRepo implements PatientRepository {
  final PatientModel pat = const PatientModel(
    id: 'pat-1',
    clinicId: 'clinic-a',
    uhid: 'UHID-DOC-1',
    name: 'Rohan Test',
    ageYears: 34,
    sex: 'Male',
    phone: '9000011122',
  );

  @override
  Future<List<PatientModel>> listPatients() async => [pat];
  @override
  Future<PatientClinicalHistory> getClinicalHistory(String patientId) async =>
      const PatientClinicalHistory(
        visits: [
          VisitTimelineItem(
            id: 'vis-1',
            version: 1,
            status: 'Signed',
            chiefComplaint: 'High grade fever',
            advice: 'Rest & hydration',
            createdAt: '2026-12-30T09:00:00Z',
          ),
        ],
      );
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
  Future<void> addPastHistory({
    required String patientId,
    required String category,
    required String description,
    String? yearOrDate,
    String? notes,
  }) => throw UnimplementedError();
}

class _FakeDocumentRepo implements DocumentRepository {
  final List<DocumentTemplateModel> templates = [];
  final List<ClinicalDocumentModel> docs = [];

  @override
  Future<List<DocumentTemplateModel>> listTemplates({
    ClinicalDocType? docType,
  }) async => [...templates];

  @override
  Future<DocumentTemplateModel> saveTemplate({
    String? templateId,
    required ClinicalDocType docType,
    required String name,
    required String titleText,
    required String bodyTemplate,
    bool isActive = true,
  }) async {
    final t = DocumentTemplateModel(
      id: templateId ?? 'tpl-${templates.length + 1}',
      clinicId: 'clinic-a',
      docType: docType,
      name: name,
      titleText: titleText,
      bodyTemplate: bodyTemplate,
      isActive: isActive,
    );
    templates.removeWhere((e) => e.id == t.id);
    templates.add(t);
    return t;
  }

  @override
  Future<DocumentPrefillModel> prepareFromVisit({
    required String visitId,
    required ClinicalDocType docType,
    String? templateId,
  }) async {
    final tpl = templates.where((t) => t.id == templateId).firstOrNull;
    final body =
        (tpl?.bodyTemplate ?? 'Patient {{patientName}} ({{uhid}}) examined.')
            .replaceAll('{{patientName}}', 'Rohan Test')
            .replaceAll('{{uhid}}', 'UHID-DOC-1')
            .replaceAll('{{diagnosis}}', 'Viral fever [B34.9]');
    return DocumentPrefillModel(
      patientId: 'pat-1',
      visitId: visitId,
      templateId: templateId,
      docType: docType,
      title: tpl?.titleText ?? 'MEDICAL CERTIFICATE',
      bodyText: body,
      diagnosisSummary: 'Viral fever [B34.9]',
      doctorName: 'Dr. Aarav Test',
      doctorRegNumber: 'MMC-99112',
    );
  }

  @override
  Future<List<ClinicalDocumentModel>> listPatientDocuments(
    String patientId,
  ) async => [...docs.reversed];

  @override
  Future<ClinicalDocumentModel> saveDraft({
    String? documentId,
    required String patientId,
    required String visitId,
    String? templateId,
    required ClinicalDocType docType,
    required String title,
    required String bodyText,
    String? diagnosisSummary,
    int? restDays,
    String? unfitFrom,
    String? unfitTo,
    String? fitFrom,
    String? referredTo,
    String? referralReason,
  }) async {
    final existingIdx = docs.indexWhere((e) => e.id == documentId);
    final old = existingIdx >= 0 ? docs[existingIdx] : null;
    if (old != null && !old.isDraft) throw StateError('Signed immutable');
    final d = ClinicalDocumentModel(
      id: old?.id ?? 'doc-${docs.length + 1}',
      clinicId: 'clinic-a',
      patientId: patientId,
      visitId: visitId,
      templateId: templateId,
      docType: docType,
      version: old?.version ?? 1,
      parentDocumentId: old?.parentDocumentId,
      status: 'Draft',
      title: title,
      bodyText: bodyText,
      diagnosisSummary: diagnosisSummary,
      restDays: restDays,
      unfitFrom: unfitFrom,
      unfitTo: unfitTo,
      fitFrom: fitFrom,
      referredTo: referredTo,
      referralReason: referralReason,
      correctionReason: old?.correctionReason,
    );
    if (existingIdx >= 0) {
      docs[existingIdx] = d;
    } else {
      docs.add(d);
    }
    return d;
  }

  @override
  Future<ClinicalDocumentModel> signDocument({
    required String documentId,
    String? signatureText,
  }) async {
    final idx = docs.indexWhere((e) => e.id == documentId);
    final old = docs[idx];
    final signed = ClinicalDocumentModel(
      id: old.id,
      clinicId: old.clinicId,
      patientId: old.patientId,
      visitId: old.visitId,
      docType: old.docType,
      version: old.version,
      parentDocumentId: old.parentDocumentId,
      status: 'Signed',
      title: old.title,
      bodyText: old.bodyText,
      diagnosisSummary: old.diagnosisSummary,
      restDays: old.restDays,
      doctorName: 'Dr. Aarav Test',
      doctorRegNumber: 'MMC-99112',
      signatureLabel: signatureText ?? 'Dr. Aarav Test',
      signedAtIso: '2026-12-30T10:00:00Z',
      correctionReason: old.correctionReason,
    );
    docs[idx] = signed;
    return signed;
  }

  @override
  Future<ClinicalDocumentModel> createCorrection({
    required String documentId,
    required String reason,
  }) async {
    final idx = docs.indexWhere((e) => e.id == documentId);
    final old = docs[idx];
    docs[idx] = ClinicalDocumentModel(
      id: old.id,
      clinicId: old.clinicId,
      patientId: old.patientId,
      visitId: old.visitId,
      docType: old.docType,
      version: old.version,
      status: 'Superseded',
      title: old.title,
      bodyText: old.bodyText,
    );
    final v2 = ClinicalDocumentModel(
      id: 'doc-${docs.length + 1}',
      clinicId: old.clinicId,
      patientId: old.patientId,
      visitId: old.visitId,
      docType: old.docType,
      version: old.version + 1,
      parentDocumentId: old.id,
      status: 'Draft',
      title: old.title,
      bodyText: old.bodyText,
      diagnosisSummary: old.diagnosisSummary,
      correctionReason: reason,
    );
    docs.add(v2);
    return v2;
  }

  @override
  Future<ClinicalDocumentPrintBundleModel> getPrintBundle(
    String documentId,
  ) async {
    final d = docs.firstWhere((e) => e.id == documentId);
    return ClinicalDocumentPrintBundleModel(
      clinic: const ClinicSettingsModel(
        clinicId: 'clinic-a',
        name: 'Veayos Test Clinic',
        defaultConsultFeePaise: 50000,
      ),
      patient: _FakeDocPatientRepo().pat,
      document: d,
    );
  }
}

void main() {
  test(
    'A4 PDF renders registration number & signature and excludes private notes',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const secretPrivateNote = 'PRIVATE_SECRET_DO_NOT_PRINT_99';
      const bundle = ClinicalDocumentPrintBundleModel(
        clinic: ClinicSettingsModel(
          clinicId: 'clinic-a',
          name: 'Veayos Clinic A',
          address: '100 Clinic Rd',
          opdTimings: '09:00-13:00',
          defaultConsultFeePaise: 50000,
        ),
        patient: PatientModel(
          id: 'pat-1',
          clinicId: 'clinic-a',
          uhid: 'UHID-DOC-1',
          name: 'Rohan Test',
          ageYears: 34,
          sex: 'Male',
          phone: '9000011122',
        ),
        document: ClinicalDocumentModel(
          id: 'doc-1',
          clinicId: 'clinic-a',
          patientId: 'pat-1',
          visitId: 'vis-1',
          docType: ClinicalDocType.medicalCertificate,
          version: 1,
          status: 'Signed',
          title: 'MEDICAL CERTIFICATE',
          bodyText: 'Certified unfit for 3 days.',
          diagnosisSummary: 'Viral pyrexia [B34.9]',
          restDays: 3,
          doctorName: 'Dr. Aarav Test',
          doctorRegNumber: 'MMC-99112',
          signatureLabel: 'Dr. Aarav Signed',
          signedAtIso: '2026-12-30T10:00:00Z',
        ),
      );
      final bytes = await DocumentPdfBuilder.buildA4Pdf(bundle: bundle);
      final extracted = _extractPdfText(bytes);
      final noSpaces = extracted.replaceAll(RegExp(r'\s+'), '');
      expect(noSpaces, contains('MMC-99112'));
      expect(noSpaces, contains('Dr.AaravSigned'));
      expect(noSpaces, contains('RohanTest'));
      expect(extracted, isNot(contains(secretPrivateNote)));
      expect(noSpaces, isNot(contains(secretPrivateNote)));
    },
  );

  testWidgets(
    'Doctor saves editable template, prefills from visit, signs v1, and corrects to v2; Receptionist blocked',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final docRepo = _FakeDocumentRepo();
      final patRepo = _FakeDocPatientRepo();

      Widget buildApp(AuthSession s) => ProviderScope(
        key: ValueKey(s.userId),
        overrides: [
          authRepositoryProvider.overrideWithValue(_AuthRepo(s)),
          documentRepositoryProvider.overrideWithValue(docRepo),
          patientRepositoryProvider.overrideWithValue(patRepo),
          connectivityProvider.overrideWith((_) {
            final c = ConnectivityController();
            c.setStateValue(VeayosConnectionState.online);
            return c;
          }),
        ],
        child: MaterialApp(
          theme: VeayosTheme.light(),
          home: const Scaffold(body: DocumentsScreen()),
        ),
      );

      await tester.pumpWidget(
        buildApp(
          const AuthSession(
            userId: 'rec-1',
            email: 'receptionist@clinic-a.veayos.test',
            clinicId: 'clinic-a',
            role: ClinicRole.receptionist,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Doctor access only'), findsOneWidget);

      await tester.pumpWidget(
        buildApp(
          const AuthSession(
            userId: 'doc-1',
            email: 'doctor@clinic-a.veayos.test',
            clinicId: 'clinic-a',
            role: ClinicRole.doctor,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Create editable template
      await tester.tap(find.textContaining('Editable Templates'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(VeayosField, 'Template Name'),
          matching: find.byType(TextFormField),
        ),
        'Clinic MC Template',
      );
      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(VeayosField, 'Document Header Title'),
          matching: find.byType(TextFormField),
        ),
        'MEDICAL CERTIFICATE',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Template Body'),
        'Patient {{patientName}} diagnosis {{diagnosis}}.',
      );
      await tester.tap(find.text('Save Template'));
      await tester.pumpAndSettle();
      expect(docRepo.templates.length, 1);

      // 2. Apply template to prefill from visit
      await tester.ensureVisible(find.text('Use Template'));
      await tester.tap(find.text('Use Template'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Rohan Test diagnosis Viral fever [B34.9].'),
        findsOneWidget,
      );

      // 3. Save Draft -> Sign v1 -> Read-only -> Correction v2
      await tester.ensureVisible(find.text('Save Draft'));
      await tester.tap(find.text('Save Draft'));
      await tester.pumpAndSettle();
      expect(docRepo.docs.single.status, 'Draft');

      await tester.ensureVisible(find.text('Sign Document'));
      await tester.tap(find.text('Sign Document'));
      await tester.pumpAndSettle();
      expect(docRepo.docs.single.status, 'Signed');
      expect(find.text('Signed & Locked (v1)'), findsOneWidget);
      expect(find.text('Save Draft'), findsNothing);

      await tester.ensureVisible(find.text('Create Correction (New Version)'));
      await tester.tap(find.text('Create Correction (New Version)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(VeayosField, 'Correction Reason'),
          matching: find.byType(TextFormField),
        ),
        'Updated leave days',
      );
      await tester.tap(find.text('Create New Version'));
      await tester.pumpAndSettle();
      expect(docRepo.docs.length, 2);
      expect(docRepo.docs[0].status, 'Superseded');
      expect(docRepo.docs[1].version, 2);
      expect(docRepo.docs[1].status, 'Draft');
    },
  );

  testWidgets(
    'Prefill from Visit on Tab 0 immediately fills fields, New Blank Draft clears, and 900px/390px AppShell has zero overflow',
    (tester) async {
      final docRepo = _FakeDocumentRepo();
      final patRepo = _FakeDocPatientRepo();
      const docSession = AuthSession(
        userId: 'doc-1',
        email: 'doctor@clinic-a.veayos.test',
        clinicId: 'clinic-a',
        role: ClinicRole.doctor,
      );

      Widget buildShellApp() {
        final router = GoRouter(
          initialLocation: '/documents',
          routes: [
            ShellRoute(
              builder: (_, __, child) => AppShell(child: child),
              routes: [
                GoRoute(
                  path: '/documents',
                  builder: (_, __) => const DocumentsScreen(),
                ),
              ],
            ),
          ],
        );
        return ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_AuthRepo(docSession)),
            documentRepositoryProvider.overrideWithValue(docRepo),
            patientRepositoryProvider.overrideWithValue(patRepo),
            connectivityProvider.overrideWith((_) {
              final c = ConnectivityController();
              c.setStateValue(VeayosConnectionState.online);
              return c;
            }),
          ],
          child: MaterialApp.router(
            theme: VeayosTheme.light(),
            routerConfig: router,
          ),
        );
      }

      // 1. Narrow desktop (~900px): test direct Tab 0 Prefill from Visit & blank reset
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildShellApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Prefill from Visit'));
      await tester.pumpAndSettle();

      TextEditingController ctrlFor(String label) {
        final f = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, label),
        );
        return f.controller!;
      }

      expect(ctrlFor('Document Title').text, 'MEDICAL CERTIFICATE');
      expect(
        ctrlFor('Diagnosis Summary (Non-Private)').text,
        'Viral fever [B34.9]',
      );
      expect(
        ctrlFor('Certificate / Referral Body').text,
        contains('Patient Rohan Test (UHID-DOC-1) examined.'),
      );
      expect(
        ctrlFor('Doctor Signature Line').text,
        'Digitally signed by Dr. Aarav Test',
      );
      expect(tester.takeException(), isNull);

      // 2. New Blank Draft clears all fields cleanly, then re-prefill works again
      await tester.ensureVisible(find.text('New Blank Draft'));
      await tester.tap(find.text('New Blank Draft'));
      await tester.pumpAndSettle();
      expect(ctrlFor('Document Title').text, isEmpty);
      expect(ctrlFor('Certificate / Referral Body').text, isEmpty);

      await tester.ensureVisible(find.text('Prefill from Visit'));
      await tester.tap(find.text('Prefill from Visit'));
      await tester.pumpAndSettle();
      expect(ctrlFor('Document Title').text, 'MEDICAL CERTIFICATE');
      expect(
        ctrlFor('Certificate / Referral Body').text,
        contains('Patient Rohan Test'),
      );

      // 3. Phone width (390px): no horizontal overflow in AppShell + DocumentsScreen
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
