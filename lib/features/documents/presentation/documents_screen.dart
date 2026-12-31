// File: lib/features/documents/presentation/documents_screen.dart
// Purpose: Doctor-only workspace for Medical Certificates, Fitness Certificates, and Referral Letters.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../admin/data/letterhead_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../patients/data/patient_repository.dart';
import '../../patients/domain/patient_models.dart';
import '../data/document_pdf_builder.dart';
import '../data/document_repository.dart';
import '../domain/document_models.dart';
import 'document_editor_panel.dart';
import 'document_history_card.dart';
import 'document_templates_panel.dart';

/// Doctor-only workspace for Medical Certificates, Fitness Certificates & Referrals (`/documents`).
class DocumentsScreen extends ConsumerStatefulWidget {
  /// Creates a [DocumentsScreen].
  const DocumentsScreen({
    super.key,
    this.initialPatientId,
    this.initialVisitId,
  });

  final String? initialPatientId;
  final String? initialVisitId;

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  int _tabIndex = 0;
  int _formRevision = 0;
  String _patientId = '';
  String _visitId = '';
  List<VisitTimelineItem> _visits = const [];
  ClinicalDocumentModel? _activeDoc;
  DocumentPrefillModel? _prefill;
  bool _submitting = false;
  String? _statusNotice;
  String? _errorNotice;

  @override
  void initState() {
    super.initState();
    _patientId = widget.initialPatientId ?? '';
    _visitId = widget.initialVisitId ?? '';
    if (_patientId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _loadVisits(_patientId),
      );
    }
  }

  Future<void> _loadVisits(String pid) async {
    if (pid.isEmpty) return;
    try {
      final hist = await ref
          .read(patientRepositoryProvider)
          .getClinicalHistory(pid);
      if (!mounted || _patientId != pid) return;
      setState(() {
        _visits = hist.visits;
        if (!_visits.any((v) => v.id == _visitId)) {
          _visitId = _visits.isNotEmpty ? _visits.first.id : '';
        }
      });
    } catch (_) {
      // Errors surface via main action/state if retry requested.
    }
  }

  void _refreshAll() {
    ref.invalidate(documentTemplatesProvider);
    ref.invalidate(patientDocumentsProvider);
    if (_patientId.isNotEmpty) _loadVisits(_patientId);
  }

  Future<T?> _runAction<T>(
    Future<T> Function() fn,
    String Function(T result) onSuccess, {
    bool invalidateLists = true,
  }) async {
    setState(() {
      _submitting = true;
      _errorNotice = null;
      _statusNotice = null;
    });
    try {
      final res = await fn();
      if (invalidateLists) {
        ref.invalidate(documentTemplatesProvider);
        ref.invalidate(patientDocumentsProvider);
      }
      if (mounted) setState(() => _statusNotice = onSuccess(res));
      return res;
    } catch (e) {
      if (mounted) setState(() => _errorNotice = e.toString());
      return null;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handlePrefill(ClinicalDocType type, String? templateId) async {
    if (_visitId.isEmpty) return;
    final pre = await _runAction<DocumentPrefillModel>(
      () => ref
          .read(documentRepositoryProvider)
          .prepareFromVisit(
            visitId: _visitId,
            docType: type,
            templateId: templateId,
          ),
      (_) => 'Prefilled ${type.label} from visit (private notes excluded).',
      invalidateLists: false,
    );
    if (pre != null && mounted) {
      setState(() {
        final keepDraft =
            _activeDoc != null &&
            _activeDoc!.isDraft &&
            _activeDoc!.visitId == _visitId;
        if (!keepDraft) _activeDoc = null;
        _prefill = pre;
        _tabIndex = 0;
        _formRevision++;
      });
    }
  }

  Future<void> _handleSaveDraft(DocumentDraftInput d) async {
    final repo = ref.read(documentRepositoryProvider);
    final saved = await _runAction<ClinicalDocumentModel>(
      () => repo.saveDraft(
        documentId: d.documentId,
        patientId: d.patientId,
        visitId: d.visitId,
        templateId: d.templateId,
        docType: d.docType,
        title: d.title,
        bodyText: d.bodyText,
        diagnosisSummary: d.diagnosisSummary,
        restDays: d.restDays,
        unfitFrom: d.unfitFrom,
        unfitTo: d.unfitTo,
        fitFrom: d.fitFrom,
        referredTo: d.referredTo,
        referralReason: d.referralReason,
      ),
      (res) => 'Saved Draft v${res.version}.',
    );
    if (saved != null && mounted) {
      setState(() {
        _activeDoc = saved;
        _prefill = null;
        _formRevision++;
      });
    }
  }

  Future<void> _handleSignDocument(String id, String sig) async {
    final repo = ref.read(documentRepositoryProvider);
    final signed = await _runAction<ClinicalDocumentModel>(
      () => repo.signDocument(documentId: id, signatureText: sig),
      (d) => 'Signed v${d.version} (Reg: ${d.doctorRegNumber ?? 'Pending'}).',
    );
    if (signed != null && mounted) {
      setState(() {
        _activeDoc = signed;
        _prefill = null;
        _formRevision++;
      });
    }
  }

  Future<void> _handleCreateCorrection(String id, String reason) async {
    final repo = ref.read(documentRepositoryProvider);
    final next = await _runAction<ClinicalDocumentModel>(
      () => repo.createCorrection(documentId: id, reason: reason),
      (d) => 'Superseded previous version and created Draft v${d.version}.',
    );
    if (next != null && mounted) {
      setState(() {
        _activeDoc = next;
        _prefill = null;
        _formRevision++;
      });
    }
  }

  Future<void> _handlePrintPdf(ClinicalDocumentModel doc) async {
    final bundle = await _runAction<ClinicalDocumentPrintBundleModel>(
      () => ref.read(documentRepositoryProvider).getPrintBundle(doc.id),
      (b) =>
          'Generated A4 PDF (${b.document.docType.label} v${b.document.version}).',
      invalidateLists: false,
    );
    if (bundle == null) return;
    final letterhead = await resolveLetterheadPrintConfig(
      repo: ref.read(letterheadRepositoryProvider),
      explicitOrPinned: bundle.letterhead,
    );
    final bytes = await DocumentPdfBuilder.buildA4Pdf(
      bundle: bundle,
      letterhead: letterhead,
    );
    await Printing.layoutPdf(
      name: '${bundle.document.docType.wire}-v${bundle.document.version}.pdf',
      onLayout: (_) async => bytes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Doctor access only',
          message:
              'Only the clinic Doctor can author, edit templates, sign, or correct medical certificates, fitness certificates, and referral letters.',
        ),
      );
    }

    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;
    final patients =
        ref.watch(patientListProvider).valueOrNull ?? const <PatientModel>[];
    if (_patientId.isEmpty && patients.isNotEmpty) {
      _patientId = patients.first.id;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _loadVisits(_patientId),
      );
    }

    final templatesAsync = ref.watch(documentTemplatesProvider);
    final docsAsync = ref.watch(patientDocumentsProvider(_patientId));
    final templates =
        templatesAsync.valueOrNull ?? const <DocumentTemplateModel>[];
    final docs = docsAsync.valueOrNull ?? const <ClinicalDocumentModel>[];
    final isLoading = _tabIndex == 1
        ? templatesAsync.isLoading && !templatesAsync.hasValue
        : _patientId.isNotEmpty && docsAsync.isLoading && !docsAsync.hasValue;
    final asyncErr = _tabIndex == 1
        ? (templatesAsync.hasError ? templatesAsync.error.toString() : null)
        : (docsAsync.hasError ? docsAsync.error.toString() : null);
    final compact = MediaQuery.sizeOf(context).width < 640;

    return ListView(
      padding: EdgeInsets.all(compact ? VeayosSpace.s3 : VeayosSpace.s6),
      children: [
        DocumentPatientVisitBar(
          patients: patients,
          visits: _visits,
          patientId: _patientId,
          visitId: _visitId,
          isOffline: isOffline,
          onPatientChanged: (v) {
            setState(() {
              _patientId = v;
              _visitId = '';
              _visits = const [];
              _activeDoc = null;
              _prefill = null;
              _statusNotice = null;
              _errorNotice = null;
              _formRevision++;
            });
            if (_patientId.isNotEmpty) _loadVisits(_patientId);
          },
          onVisitChanged: (v) => setState(() => _visitId = v),
          onNewBlankDraft: () => setState(() {
            _activeDoc = null;
            _prefill = null;
            _tabIndex = 0;
            _statusNotice = 'Started a new blank draft.';
            _errorNotice = null;
            _formRevision++;
          }),
          onRefresh: _refreshAll,
        ),
        const SizedBox(height: VeayosSpace.s3),
        Wrap(
          spacing: VeayosSpace.s2,
          runSpacing: VeayosSpace.s2,
          children: [
            ChoiceChip(
              label: Text('Certificates & Referrals (${docs.length})'),
              selected: _tabIndex == 0,
              onSelected: (_) => setState(() => _tabIndex = 0),
            ),
            ChoiceChip(
              label: Text('Editable Templates (${templates.length})'),
              selected: _tabIndex == 1,
              onSelected: (_) => setState(() => _tabIndex = 1),
            ),
          ],
        ),
        if (_statusNotice != null) ...[
          const SizedBox(height: VeayosSpace.s3),
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.success,
            title: 'Updated',
            message: _statusNotice!,
          ),
        ],
        if (_errorNotice != null) ...[
          const SizedBox(height: VeayosSpace.s3),
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Document action blocked',
            message: _errorNotice!,
          ),
        ],
        const SizedBox(height: VeayosSpace.s4),
        VeayosStateView(
          isLoading: isLoading,
          isEmpty: false,
          connectionState: conn,
          errorMessage: asyncErr,
          emptyTitle: 'No documents',
          emptyMessage: 'Select a patient and visit to draft a document.',
          onRetry: _refreshAll,
          child: _tabIndex == 0
              ? DocumentEditorPanel(
                  formRevision: _formRevision,
                  patientId: _patientId,
                  visitId: _visitId,
                  templates: templates,
                  documents: docs,
                  activeDoc: _activeDoc,
                  prefill: _prefill,
                  isOffline: isOffline,
                  isSubmitting: _submitting,
                  onPrefill: _handlePrefill,
                  onSelectDocument: (d) => setState(() {
                    _activeDoc = d;
                    _prefill = null;
                    _formRevision++;
                  }),
                  onSaveDraft: _handleSaveDraft,
                  onSignDocument: _handleSignDocument,
                  onCreateCorrection: _handleCreateCorrection,
                  onPrintPdf: _handlePrintPdf,
                )
              : DocumentTemplatesPanel(
                  templates: templates,
                  isOffline: isOffline,
                  isSubmitting: _submitting,
                  hasVisitSelected: _visitId.isNotEmpty,
                  onSaveTemplate:
                      ({
                        templateId,
                        required docType,
                        required name,
                        required titleText,
                        required bodyTemplate,
                      }) => _runAction<DocumentTemplateModel>(
                        () => ref
                            .read(documentRepositoryProvider)
                            .saveTemplate(
                              templateId: templateId,
                              docType: docType,
                              name: name,
                              titleText: titleText,
                              bodyTemplate: bodyTemplate,
                            ),
                        (t) => 'Saved template "${t.name}".',
                      ),
                  onApplyTemplate: (t) => _handlePrefill(t.docType, t.id),
                ),
        ),
      ],
    );
  }
}
