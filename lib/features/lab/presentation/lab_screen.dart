// File: lib/features/lab/presentation/lab_screen.dart
// Purpose: Role-enforced Lab Orders, private PDF/JPEG/PNG report upload/viewer, and Result Trends screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../patients/data/patient_repository.dart';
import '../../patients/domain/patient_models.dart';
import '../data/lab_repository.dart';
import '../domain/lab_models.dart';
import 'lab_order_and_upload_panel.dart';
import 'lab_result_entry_card.dart';
import 'lab_results_and_trends_panel.dart';

/// Lab Orders, Private S3 Report Uploads, Results & Trends screen.
class LabScreen extends ConsumerStatefulWidget {
  /// Creates a [LabScreen], optionally pre-filtered to [initialPatientId].
  const LabScreen({super.key, this.initialPatientId});

  final String? initialPatientId;

  @override
  ConsumerState<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends ConsumerState<LabScreen> {
  String _selectedPatientId = '';
  LabOrderModel? _activeResultOrder;
  bool _submitting = false;
  String? _actionError;
  String? _statusNotice;

  @override
  void initState() {
    super.initState();
    _selectedPatientId = widget.initialPatientId ?? '';
  }

  @override
  void didUpdateWidget(covariant LabScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialPatientId != null &&
        widget.initialPatientId != oldWidget.initialPatientId) {
      setState(() {
        _selectedPatientId = widget.initialPatientId!;
        _activeResultOrder = null;
      });
    }
  }

  String? get _patientFilter =>
      _selectedPatientId.trim().isEmpty ? null : _selectedPatientId.trim();

  void _refreshAll() {
    ref.invalidate(labOrdersProvider(_patientFilter));
    ref.invalidate(labResultsProvider(_patientFilter));
  }

  Future<void> _handleCreateOrder({
    required String testName,
    required String category,
    required String priority,
    String? notes,
  }) async {
    final pid = _selectedPatientId.trim();
    if (pid.isEmpty) {
      setState(() => _actionError = 'Select a patient before ordering a test.');
      return;
    }
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      await ref
          .read(labRepositoryProvider)
          .createOrder(
            patientId: pid,
            testName: testName,
            category: category,
            priority: priority,
            notes: notes,
          );
      _refreshAll();
      if (mounted) {
        setState(() => _statusNotice = 'Lab order created: $testName.');
      }
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleMarkCollected(LabOrderModel order) async {
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      await ref
          .read(labRepositoryProvider)
          .updateOrderStatus(
            labOrderId: order.id,
            status: LabOrderStatus.sampleCollected,
          );
      _refreshAll();
      if (mounted) {
        setState(
          () => _statusNotice = 'Marked sample collected: ${order.testName}.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleSaveResult({
    required String valueText,
    double? valueNumeric,
    String? unit,
    String? referenceRange,
    double? referenceLow,
    double? referenceHigh,
    bool markCritical = false,
    SelectedLabFile? file,
  }) async {
    final order = _activeResultOrder;
    if (order == null) return;
    setState(() {
      _submitting = true;
      _actionError = null;
      _statusNotice = null;
    });
    try {
      final repo = ref.read(labRepositoryProvider);
      String? s3Key;
      if (file != null) {
        final ticket = await repo.getReportUploadUrl(
          labOrderId: order.id,
          fileName: file.fileName,
          contentType: file.contentType,
          byteSize: file.bytes.length,
        );
        await repo.uploadBytesToPresignedUrl(
          uploadUrl: ticket.uploadUrl,
          contentType: ticket.contentType,
          bytes: file.bytes,
        );
        s3Key = ticket.s3Key;
      }

      await repo.recordResult(
        labOrderId: order.id,
        valueText: valueText,
        valueNumeric: valueNumeric,
        unit: unit,
        referenceRange: referenceRange,
        referenceLow: referenceLow,
        referenceHigh: referenceHigh,
        markCritical: markCritical,
        reportS3Key: s3Key,
      );

      _refreshAll();
      if (mounted) {
        setState(() {
          _activeResultOrder = null;
          _statusNotice = 'Recorded lab result for ${order.testName}.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleViewReport(LabResultModel result) async {
    setState(() => _actionError = null);
    try {
      final repo = ref.read(labRepositoryProvider);
      final url = await repo.getReportViewUrl(result.id);
      final bytes = await repo.downloadReportBytes(url);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => LabReportPreviewDialog(
          title: '${result.testName} — Report',
          s3Key: result.reportS3Key ?? '',
          bytes: bytes,
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _actionError = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor &&
        role != ClinicRole.nurse &&
        role != ClinicRole.receptionist) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Lab access restricted',
          message:
              'Lab records are available to Doctor and Nurse (orders & results) and Receptionist (order status only).',
        ),
      );
    }
    final activeRole = role!;

    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;
    final canViewClinical =
        role == ClinicRole.doctor || role == ClinicRole.nurse;

    final patients =
        ref.watch(patientListProvider).valueOrNull ?? const <PatientModel>[];
    final selectedPatient = patients.cast<PatientModel?>().firstWhere(
      (p) => p?.id == _selectedPatientId,
      orElse: () => null,
    );

    final ordersAsync = ref.watch(labOrdersProvider(_patientFilter));
    final resultsAsync = canViewClinical
        ? ref.watch(labResultsProvider(_patientFilter))
        : const AsyncValue<List<LabResultModel>>.data([]);

    final orders = ordersAsync.valueOrNull ?? const <LabOrderModel>[];
    final results = resultsAsync.valueOrNull ?? const <LabResultModel>[];
    final isLoading =
        (ordersAsync.isLoading && !ordersAsync.hasValue) ||
        (canViewClinical && resultsAsync.isLoading && !resultsAsync.hasValue);
    final asyncErr = ordersAsync.hasError
        ? ordersAsync.error.toString()
        : (canViewClinical && resultsAsync.hasError
              ? resultsAsync.error.toString()
              : null);

    return ListView(
      padding: const EdgeInsets.all(VeayosSpace.s6),
      children: [
        VeayosSectionCard(
          title: 'Lab patient filter',
          trailing: VeayosButton(
            label: 'Refresh',
            size: VeayosButtonSize.sm,
            variant: VeayosButtonVariant.ghost,
            onPressed: isOffline ? null : _refreshAll,
          ),
          child: DropdownButtonFormField<String>(
            value: patients.any((p) => p.id == _selectedPatientId)
                ? _selectedPatientId
                : '',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Patient scope'),
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('All clinic patients'),
              ),
              ...patients.map(
                (p) => DropdownMenuItem(
                  value: p.id,
                  child: Text(
                    '${p.uhid} · ${p.name} (${p.ageYears}y ${p.sex})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: (v) => setState(() {
              _selectedPatientId = v ?? '';
              _activeResultOrder = null;
            }),
          ),
        ),
        if (selectedPatient != null) ...[
          const SizedBox(height: VeayosSpace.s4),
          VeayosPatientHeader(
            initials: selectedPatient.name.trim().isEmpty
                ? '?'
                : selectedPatient.name.trim()[0].toUpperCase(),
            name: selectedPatient.name,
            ageSex: '${selectedPatient.ageYears}y · ${selectedPatient.sex}',
            uhid: selectedPatient.uhid,
            phone: selectedPatient.phone,
            abhaNumber: selectedPatient.abhaNumber,
            maskedByRole: activeRole == ClinicRole.nurse
                ? activeRole.label
                : null,
          ),
        ],
        if (_statusNotice != null) ...[
          const SizedBox(height: VeayosSpace.s3),
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.success,
            title: 'Updated',
            message: _statusNotice!,
          ),
        ],
        if (_actionError != null) ...[
          const SizedBox(height: VeayosSpace.s3),
          VeayosAlertBanner(
            severity: VeayosAlertSeverity.critical,
            title: 'Lab operation failed',
            message: _actionError!,
          ),
        ],
        if (role == ClinicRole.doctor) ...[
          const SizedBox(height: VeayosSpace.s4),
          LabOrderFormSection(
            isOffline: isOffline,
            isSubmitting: _submitting,
            onCreateOrder: _handleCreateOrder,
          ),
        ],
        if (role == ClinicRole.receptionist) ...[
          const SizedBox(height: VeayosSpace.s4),
          const VeayosAlertBanner(
            severity: VeayosAlertSeverity.info,
            title: 'Order status only',
            message:
                'Receptionists see lab test status only. Clinical result values and report files are restricted to Doctors and Nurses.',
          ),
        ],
        const SizedBox(height: VeayosSpace.s4),
        VeayosStateView(
          isLoading: isLoading,
          isEmpty: orders.isEmpty && results.isEmpty,
          connectionState: conn,
          errorMessage: asyncErr,
          emptyTitle: 'No lab orders or results yet',
          emptyMessage: role == ClinicRole.doctor
              ? 'Select a patient above and order a test, or order directly from a consultation.'
              : 'Lab orders created by the clinic Doctor will appear here.',
          onRetry: _refreshAll,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabOrdersQueueSection(
                orders: orders,
                role: activeRole,
                selectedOrderId: _activeResultOrder?.id,
                isOffline: isOffline,
                onMarkSampleCollected: _handleMarkCollected,
                onSelectForResult: (order) => setState(() {
                  _activeResultOrder = order;
                  _actionError = null;
                }),
              ),
              if (canViewClinical && _activeResultOrder != null) ...[
                const SizedBox(height: VeayosSpace.s4),
                LabResultEntryCard(
                  order: _activeResultOrder!,
                  isOffline: isOffline,
                  isSubmitting: _submitting,
                  onCancel: () => setState(() => _activeResultOrder = null),
                  onSubmit: _handleSaveResult,
                ),
              ],
              if (canViewClinical) ...[
                const SizedBox(height: VeayosSpace.s4),
                LabResultsListSection(
                  results: results,
                  isOffline: isOffline,
                  onViewReport: _handleViewReport,
                ),
                const SizedBox(height: VeayosSpace.s4),
                LabTrendsSection(results: results),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
