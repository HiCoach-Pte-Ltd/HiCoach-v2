import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:material_ui/material_ui.dart';

/// The marks of a chart (squares, bars and keys, at most [tallest] high) in
/// [card] that can't be told from its white: neither the fill nor its edge is
/// 3 to 1 on Paper. A bar's track and a picked row's tint don't count.
List<Color> paleFills(WidgetTester t, Finder card, {double tallest = 100}) {
  const c = HiCoachColors.brand;
  bool seen(Color x) =>
      (c.paper.computeLuminance() + 0.05) / (x.computeLuminance() + 0.05) >= 3;
  final boxes = find.descendant(of: card, matching: find.byType(DecoratedBox));
  final fills = [
    for (final e in boxes.evaluate())
      if ((e.widget as DecoratedBox).decoration
          case BoxDecoration(
            color: final fill?,
            :final border,
            shape: BoxShape.rectangle,
          )
          when e.size!.height <= tallest &&
              fill != c.paper2 &&
              fill != c.emerald50)
        (fill, border is Border ? border.top : BorderSide.none),
  ];
  expect(fills, isNotEmpty);
  return [
    for (final (fill, edge) in fills)
      if (!seen(fill) && !(edge != BorderSide.none && seen(edge.color))) fill,
  ];
}
