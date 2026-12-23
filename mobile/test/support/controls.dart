import 'dart:ui' show Size;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a screen reader can tap, with the words it says for each and its size.
List<({String words, Size size})> controls(WidgetTester t) {
  final found = <({String words, Size size})>[];
  void visit(SemanticsNode node) {
    if (!node.isMergedIntoParent) {
      final d = node.getSemanticsData();
      if (!d.flagsCollection.isHidden && d.hasAction(SemanticsAction.tap)) {
        found.add((
          words: [d.label, d.tooltip].where((s) => s.isNotEmpty).join(' '),
          size: node.rect.size,
        ));
      }
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return found;
}
