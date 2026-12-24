import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';

/// The 2px Emerald 700 ring (docs/brand.md, "States") around a control that
/// only tints itself when Tab reaches it: an InkWell, a menu button.
/// It goes outside a Material with a border, which would paint over the ring.
/// `HcPressable` and the theme's buttons draw their own.
class HcFocusRing extends StatefulWidget {
  const HcFocusRing({
    super.key,
    required this.radius,
    this.onDark = false,
    required this.child,
  });

  /// The corners of [child].
  final BorderRadius radius;

  /// Drawn on Ink or Ink 2, where the ring is Emerald 400.
  final bool onDark;
  final Widget child;

  @override
  State<HcFocusRing> createState() => _HcFocusRingState();
}

class _HcFocusRingState extends State<HcFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      // A tap focuses too, but only the keyboard needs to see where it is.
      onFocusChange: (focused) => setState(
        () => _focused =
            focused &&
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional,
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: _focused
              ? Border.all(
                  color: widget.onDark ? c.emerald400 : c.emerald700,
                  width: 2,
                )
              : null,
          borderRadius: widget.radius,
        ),
        child: widget.child,
      ),
    );
  }
}

/// A day of Flutter's calendar, for `showDatePicker`'s `dayBuilder`: the ring
/// around the day the arrow keys are on. Its own mark is a tint of 1.2 to 1.
Widget hcCalendarDay(BuildContext context, CalendarDatePickerDayDetails day) =>
    DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: ShapeDecoration(
        shape: CircleBorder(
          side:
              day.states.contains(WidgetState.focused) &&
                  FocusManager.instance.highlightMode ==
                      FocusHighlightMode.traditional
              ? BorderSide(color: context.colors.emerald700, width: 2)
              : BorderSide.none,
        ),
      ),
      child: day.child,
    );
