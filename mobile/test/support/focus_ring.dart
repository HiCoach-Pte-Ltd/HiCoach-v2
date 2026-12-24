import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:material_ui/material_ui.dart';

/// One press of Tab, with everything it moves settled.
Future<FocusNode> pressTab(WidgetTester t) async {
  await t.sendKeyEvent(LogicalKeyboardKey.tab);
  await t.pumpAndSettle();
  return FocusManager.instance.primaryFocus!;
}

/// The words of what the keyboard is on, "" when it has none (an icon).
String focusedWords() {
  final words = <String>[];
  void visit(Element e) {
    if (e.widget case Text(:final data?)) words.add(data);
    e.visitChildren(visit);
  }

  (FocusManager.instance.primaryFocus!.context! as Element).visitChildren(
    visit,
  );
  return words.join(' ');
}

/// Whether what the keyboard is on wears the 2px ring as drawn (docs/brand.md,
/// "States"): Emerald 700, or Emerald 400 on Ink, at the middle of at least
/// three of its four edges (a scroll view may cut the fourth).
Future<bool> wearsFocusRing(WidgetTester t) async {
  final view = t.binding.renderViews.first;
  final size = view.size;
  final pixels = (await t.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      Offset.zero & size,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!;
  }))!;
  const c = HiCoachColors.brand;
  bool ring(Offset p) {
    if (!(Offset.zero & size).contains(p)) return false;
    final at = (p.dy.floor() * size.width.toInt() + p.dx.floor()) * 4;
    // A curve blends an edge a little into what is beside it, and a button's
    // faint focus tint lies over its ring.
    return [c.emerald700, c.emerald400].any(
      (color) =>
          (pixels.getUint8(at) - color.r * 255).abs() < 24 &&
          (pixels.getUint8(at + 1) - color.g * 255).abs() < 24 &&
          (pixels.getUint8(at + 2) - color.b * 255).abs() < 24,
    );
  }

  final box = FocusManager.instance.primaryFocus!.rect;
  final edges = {
    box.topCenter: const Offset(0, 1),
    box.bottomCenter: const Offset(0, -1),
    box.centerLeft: const Offset(1, 0),
    box.centerRight: const Offset(-1, 0),
  };
  return edges.entries
          .where(
            (edge) => [
              for (var i = -3; i <= 3; i++)
                edge.key + edge.value * i.toDouble(),
            ].any(ring),
          )
          .length >=
      3;
}
