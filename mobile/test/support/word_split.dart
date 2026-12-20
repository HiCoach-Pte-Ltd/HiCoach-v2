import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every word on screen that is split across two lines, as `"word" in
/// "its text"`. Text may wrap between words, never inside one (brand: "let
/// containers grow"; antislop R-03). Use with the app's own fonts
/// (`loadAppFonts`): the test font draws every letter as a wide square.
List<String> splitWords(WidgetTester t) {
  final found = <String>{};
  for (final object in t.allRenderObjects) {
    if (object is! RenderParagraph || !object.attached) continue;
    final text = object.text.toPlainText(includeSemanticsLabels: false);
    for (final match in RegExp(r'\S+').allMatches(text)) {
      if (match.end - match.start < 2) continue;
      final boxes = object.getBoxesForSelection(
        TextSelection(baseOffset: match.start, extentOffset: match.end),
      );
      final lines = {for (final b in boxes) b.top.round()};
      if (lines.length > 1) found.add('"${match.group(0)}" in "$text"');
    }
  }
  return found.toList();
}
