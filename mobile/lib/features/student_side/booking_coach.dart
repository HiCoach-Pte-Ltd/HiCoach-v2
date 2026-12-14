import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'booking_models.dart';

/// The 2px focus ring for a button on Ink: Emerald 400, as the theme's
/// Emerald 700 barely shows there. [rest] is the edge without focus.
ButtonStyle inkFocusRing(HiCoachColors c, {BorderSide? rest}) => ButtonStyle(
  side: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: c.emerald400, width: 2)
        : rest,
  ),
);

/// The verified badge on the Ink band (docs/brand.md: the 26px Emerald 500
/// seal and "Verified Coach"). A tap shows or hides the API's line under it;
/// a screen reader hears the spoken label and the line together.
class CoachBadgeButton extends StatefulWidget {
  const CoachBadgeButton({super.key, required this.badge});

  final CoachBadge badge;

  @override
  State<CoachBadgeButton> createState() => _CoachBadgeButtonState();
}

class _CoachBadgeButtonState extends State<CoachBadgeButton> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final badge = widget.badge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Out by its padding, so the seal lines up with the price lines.
        Transform.translate(
          offset: const Offset(-HiCoachShape.space4, 0),
          child: TextButton(
            onPressed: () => setState(() => _open = !_open),
            style: inkFocusRing(c).copyWith(
              minimumSize: const WidgetStatePropertyAll(Size(44, 44)),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: HiCoachShape.space4),
              ),
              shape: const WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(HiCoachShape.radiusSm),
                  ),
                ),
              ),
              foregroundColor: WidgetStatePropertyAll(c.emerald400),
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) =>
                    states.contains(WidgetState.pressed) ? c.ink2 : null,
              ),
            ),
            child: Semantics(
              label: '${badge.spoken}. ${badge.line}',
              expanded: _open,
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: c.emerald500,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Symbols.check_rounded,
                        size: 18,
                        weight: 700,
                        color: c.ink,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        badge.label,
                        style: HiCoachText.labelStrong.copyWith(
                          color: c.emerald400,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Already in the button's label for a screen reader.
        if (_open)
          ExcludeSemantics(
            child: Text(
              badge.line,
              style: HiCoachText.label.copyWith(color: c.paper),
            ),
          ),
      ],
    );
  }
}

/// The coach's tags as small chips, as on the Find a coach card.
class CoachTagChips extends StatelessWidget {
  const CoachTagChips({super.key, required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space4),
      child: Wrap(
        spacing: HiCoachShape.space4,
        runSpacing: HiCoachShape.space4,
        children: [
          for (final tag in tags)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: HiCoachShape.space8,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: c.paper2,
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
              ),
              child: Text(
                tag,
                style: HiCoachText.caption.copyWith(color: c.ink),
              ),
            ),
        ],
      ),
    );
  }
}
