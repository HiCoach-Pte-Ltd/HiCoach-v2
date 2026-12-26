import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/label_and_value.dart';

/// A titled group of fields on New lesson and the group class form.
class LinkSection extends StatelessWidget {
  const LinkSection({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        HcWholeWords(title, style: HiCoachText.title2.copyWith(color: c.ink)),
        ...children,
      ],
    );
  }
}

/// A labelled button that shows a value and opens its picker (the date).
class LinkFieldButton extends StatelessWidget {
  const LinkFieldButton({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;

  /// Null while the form is being sent.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(label, style: HiCoachText.label.copyWith(color: c.ink)),
        OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: Text(value),
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            minimumSize: const Size.fromHeight(HiCoachShape.tapTarget),
          ),
        ),
      ],
    );
  }
}

/// A labelled dropdown.
class LinkDropdown<T> extends StatelessWidget {
  const LinkDropdown({
    super.key,
    required this.label,
    this.saidLabel,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;

  /// What a screen reader says for [label] where a page has several alike:
  /// "Birth year, Chloe".
  final String? saidLabel;
  final T value;
  final Map<T, String> items;

  /// Null while the form is being sent.
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final onChanged = this.onChanged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        // The list's name for a screen reader, as a text box's label is.
        ExcludeSemantics(
          child: Text(label, style: HiCoachText.label.copyWith(color: c.ink)),
        ),
        MergeSemantics(
          child: Semantics(
            label: saidLabel ?? label,
            // Flutter's dropdown doesn't say when it is off.
            enabled: onChanged != null,
            child: DropdownButtonFormField<T>(
              initialValue: value,
              isExpanded: true,
              iconDisabledColor: c.grey,
              items: [
                for (final e in items.entries)
                  DropdownMenuItem(value: e.key, child: HcWholeWords(e.value)),
              ],
              // A null value is a choice of its own ("Choose a year") when T
              // allows it.
              onChanged: onChanged == null ? null : (v) => onChanged(v as T),
            ),
          ),
        ),
      ],
    );
  }
}

/// What the API says about a time: a warning, or in Danger why it can't be
/// used.
class LinkNotice extends StatelessWidget {
  const LinkNotice({super.key, required this.text, this.danger = false});

  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = danger ? c.danger : c.ink;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(HiCoachShape.space12),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: danger ? c.danger : c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          // Only the "can't" notice keeps a mark; the "i" added nothing
          // (Joshua, 9 Dec 2026).
          if (danger) Icon(Symbols.block_rounded, size: 18, color: color),
          Expanded(
            // It comes and goes with what is picked above it.
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                text,
                style: HiCoachText.label.copyWith(color: color),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Why the time or the price couldn't be checked, with the way on: "Set your
/// rate" for a sport that has none yet, else "Try again".
class LinkCheckFailed extends StatelessWidget {
  const LinkCheckFailed({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    return HcLabelAndValue(
      oneStop: false,
      gap: 0,
      label: HcWholeWords(
        error is ApiError ? error.message : "Couldn't check this time.",
        style: HiCoachText.label.copyWith(color: context.colors.danger),
      ),
      value: error is ApiError && error.code == 'rate_needed'
          ? TextButton(
              onPressed: () async {
                await context.push(Routes.fromSettings(Routes.setupRate));
                if (context.mounted) onRetry();
              },
              child: const Text('Set your rate'),
            )
          : TextButton(onPressed: onRetry, child: const Text('Try again')),
    );
  }
}
