import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'whole_text.dart';

/// A value with a minus and a plus beside it, for choosing one amount in small
/// steps. Shows the words it is given and works out nothing: [onLess] and
/// [onMore] are null at the ends (the buttons are then disabled). [sub] is the
/// small line under the value ("of 1 h"). Each button is 48 by 48.
class HcStepper extends StatelessWidget {
  const HcStepper({
    super.key,
    required this.value,
    this.sub,
    required this.onLess,
    required this.onMore,
    required this.lessLabel,
    required this.moreLabel,
  });

  final String value;
  final String? sub;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  /// Screen-reader and long-press words for the buttons ("Give back less").
  final String lessLabel;
  final String moreLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: HiCoachShape.space16,
      children: [
        _StepButton(
          icon: Symbols.remove_rounded,
          label: lessLabel,
          onTap: onLess,
        ),
        // Between the buttons, however large the text: "More" ran off a small
        // phone.
        Flexible(
          child: Semantics(
            container: true,
            liveRegion: true,
            label: sub == null ? value : '$value, $sub',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 96),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HcWholeWords(
                    value,
                    textAlign: TextAlign.center,
                    style: HiCoachText.title1.copyWith(color: c.ink),
                  ),
                  if (sub != null)
                    HcWholeWords(
                      sub!,
                      textAlign: TextAlign.center,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                ],
              ),
            ),
          ),
        ),
        _StepButton(icon: Symbols.add_rounded, label: moreLabel, onTap: onMore),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final disabled = onTap == null;
    return IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: Icon(icon, color: disabled ? c.grey2 : c.ink),
      style:
          IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            fixedSize: const Size(48, 48),
            backgroundColor: disabled ? c.paper2 : c.paper,
            shape: const CircleBorder(),
          ).copyWith(
            side: hcButtonSide(c, rest: BorderSide(color: c.line)),
          ),
    );
  }
}
