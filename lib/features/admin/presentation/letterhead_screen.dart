// File: lib/features/admin/presentation/letterhead_screen.dart
// Purpose: Doctor-only Clinic Letterhead & A4 Layout workspace matching letterhead-01 and letterhead-02.

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../consultation/data/rx_phrase_catalog.dart';
import '../data/admin_repository.dart';
import '../data/letterhead_repository.dart';
import '../domain/letterhead_models.dart';

const int _kMaxLetterheadBytes = 5 * 1024 * 1024;

/// Picked letterhead file payload used by UI file picker and widget tests.
class SelectedLetterheadFile {
  /// Creates a [SelectedLetterheadFile].
  const SelectedLetterheadFile({
    required this.fileName,
    required this.contentType,
    required this.bytes,
  });

  final String fileName;
  final String contentType;
  final Uint8List bytes;
}

/// Doctor-only Clinic Letterhead upload, A4 mm margin config, versioning, and A4 overlay preview screen.
class LetterheadScreen extends ConsumerStatefulWidget {
  /// Creates a [LetterheadScreen], optionally accepting [pickFileOverride] for widget tests.
  const LetterheadScreen({super.key, this.pickFileOverride});

  final Future<SelectedLetterheadFile?> Function()? pickFileOverride;

  @override
  ConsumerState<LetterheadScreen> createState() => _LetterheadScreenState();
}

class _LetterheadScreenState extends ConsumerState<LetterheadScreen> {
  final _headerCtrl = TextEditingController(text: '80');
  final _footerCtrl = TextEditingController(text: '28');
  final _leftCtrl = TextEditingController(text: '24');
  final _rightCtrl = TextEditingController(text: '24');

  String _selectedId = '';
  bool _submitting = false;
  String? _statusMsg;
  String? _errorMsg;
  final Map<String, Uint8List> _localImageBytes = <String, Uint8List>{};

  @override
  void dispose() {
    _headerCtrl.dispose();
    _footerCtrl.dispose();
    _leftCtrl.dispose();
    _rightCtrl.dispose();
    super.dispose();
  }

  void _syncMarginControllers(ClinicLetterheadModel item) {
    _selectedId = item.id;
    _headerCtrl.text = _fmtMm(item.headerMm);
    _footerCtrl.text = _fmtMm(item.footerMm);
    _leftCtrl.text = _fmtMm(item.leftMm);
    _rightCtrl.text = _fmtMm(item.rightMm);
  }

  String _fmtMm(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  ({double headerMm, double footerMm, double leftMm, double rightMm})
  _readMarginInputs() => (
    headerMm: double.tryParse(_headerCtrl.text.trim()) ?? 80,
    footerMm: double.tryParse(_footerCtrl.text.trim()) ?? 28,
    leftMm: double.tryParse(_leftCtrl.text.trim()) ?? 24,
    rightMm: double.tryParse(_rightCtrl.text.trim()) ?? 24,
  );

  Future<SelectedLetterheadFile?> _pickImageFile() async {
    if (widget.pickFileOverride != null) {
      return widget.pickFileOverride!();
    }
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg'],
      withData: true,
    );
    final file = picked?.files.firstOrNull;
    if (file == null || file.bytes == null) return null;
    final lower = file.name.toLowerCase();
    final contentType = lower.endsWith('.png')
        ? 'image/png'
        : (lower.endsWith('.jpg') || lower.endsWith('.jpeg'))
        ? 'image/jpeg'
        : 'application/octet-stream';
    return SelectedLetterheadFile(
      fileName: file.name,
      contentType: contentType,
      bytes: file.bytes!,
    );
  }

  Future<void> _handleUploadLetterhead() async {
    setState(() {
      _errorMsg = null;
      _statusMsg = null;
    });
    final picked = await _pickImageFile();
    if (picked == null) return;
    if (picked.contentType != 'image/png' &&
        picked.contentType != 'image/jpeg') {
      setState(
        () => _errorMsg = 'Only PNG or JPG/JPEG letterhead images are allowed.',
      );
      return;
    }
    if (picked.bytes.isEmpty || picked.bytes.length > _kMaxLetterheadBytes) {
      setState(
        () => _errorMsg = 'Letterhead file size must be between 1 B and 5 MB.',
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final repo = ref.read(letterheadRepositoryProvider);
      final ticket = await repo.createUploadUrl(
        fileName: picked.fileName,
        contentType: picked.contentType,
        fileSizeBytes: picked.bytes.length,
      );
      await repo.uploadBytesToPresignedUrl(
        uploadUrl: ticket.uploadUrl,
        contentType: ticket.contentType,
        bytes: picked.bytes,
      );
      final margins = _readMarginInputs();
      final saved = await repo.saveUploadedVersion(
        s3Key: ticket.s3Key,
        fileName: picked.fileName,
        contentType: ticket.contentType,
        fileSizeBytes: picked.bytes.length,
        headerMm: margins.headerMm,
        footerMm: margins.footerMm,
        leftMm: margins.leftMm,
        rightMm: margins.rightMm,
      );
      _localImageBytes[saved.id] = picked.bytes;
      _syncMarginControllers(saved);
      ref.invalidate(clinicLetterheadsProvider);
      if (mounted) {
        setState(
          () => _statusMsg =
              'Uploaded letterhead v${saved.version} (${saved.fileName}) · awaiting approval.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleSaveMargins(ClinicLetterheadModel target) async {
    setState(() {
      _submitting = true;
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      final m = _readMarginInputs();
      final updated = await ref
          .read(letterheadRepositoryProvider)
          .updateMargins(
            letterheadId: target.id,
            headerMm: m.headerMm,
            footerMm: m.footerMm,
            leftMm: m.leftMm,
            rightMm: m.rightMm,
          );
      _syncMarginControllers(updated);
      ref.invalidate(clinicLetterheadsProvider);
      if (mounted) {
        setState(
          () => _statusMsg =
              'Saved A4 safe writing area margins on v${updated.version} (${_fmtMm(updated.headerMm)}, ${_fmtMm(updated.footerMm)}, ${_fmtMm(updated.leftMm)}, ${_fmtMm(updated.rightMm)} mm).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleApprove(ClinicLetterheadModel target) async {
    setState(() {
      _submitting = true;
      _errorMsg = null;
      _statusMsg = null;
    });
    try {
      final approved = await ref
          .read(letterheadRepositoryProvider)
          .approveVersion(target.id);
      _syncMarginControllers(approved);
      ref.invalidate(clinicLetterheadsProvider);
      if (mounted) {
        setState(
          () => _statusMsg =
              'Approved letterhead v${approved.version}; previous approved versions are now archived.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorMsg = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openPreview(ClinicLetterheadModel? item) async {
    final m = _readMarginInputs();
    final repo = ref.read(letterheadRepositoryProvider);
    Uint8List? bytes = item != null ? _localImageBytes[item.id] : null;
    if (bytes == null && (item?.previewUrl ?? '').isNotEmpty) {
      try {
        bytes = await repo.fetchImageBytes(item!.previewUrl);
        if (bytes != null) _localImageBytes[item.id] = bytes;
      } catch (_) {}
    }
    if (!mounted) return;
    final clinic = ref.read(clinicSettingsProvider).valueOrNull;
    await showDialog<void>(
      context: context,
      builder: (_) => LetterheadA4PreviewDialog(
        versionLabel: item != null ? 'v${item.version}' : 'Default A4',
        status: item?.status,
        imageBytes: bytes,
        headerMm: m.headerMm,
        footerMm: m.footerMm,
        leftMm: m.leftMm,
        rightMm: m.rightMm,
        doctorName: clinic?.doctorName ?? 'Clinic Doctor',
        doctorRegNumber: clinic?.doctorRegNumber ?? 'Pending',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Doctor access only',
          message:
              'Only the clinic Doctor may upload, configure A4 margins, or approve the clinic letterhead.',
        ),
      );
    }

    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;
    final lhAsync = ref.watch(clinicLetterheadsProvider);
    final result = lhAsync.valueOrNull ?? const LetterheadListResult();
    final versions = result.versions;

    ClinicLetterheadModel? active;
    if (versions.isNotEmpty) {
      active = versions.firstWhere(
        (v) => v.id == _selectedId,
        orElse: () => result.approved ?? versions.first,
      );
      if (_selectedId.isEmpty || !versions.any((v) => v.id == _selectedId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && active != null && _selectedId != active.id) {
            setState(() => _syncMarginControllers(active!));
          }
        });
      }
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s3,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Clinic Letterhead & A4 Layout',
                    style: VeayosTypography.headingH2.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    'Upload PNG/JPG letterhead (up to 5 MB), configure safe A4 writing area (mm), and approve 1 version at a time.',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
              VeayosButton(
                label: _submitting ? 'Working...' : '+ Upload letterhead',
                icon: Icons.upload_file_outlined,
                onPressed: (_submitting || isOffline)
                    ? null
                    : _handleUploadLetterhead,
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s3),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: VeayosSpace.s3,
              vertical: VeayosSpace.s2,
            ),
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: BorderRadius.circular(VeayosRadius.md),
              border: Border.all(color: c.borderDefault),
            ),
            child: Text(
              'Step 1: Adjust mm below  ·  Step 2: Save A4 margins  ·  Step 3: Approve template',
              style: VeayosTypography.label.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(height: VeayosSpace.s3),
          if (_statusMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.success,
              title: 'Letterhead updated',
              message: _statusMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          if (_errorMsg != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Letterhead validation failed',
              message: _errorMsg!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],

          // A4 Safe Writing Area card (matching letterhead-01)
          VeayosSectionCard(
            title:
                'A4 Safe Writing Area ${active != null ? '(v${active.version} · ${active.status.badgeLabel})' : '(Defaults)'}',
            trailing: VeayosButton(
              label: 'A4 Preview Comparison',
              variant: VeayosButtonVariant.secondary,
              size: VeayosButtonSize.sm,
              icon: Icons.preview_outlined,
              onPressed: () => _openPreview(active),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: VeayosSpace.s3,
                  runSpacing: VeayosSpace.s3,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    SizedBox(
                      width: 130,
                      child: VeayosField(
                        label: 'Header mm',
                        isNumeric: true,
                        controller: _headerCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: VeayosField(
                        label: 'Footer mm',
                        isNumeric: true,
                        controller: _footerCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: VeayosField(
                        label: 'Left mm',
                        isNumeric: true,
                        controller: _leftCtrl,
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: VeayosField(
                        label: 'Right mm',
                        isNumeric: true,
                        controller: _rightCtrl,
                      ),
                    ),
                    VeayosButton(
                      label: 'Save A4 margins',
                      variant: VeayosButtonVariant.primary,
                      onPressed: (active == null || _submitting || isOffline)
                          ? null
                          : () => _handleSaveMargins(active!),
                    ),
                    if (active != null &&
                        active.status != ClinicLetterheadStatus.approved)
                      VeayosButton(
                        label: 'Approve template',
                        variant: VeayosButtonVariant.secondary,
                        onPressed: (_submitting || isOffline)
                            ? null
                            : () => _handleApprove(active!),
                      ),
                  ],
                ),
                const SizedBox(height: VeayosSpace.s2),
                Text(
                  'A4 paper: 210 × 297 mm · Body text & tables stay strictly inside safe writing margins across Page 1 and Page 2+.',
                  style: VeayosTypography.caption.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: VeayosSpace.s4),

          // Versions list card
          VeayosSectionCard(
            title: 'Uploaded Letterhead Versions (${versions.length})',
            child: VeayosStateView(
              isLoading: lhAsync.isLoading && versions.isEmpty,
              isEmpty: versions.isEmpty && !lhAsync.isLoading,
              connectionState: conn,
              errorMessage: lhAsync.hasError ? lhAsync.error.toString() : null,
              emptyTitle: 'No custom letterhead uploaded yet',
              emptyMessage:
                  'Click "+ Upload letterhead" to upload your PNG or JPG letterhead (max 5 MB).',
              onRetry: () => ref.invalidate(clinicLetterheadsProvider),
              child: Column(
                children: [
                  for (final item in versions)
                    Container(
                      margin: const EdgeInsets.only(bottom: VeayosSpace.s2),
                      padding: const EdgeInsets.all(VeayosSpace.s3),
                      decoration: BoxDecoration(
                        color: item.id == active?.id
                            ? c.surfaceSunken
                            : c.surfaceDefault,
                        borderRadius: BorderRadius.circular(VeayosRadius.md),
                        border: Border.all(
                          color: item.status == ClinicLetterheadStatus.approved
                              ? c.actionPrimary
                              : c.borderDefault,
                        ),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: VeayosSpace.s3,
                        runSpacing: VeayosSpace.s2,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Version v${item.version}',
                                    style: VeayosTypography.bodyDefaultStrong
                                        .copyWith(color: c.textPrimary),
                                  ),
                                  const SizedBox(width: VeayosSpace.s2),
                                  VeayosChip(
                                    label: item.status.badgeLabel,
                                    tone: switch (item.status) {
                                      ClinicLetterheadStatus.approved =>
                                        VeayosChipTone.success,
                                      ClinicLetterheadStatus.awaiting =>
                                        VeayosChipTone.warning,
                                      ClinicLetterheadStatus.archived =>
                                        VeayosChipTone.neutral,
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: VeayosSpace.s1),
                              Text(
                                '${item.fileName} (${(item.fileSizeBytes / 1024).ceil()} KB) · '
                                'H ${_fmtMm(item.headerMm)} · F ${_fmtMm(item.footerMm)} · '
                                'L ${_fmtMm(item.leftMm)} · R ${_fmtMm(item.rightMm)} mm',
                                style: VeayosTypography.caption.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: VeayosSpace.s2,
                            children: [
                              VeayosButton(
                                label: 'Select',
                                variant: VeayosButtonVariant.ghost,
                                size: VeayosButtonSize.sm,
                                onPressed: () => setState(
                                  () => _syncMarginControllers(item),
                                ),
                              ),
                              VeayosButton(
                                label: 'Preview',
                                variant: VeayosButtonVariant.secondary,
                                size: VeayosButtonSize.sm,
                                onPressed: () {
                                  setState(() => _syncMarginControllers(item));
                                  _openPreview(item);
                                },
                              ),
                              if (item.status !=
                                  ClinicLetterheadStatus.approved)
                                VeayosButton(
                                  label: 'Approve template',
                                  size: VeayosButtonSize.sm,
                                  onPressed: (_submitting || isOffline)
                                      ? null
                                      : () => _handleApprove(item),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive A4 (`210 × 297 mm`) white-paper preview overlay with opacity slider & dark Devanagari sample text.
class LetterheadA4PreviewDialog extends StatefulWidget {
  /// Creates a [LetterheadA4PreviewDialog].
  const LetterheadA4PreviewDialog({
    super.key,
    required this.versionLabel,
    required this.status,
    required this.imageBytes,
    required this.headerMm,
    required this.footerMm,
    required this.leftMm,
    required this.rightMm,
    required this.doctorName,
    required this.doctorRegNumber,
  });

  final String versionLabel;
  final ClinicLetterheadStatus? status;
  final Uint8List? imageBytes;
  final double headerMm;
  final double footerMm;
  final double leftMm;
  final double rightMm;
  final String doctorName;
  final String doctorRegNumber;

  @override
  State<LetterheadA4PreviewDialog> createState() =>
      _LetterheadA4PreviewDialogState();
}

class _LetterheadA4PreviewDialogState extends State<LetterheadA4PreviewDialog> {
  double _opacity = 1.0;
  RxInstructionLanguage _sampleLang = RxInstructionLanguage.english;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    const inkDark = Color(0xFF0F172A);
    final phrase = RxPhraseCatalog.formatDosageInstruction(
      language: _sampleLang,
      frequency: '1-0-1',
      mealTiming: 'After food',
      route: 'Oral',
      durationDays: 5,
    );

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 820),
        child: Padding(
          padding: const EdgeInsets.all(VeayosSpace.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'A4 Overlay Preview — ${widget.versionLabel}',
                      style: VeayosTypography.headingH3.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  if (widget.status != null)
                    VeayosChip(
                      label: widget.status!.badgeLabel,
                      tone: widget.status == ClinicLetterheadStatus.approved
                          ? VeayosChipTone.success
                          : VeayosChipTone.neutral,
                    ),
                  const SizedBox(width: VeayosSpace.s2),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s2),
              Wrap(
                spacing: VeayosSpace.s3,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Overlay opacity: ${(_opacity * 100).round()}%',
                    style: VeayosTypography.label.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: Slider(
                      value: _opacity,
                      min: 0.1,
                      max: 1.0,
                      divisions: 9,
                      activeColor: c.actionPrimary,
                      onChanged: (v) => setState(() => _opacity = v),
                    ),
                  ),
                  for (final lang in RxInstructionLanguage.values)
                    ChoiceChip(
                      label: Text(lang.label),
                      selected: _sampleLang == lang,
                      onSelected: (_) => setState(() => _sampleLang = lang),
                    ),
                ],
              ),
              const SizedBox(height: VeayosSpace.s3),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 210 / 297,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: c.borderDefault, width: 1.5),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x22000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final w = constraints.maxWidth;
                          final h = constraints.maxHeight;
                          final leftPx = (widget.leftMm / 210.0) * w;
                          final rightPx = (widget.rightMm / 210.0) * w;
                          final topPx = (widget.headerMm / 297.0) * h;
                          final bottomPx = (widget.footerMm / 297.0) * h;

                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              if (widget.imageBytes != null &&
                                  widget.imageBytes!.isNotEmpty)
                                Opacity(
                                  opacity: _opacity,
                                  child: Image.memory(
                                    widget.imageBytes!,
                                    fit: BoxFit.contain,
                                  ),
                                )
                              else
                                Center(
                                  child: Text(
                                    'A4 Letterhead Paper (210 × 297 mm)',
                                    style: VeayosTypography.caption.copyWith(
                                      color: Colors.black38,
                                    ),
                                  ),
                                ),
                              Positioned(
                                left: leftPx,
                                right: rightPx,
                                top: topPx,
                                bottom: bottomPx,
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: c.actionPrimary,
                                      width: 1.5,
                                    ),
                                    color: Colors.white.withValues(alpha: 0.78),
                                  ),
                                  child: SingleChildScrollView(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.actionPrimary,
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: const Text(
                                            'SAFE WRITING AREA',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 9,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        const Text(
                                          'Sample Patient · 34y / Female · UHID TEST-001',
                                          style: TextStyle(
                                            color: inkDark,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        const Text(
                                          'Diagnosis: Acute Upper Respiratory Infection [J06.9]',
                                          style: TextStyle(
                                            color: inkDark,
                                            fontSize: 10,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Rx 1. Paracetamol 650 mg — $phrase',
                                          style: const TextStyle(
                                            color: inkDark,
                                            fontSize: 10,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          '${widget.doctorName} · Reg. No: ${widget.doctorRegNumber}',
                                          style: const TextStyle(
                                            color: inkDark,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: VeayosSpace.s3),
              Align(
                alignment: Alignment.centerRight,
                child: VeayosButton(
                  label: 'Close',
                  variant: VeayosButtonVariant.secondary,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
