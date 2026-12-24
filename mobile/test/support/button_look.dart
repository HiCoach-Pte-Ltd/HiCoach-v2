import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:material_ui/material_ui.dart';

const _c = HiCoachColors.brand;

Color? _wordsColour(WidgetTester t, String label) =>
    t.renderObject<RenderParagraph>(find.text(label).last).text.style?.color;

/// The quiet way out of a question is Emerald 700 words (docs/brand.md,
/// "Core components").
void expectWayOut(WidgetTester t, String label) =>
    expect(_wordsColour(t, label), _c.emerald700);

/// Another choice beside the main one is Ink words: nothing is cancelled yet.
void expectOtherChoice(WidgetTester t, String label) =>
    expect(_wordsColour(t, label), _c.ink);

/// What can't be undone is Danger words and a 1.5px Danger edge on Paper.
void expectDangerButton(WidgetTester t, String label) {
  expect(_wordsColour(t, label), _c.danger);
  final button = t.widget<Material>(
    find
        .ancestor(of: find.text(label).last, matching: find.byType(Material))
        .first,
  );
  expect(button.color, _c.paper);
  final edge = (button.shape! as OutlinedBorder).side;
  expect((edge.color, edge.width), (_c.danger, 1.5));
}
