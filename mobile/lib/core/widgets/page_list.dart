import 'package:flutter/widgets.dart';

import 'hc_text_field.dart';

/// A page that scrolls, read out in the order it is on the screen: Flutter
/// otherwise joins the loose words of one child of a list into one piece, read
/// before the headings and buttons between them.
class HcPageList extends StatelessWidget {
  const HcPageList({
    super.key,
    this.physics,
    this.padding,
    required this.children,
    this.end,
  });

  final ScrollPhysics? physics;
  final EdgeInsetsGeometry? padding;
  final List<Widget> children;

  /// The page's foot when it has no room to stay in place (HcPageFoot), after
  /// the last of [children] and built with it: a list builds what is far off
  /// only when it is scrolled to.
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final rows = inReadingOrder(children);
    // Every row has the same shape, the last too: when a line comes or goes
    // under a box being typed in, the box is the same one, with its cursor and
    // the keyboard.
    return ListView(
      physics: physics,
      padding: padding,
      children: [
        for (final (i, row) in rows.indexed)
          Column(
            key: row.key,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [row, if (i == rows.length - 1) ?end],
          ),
        if (rows.isEmpty) ?end,
      ],
    );
  }
}

/// [children] of a page, each read out on its own, in the order it is on the
/// screen. A box to type in is known by its controller, so it is the same box
/// when a line comes or goes over it: a new one would send the cursor, and the
/// next letters typed, back to the box before.
List<Widget> inReadingOrder(List<Widget> children) => [
  for (final child in children)
    Semantics(
      key: child is HcTextField ? ObjectKey(child.controller) : null,
      explicitChildNodes: true,
      child: child,
    ),
];
