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

/// The splits that count: a word broken at its own hyphen ("no-show") reads
/// as one, and an address too long for the line has nowhere else to go.
List<String> brokenWords(WidgetTester t) => [
  for (final split in splitWords(t))
    if (!RegExp(r'^"[^"]*(\w-\w|@|/)').hasMatch(split)) split,
];

/// Every line of text on screen that breaks between a time and its "am" or
/// "pm", or a length and its "h" or "min".
List<String> splitTimes(WidgetTester t) {
  final found = <String>{};
  for (final object in t.allRenderObjects) {
    if (object is! RenderParagraph || !object.attached) continue;
    final text = object.text.toPlainText(includeSemanticsLabels: false);
    for (final match in RegExp(r'\d ([ap]m|h|min)\b').allMatches(text)) {
      final boxes = object.getBoxesForSelection(
        TextSelection(baseOffset: match.start, extentOffset: match.end),
      );
      if ({for (final b in boxes) b.top.round()}.length > 1) found.add(text);
    }
  }
  return found.toList();
}
