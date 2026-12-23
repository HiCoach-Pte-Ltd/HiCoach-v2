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
  });

  final ScrollPhysics? physics;
  final EdgeInsetsGeometry? padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    physics: physics,
    padding: padding,
    children: inReadingOrder(children),
  );
}

/// [children] of a page, each read out on its own, in the order it is on the
/// screen.
List<Widget> inReadingOrder(List<Widget> children) => [
  for (final child in children)
    Semantics(explicitChildNodes: true, child: child),
];
