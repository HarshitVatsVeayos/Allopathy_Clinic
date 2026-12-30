// File: lib/core/widgets/veayos_field.dart
// Purpose: Design-system form Field supporting normal, focused, error, readonly, and disabled states.

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';

/// Visual state for [VeayosField].
enum VeayosFieldState {
  /// Editable default field.
  normal,

  /// Highlighted keyboard-focused field.
  focused,

  /// Validation error state.
  error,

  /// Read-only synced or calculated field.
  readonly,

  /// Disabled field.
  disabled,
}

/// Standardized input field using VEAYOS typography and border tokens.
class VeayosField extends StatelessWidget {
  /// Creates a [VeayosField].
  /// Set [isNumeric] to true for vitals, doses, amounts, and tokens so digits align in columns.
  const VeayosField({
    super.key,
    required this.label,
    this.value = '',
    this.hint,
    this.unit,
    this.errorText,
    this.state = VeayosFieldState.normal,
    this.isNumeric = false,
    this.obscureText = false,
    this.suffix,
    this.controller,
    this.focusNode,
    this.onSubmitted,
    this.onChanged,
  });

  final String label;
  final String value;
  final String? hint;
  final String? unit;
  final String? errorText;
  final VeayosFieldState state;
  final bool isNumeric;
  final bool obscureText;
  final Widget? suffix;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final isEditable =
        state == VeayosFieldState.normal ||
        state == VeayosFieldState.focused ||
        state == VeayosFieldState.error;

    final Color bg = switch (state) {
      VeayosFieldState.disabled => c.surfaceDisabled,
      VeayosFieldState.readonly => c.surfaceSunken,
      _ => c.surfaceDefault,
    };

    final Color borderColor = switch (state) {
      VeayosFieldState.focused => c.borderFocus,
      VeayosFieldState.error => c.borderCritical,
      _ => c.borderDefault,
    };

    final double borderWidth =
        (state == VeayosFieldState.focused || state == VeayosFieldState.error)
        ? VeayosStroke.focus
        : VeayosStroke.hairline;

    final TextStyle valueStyle =
        (isNumeric ? VeayosTypography.dataDefault : VeayosTypography.bodySmall)
            .copyWith(
              color: state == VeayosFieldState.disabled
                  ? c.textDisabled
                  : c.textPrimary,
            );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: VeayosTypography.label.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: VeayosSpace.s1),
        Container(
          height: VeayosSize.controlMd,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(VeayosRadius.md),
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          padding: const EdgeInsets.symmetric(horizontal: VeayosSpace.s3),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Expanded(
                child: isEditable && (onChanged != null || controller != null)
                    ? TextFormField(
                        controller: controller,
                        focusNode: focusNode,
                        obscureText: obscureText,
                        initialValue: controller == null ? value : null,
                        onChanged: onChanged,
                        onFieldSubmitted: onSubmitted,
                        style: valueStyle,
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: hint,
                          hintStyle: VeayosTypography.bodySmall.copyWith(
                            color: c.textTertiary,
                          ),
                          contentPadding: EdgeInsets.zero,
                        ),
                      )
                    : controller != null
                    ? ValueListenableBuilder<TextEditingValue>(
                        valueListenable: controller!,
                        builder: (context, textVal, _) {
                          final shown = textVal.text.isEmpty
                              ? (value.isEmpty ? (hint ?? '') : value)
                              : textVal.text;
                          final isPlaceholder =
                              textVal.text.isEmpty && value.isEmpty;
                          return Text(
                            shown,
                            style: isPlaceholder
                                ? VeayosTypography.bodySmall.copyWith(
                                    color: c.textTertiary,
                                  )
                                : valueStyle,
                            overflow: TextOverflow.ellipsis,
                          );
                        },
                      )
                    : Text(
                        value.isEmpty ? (hint ?? '') : value,
                        style: value.isEmpty
                            ? VeayosTypography.bodySmall.copyWith(
                                color: c.textTertiary,
                              )
                            : valueStyle,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              if (suffix != null) suffix!,
              if (unit != null) ...[
                const SizedBox(width: VeayosSpace.s2),
                Text(
                  unit!,
                  style: VeayosTypography.caption.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (state == VeayosFieldState.error && errorText != null) ...[
          const SizedBox(height: VeayosSpace.s1),
          Text(
            errorText!,
            style: VeayosTypography.caption.copyWith(color: c.textCritical),
          ),
        ],
      ],
    );
  }
}
