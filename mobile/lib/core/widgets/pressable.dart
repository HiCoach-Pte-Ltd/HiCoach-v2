import 'package:flutter/semantics.dart' show SemanticsRole;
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

  /// The [builder]'s own `HcTapSemantics(inBuilder: true, ...)` carries the
  /// tap, so a screen reader finds the card's words and its tap on one node.
  /// Without it the tap sits on a node of its own, with no words, above the
  /// builder's.
  final bool tapInBuilder;

  final VoidCallback? onTap;
  final Widget Function(BuildContext context, bool pressed) builder;

  /// The corners of what [builder] draws, so the focus ring and hover tint
  /// follow its shape. Rows inside a list leave it square: the list says which
  /// of its corners they fill ([HcRowCorners]).
  final BorderRadius radius;

  /// Drawn on Ink or Ink 2: the hover tint is Paper instead of Ink, and the
  /// ring Emerald 400.
  final bool onDark;

  @override
  State<HcPressable> createState() => _HcPressableState();
}

/// The corners a row fills in its list, which cuts what is drawn past them and
/// draws its own 1px edge on top.
class HcRowCorners extends InheritedWidget {
  const HcRowCorners({super.key, required this.corners, required super.child});

  final BorderRadius corners;

  @override
  bool updateShouldNotify(HcRowCorners old) => corners != old.corners;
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
    final row = widget.radius == BorderRadius.zero
        ? context.dependOnInheritedWidgetOfExactType<HcRowCorners>()
        : null;
    return FocusableActionDetector(
      // With the tap, which is on the same node. An [HcTapSemantics] says it
      // in place of this one.
      includeFocusSemantics: !widget.tapInBuilder,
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
                    // In a list, 1px further in: inside the list's own edge.
                    strokeAlign: row == null
                        ? BorderSide.strokeAlignInside
                        : BorderSide.strokeAlignInside * 2,
                  )
                : null,
            borderRadius: row?.corners ?? widget.radius,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The [Semantics] of a control drawn with [HcPressable], which also says that
/// the keyboard can reach it and when it is there. Without that a browser's
/// focus stays where it was, and a screen reader isn't told of the move.
///
/// It goes around the [HcPressable], or in its builder with [inBuilder].
class HcTapSemantics extends StatefulWidget {
  const HcTapSemantics({
    super.key,
    this.inBuilder = false,
    this.container = false,
    this.explicitChildNodes = false,
    this.excludeSemantics = false,
    this.header,
    this.button,
    this.link,
    this.image,
    this.enabled,
    this.selected,
    this.checked,
    this.expanded,
    this.inMutuallyExclusiveGroup,
    this.role,
    this.label,
    this.hint,
    required this.onTap,
    required this.child,
  });

  final bool inBuilder;
  final bool container;
  final bool explicitChildNodes;
  final bool excludeSemantics;
  final bool? header;
  final bool? button;
  final bool? link;
  final bool? image;
  final bool? enabled;
  final bool? selected;
  final bool? checked;
  final bool? expanded;
  final bool? inMutuallyExclusiveGroup;
  final SemanticsRole? role;
  final String? label;
  final String? hint;

  /// The [HcPressable]'s own; null when it takes no tap, and so no focus.
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<HcTapSemantics> createState() => _HcTapSemanticsState();
}

class _HcTapSemanticsState extends State<HcTapSemantics> {
  /// Sees the focus come to the [HcPressable] below, and takes none itself.
  final _around = FocusNode(
    canRequestFocus: false,
    skipTraversal: true,
    debugLabel: 'HcTapSemantics',
  );
  bool _focusBelow = false;

  @override
  void dispose() {
    _around.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final tappable = w.onTap != null;
    final own = w.inBuilder && tappable ? Focus.maybeOf(context) : null;
    final semantics = Semantics(
      container: w.container,
      explicitChildNodes: w.explicitChildNodes,
      excludeSemantics: w.excludeSemantics,
      header: w.header,
      button: w.button,
      link: w.link,
      image: w.image,
      enabled: w.enabled,
      selected: w.selected,
      checked: w.checked,
      expanded: w.expanded,
      inMutuallyExclusiveGroup: w.inMutuallyExclusiveGroup,
      role: w.role,
      label: w.label,
      hint: w.hint,
      onTap: w.onTap,
      focusable: tappable ? true : null,
      focused: tappable ? own?.hasPrimaryFocus ?? _focusBelow : null,
      onFocus: tappable
          ? () => (own ?? _around.traversalDescendants.firstOrNull)
                ?.requestFocus()
          : null,
      child: w.child,
    );
    if (w.inBuilder) return semantics;
    return Focus(
      focusNode: _around,
      includeSemantics: false,
      onFocusChange: (v) => setState(() => _focusBelow = v),
      child: semantics,
    );
  }
}
