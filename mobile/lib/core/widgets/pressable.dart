import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';

/// Tap handling with a pressed flag, for the Emerald 50 / Emerald 600 pressed
/// look shared by cards, segments and tabs. Not tappable when [onTap] is null.
///
/// It also works without a mouse or finger: Tab reaches it, Enter or Space
/// taps it, and focus shows the 2px Emerald 700 ring (docs/brand.md, "States"),
/// Emerald 400 on Ink.
/// A mouse gets the hand cursor and a faint Ink tint while over it.
class HcPressable extends StatefulWidget {
  const HcPressable({
    super.key,
    required this.onTap,
    required this.builder,
    this.radius = BorderRadius.zero,
    this.onDark = false,
    this.tapInBuilder = false,
  });

  /// The [builder]'s own `Semantics(container: true, onTap: ...)` carries the
  /// tap, so a screen reader finds the card's words and its tap on one node.
  /// Without it the tap sits on a node of its own, with no words, above the
  /// builder's.
  final bool tapInBuilder;

  final VoidCallback? onTap;
  final Widget Function(BuildContext context, bool pressed) builder;

  /// The corners of what [builder] draws, so the focus ring and hover tint
  /// follow its shape. Rows inside a list leave it square.
  final BorderRadius radius;

  /// Drawn on Ink or Ink 2: the hover tint is Paper instead of Ink, and the
  /// ring Emerald 400.
  final bool onDark;

  @override
  State<HcPressable> createState() => _HcPressableState();
}

Color _hoverTint(HiCoachColors c, bool onDark) =>
    onDark ? c.paper.withValues(alpha: 0.08) : c.ink.withValues(alpha: 0.04);

class _HcPressableState extends State<HcPressable> {
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;

  static const _keys = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  };

  void _set(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(context, _pressed);
    final onTap = widget.onTap;
    if (onTap == null) return child;
    final c = context.colors;
    return FocusableActionDetector(
      // Each caller already gives screen readers a labelled button; keyboard
      // focus does not need a second semantics node around it.
      includeFocusSemantics: false,
      shortcuts: _keys,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onTap();
            return null;
          },
        ),
      },
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hovered = v),
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: widget.tapInBuilder,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: onTap,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            // Hover: a tint distinct from the pressed look, never colour alone
            // (the cursor changes too).
            color: _hovered && !_pressed ? _hoverTint(c, widget.onDark) : null,
            border: _focused
                ? Border.all(
                    color: widget.onDark ? c.emerald400 : c.emerald700,
                    width: 2,
                  )
                : null,
            borderRadius: widget.radius,
          ),
          child: child,
        ),
      ),
    );
  }
}
