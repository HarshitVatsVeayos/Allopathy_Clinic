// File: lib/core/widgets/veayos_date_field.dart
// Purpose: Calendar & optional time-slot date input matching VEAYOS field and theme tokens.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import 'veayos_field.dart';

/// Date input field with an interactive themed Calendar picker button (and optional Time picker).
/// Supports both manual `YYYY-MM-DD` keyboard entry and visual calendar picking.
class VeayosDateField extends StatefulWidget {
  /// Creates a [VeayosDateField].
  const VeayosDateField({
    super.key,
    required this.label,
    this.value = '',
    this.hint = 'YYYY-MM-DD',
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.firstDate,
    this.lastDate,
    this.initialDate,
    this.readOnly = false,
    this.allowClear = false,
    this.includeTime = false,
    this.errorText,
    this.state = VeayosFieldState.normal,
  });

  final String label;
  final String value;
  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final DateTime? initialDate;
  final bool readOnly;
  final bool allowClear;
  final bool includeTime;
  final String? errorText;
  final VeayosFieldState state;

  @override
  State<VeayosDateField> createState() => _VeayosDateFieldState();
}

class _VeayosDateFieldState extends State<VeayosDateField> {
  TextEditingController? _ownedCtrl;

  TextEditingController get _ctrl => widget.controller ?? _ownedCtrl!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _ownedCtrl = TextEditingController(text: widget.value);
    }
  }

  @override
  void didUpdateWidget(covariant VeayosDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == null &&
        _ownedCtrl != null &&
        widget.value != oldWidget.value &&
        widget.value != _ownedCtrl!.text) {
      _ownedCtrl!.text = widget.value;
    }
  }

  @override
  void dispose() {
    _ownedCtrl?.dispose();
    super.dispose();
  }

  DateTime _parseSeedDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length >= 10) {
      final parsed = DateTime.tryParse(trimmed.substring(0, 10));
      if (parsed != null) return parsed;
    }
    return widget.initialDate ?? DateTime.now();
  }

  TimeOfDay _parseSeedTime(String raw) {
    final match = RegExp(r'T(\d{2}):(\d{2})').firstMatch(raw.trim());
    if (match != null) {
      final h = int.tryParse(match.group(1)!) ?? 10;
      final m = int.tryParse(match.group(2)!) ?? 0;
      if (h >= 0 && h < 24 && m >= 0 && m < 60) {
        return TimeOfDay(hour: h, minute: m);
      }
    }
    return const TimeOfDay(hour: 10, minute: 0);
  }

  String _formatDate(DateTime d) {
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }

  Future<void> _openPicker() async {
    final first = widget.firstDate ?? DateTime(1920, 1, 1);
    final last = widget.lastDate ?? DateTime(2100, 12, 31);
    var seed = _parseSeedDate(_ctrl.text);
    if (seed.isBefore(first)) seed = first;
    if (seed.isAfter(last)) seed = last;

    final pickedDate = await showDatePicker(
      context: context,
      initialDate: seed,
      firstDate: first,
      lastDate: last,
      helpText: widget.label,
    );
    if (pickedDate == null || !mounted) return;

    var formatted = _formatDate(pickedDate);
    if (widget.includeTime) {
      final pickedTime = await showTimePicker(
        context: context,
        initialTime: _parseSeedTime(_ctrl.text),
        helpText: 'Select Appointment Time',
      );
      if (!mounted) return;
      final time = pickedTime ?? _parseSeedTime(_ctrl.text);
      final hh = time.hour.toString().padLeft(2, '0');
      final mm = time.minute.toString().padLeft(2, '0');
      formatted = '${formatted}T$hh:$mm:00Z';
    }

    _ctrl.text = formatted;
    widget.onChanged?.call(formatted);
    setState(() {});
  }

  void _clearDate() {
    _ctrl.clear();
    widget.onChanged?.call('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final effectiveState = widget.readOnly
        ? VeayosFieldState.readonly
        : widget.state;
    final interactive =
        !widget.readOnly &&
        effectiveState != VeayosFieldState.disabled &&
        effectiveState != VeayosFieldState.readonly;

    return VeayosField(
      label: widget.label,
      hint: widget.hint,
      isNumeric: true,
      controller: _ctrl,
      state: effectiveState,
      errorText: widget.errorText,
      onChanged: (v) {
        widget.onChanged?.call(v);
        if (widget.allowClear) setState(() {});
      },
      onSubmitted: widget.onSubmitted,
      suffix: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (interactive && widget.allowClear)
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _ctrl,
              builder: (context, val, _) {
                if (val.text.trim().isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(VeayosRadius.sm),
                    onTap: _clearDate,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(Icons.close, size: 14, color: c.textTertiary),
                    ),
                  ),
                );
              },
            ),
          if (interactive)
            Tooltip(
              message: widget.includeTime
                  ? 'Pick date & time'
                  : 'Open calendar picker',
              child: InkWell(
                borderRadius: BorderRadius.circular(VeayosRadius.sm),
                onTap: _openPicker,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: c.surfaceBrandSubtle,
                    borderRadius: BorderRadius.circular(VeayosRadius.sm),
                  ),
                  child: Icon(
                    widget.includeTime
                        ? Icons.event_available_outlined
                        : Icons.calendar_month_outlined,
                    size: 16,
                    color: c.actionPrimary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
