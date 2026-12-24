import 'package:flutter/widgets.dart';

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
    final last = rows.isEmpty ? null : rows.removeLast();
    return ListView(
      physics: physics,
      padding: padding,
      children: [
        ...rows,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [?last, ?end],
        ),
      ],
    );
  }
}

/// [children] of a page, each read out on its own, in the order it is on the
/// screen.
List<Widget> inReadingOrder(List<Widget> children) => [
  for (final child in children)
    Semantics(explicitChildNodes: true, child: child),
];
