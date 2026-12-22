import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';

/// Design-system TextField: label above (14px medium), a 48px-tall box,
/// optional error text below in Danger (never colour alone: the text says it).
class HcTextField extends StatelessWidget {
  const HcTextField({
    super.key,
    required this.label,
    required this.controller,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.obscureText = false,
    this.enabled = true,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
    this.maxLength,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters = const [],
    this.maxLines = 1,
  });

  final String label;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final bool obscureText;
  final bool enabled;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// The most characters the field takes; typing stops there (no counter).
  final int? maxLength;
  final TextCapitalization textCapitalization;

  /// Applied before [maxLength].
  final List<TextInputFormatter> inputFormatters;

  /// How many lines the box grows to as the text wraps (one line by default).
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The label is the box's name for a screen reader, so the words above
        // the box aren't read a second time on their own.
        ExcludeSemantics(
          child: Text(label, style: HiCoachText.label.copyWith(color: c.ink)),
        ),
        const SizedBox(height: 6),
        Semantics(
          label: label,
          child: TextField(
            controller: controller,
            minLines: 1,
            maxLines: maxLines,
            enabled: enabled,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            autofillHints: autofillHints,
            obscureText: obscureText,
            autocorrect: false,
            enableSuggestions: !obscureText,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            textCapitalization: textCapitalization,
            inputFormatters: [
              ...inputFormatters,
              if (maxLength != null)
                LengthLimitingTextInputFormatter(maxLength),
            ],
            style: HiCoachText.bodyText.copyWith(color: c.ink),
            cursorColor: c.emerald700,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            decoration: InputDecoration(
              isDense: false,
              errorText: errorText,
              // A server's sentence is longer than one line on a phone, and
              // longer still with large text: never cut short.
              errorMaxLines: 10,
              errorStyle: HiCoachText.caption.copyWith(
                color: c.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
