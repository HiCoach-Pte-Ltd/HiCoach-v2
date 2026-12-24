import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';
import 'whole_text.dart';

/// "Why? (optional)" under a cancelling reason, for a lesson or a class: the
/// API's `detail` codes and their words as pills, one at most, then who sees
/// the answer. Tapping the chosen one unpicks it. Off while [onChanged] is
/// null.
class HcWhyPicker extends StatelessWidget {
  const HcWhyPicker({
    super.key,
    required this.whys,
    required this.chosen,
    required this.caption,
    required this.onChanged,
  });

  final Map<String, String> whys;
  final String? chosen;
  final String caption;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final changed = onChanged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        Text(
          'Why? (optional)',
          style: HiCoachText.label.copyWith(color: c.ink),
        ),
        Wrap(
          spacing: HiCoachShape.space8,
          runSpacing: HiCoachShape.space8,
          children: [
            for (final MapEntry(:key, :value) in whys.entries)
              _WhyChip(
                key: ValueKey('cancel-detail-$key'),
                label: value,
                chosen: chosen == key,
                onTap: changed == null
                    ? null
                    : () => changed(chosen == key ? null : key),
              ),
          ],
        ),
        Text(caption, style: HiCoachText.caption.copyWith(color: c.grey)),
      ],
    );
  }
}

/// One why to pick: a pill, with a tick and semibold words when chosen
/// (never colour alone). Tapping a chosen one unpicks it.
class _WhyChip extends StatelessWidget {
  const _WhyChip({
    super.key,
    required this.label,
    required this.chosen,
    required this.onTap,
  });

  final String label;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcPressable(
      radius: BorderRadius.circular(HiCoachShape.radiusPill),
      onTap: onTap,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        button: true,
        selected: chosen,
        excludeSemantics: true,
        label: label,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space12,
            vertical: HiCoachShape.space8,
          ),
          decoration: BoxDecoration(
            color: chosen || pressed ? c.emerald50 : c.paper,
            borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
            border: Border.all(
              color: chosen ? c.emerald700 : c.line,
              width: chosen ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: HiCoachShape.space4,
            children: [
              if (chosen)
                Icon(Symbols.check_rounded, size: 16, color: c.emerald700),
              // A long why wraps on a narrow phone rather than overflowing.
              Flexible(
                child: HcWholeWords(
                  label,
                  style:
                      (chosen ? HiCoachText.bodyStrong : HiCoachText.bodyText)
                          .copyWith(color: c.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
