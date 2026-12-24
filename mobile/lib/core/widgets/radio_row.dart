import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'milestone_row.dart' show HcList;
import 'pressable.dart';
import 'whole_text.dart';

/// One choice in a short list where exactly one answer applies
/// (design/system/project/components/RadioRow): an empty Grey 2 ring and
/// regular words when not chosen, an Emerald 700 ring with a filled dot and
/// semibold words when chosen (never colour alone), Emerald 50 while pressed,
/// Grey words on Paper 2 when disabled ([onTap] null). At least 48 high. Put
/// the rows in an [HcRadioList].
///
/// [multiple]: one of a list where several can be chosen. The ring becomes a
/// rounded square, filled Emerald 700 with a white tick when chosen.
class HcRadioRow extends StatelessWidget {
  const HcRadioRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.multiple = false,
  });

  final String label;
  final bool selected;
  final bool multiple;

  /// Null makes the row disabled.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final disabled = onTap == null;
    return HcPressable(
      onTap: onTap,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        button: true,
        inMutuallyExclusiveGroup: !multiple,
        checked: selected,
        enabled: !disabled,
        excludeSemantics: true,
        label: label,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          color: disabled ? c.paper2 : (pressed ? c.emerald50 : c.paper),
          child: Row(
            spacing: HiCoachShape.space12,
            children: [
              if (multiple)
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: selected ? c.emerald700 : null,
                    border: Border.all(
                      color: selected ? c.emerald700 : c.grey2,
                      width: 2,
                    ),
                  ),
                  child: selected
                      ? Icon(Symbols.check_rounded, size: 16, color: c.paper)
                      : null,
                )
              else
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? c.emerald700 : c.grey2,
                      width: 2,
                    ),
                  ),
                  child: selected
                      ? Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.emerald700,
                          ),
                        )
                      : null,
                ),
              Expanded(
                child: HcWholeWords(
                  label,
                  style:
                      (selected ? HiCoachText.bodyStrong : HiCoachText.bodyText)
                          .copyWith(color: disabled ? c.grey : c.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rows of one choice, in a list with dividers, as a radio group.
class HcRadioList extends StatelessWidget {
  const HcRadioList({super.key, this.label, required this.children});

  /// What is being chosen, for screen readers. Null when the words right above
  /// the list say it: a screen reader would read them twice.
  final String? label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    child: HcList(children: children),
  );
}
