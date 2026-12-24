import 'dart:ui' show CheckedState, SemanticsRole, Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// The screen as a screen reader would read it, one line for each stop:
///
///     Your card, heading
///     Remove Visa ending 4242, button
///     Email, lisa@example.sg, text field
///     (told) That code has expired.
///
/// "(told)" is a live region, read by itself when it appears or changes.
/// Newlines inside a stop are shown as " / ". A page under a sheet or a dialog
/// isn't read. No screen reader is used: this is what one is given.
List<String> readAloud(WidgetTester t) => [
  for (final d in readingOrder(t))
    if (!d.flagsCollection.isHidden && (_words(d) != '' || _acts(d))) _line(d),
];

/// Every piece the screen reader is given, in the same order.
List<SemanticsData> readingOrder(WidgetTester t) {
  final out = <SemanticsData>[];
  void visit(SemanticsNode node) {
    if (node.isMergedIntoParent) return;
    final data = node.getSemanticsData();
    // A page or sheet itself: its name is told when it opens, and neither
    // VoiceOver nor TalkBack ever stops at it.
    if (!data.flagsCollection.scopesRoute) out.add(data);
    node
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        .forEach(visit);
  }

  visit(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}

String _words(SemanticsData d) => [
  d.label,
  d.value,
  d.hint,
  d.tooltip,
].where((w) => w.isNotEmpty).join(', ').replaceAll('\n', ' / ');

bool _acts(SemanticsData d) =>
    d.flagsCollection.isButton ||
    d.flagsCollection.isTextField ||
    d.hasAction(SemanticsAction.tap);

/// Whether its kind is said, so that a tap is expected.
bool _says(SemanticsData d) {
  final f = d.flagsCollection;
  return f.isButton ||
      f.isLink ||
      f.isTextField ||
      d.role == SemanticsRole.tab ||
      f.isChecked != CheckedState.none ||
      f.isToggled != Tristate.none;
}

String _line(SemanticsData d) {
  final f = d.flagsCollection;
  final said = [
    if (_words(d) != '') _words(d) else '(no words)',
    if (f.isHeader) 'heading',
    if (f.isTextField) 'text field',
    if (f.isButton) 'button',
    if (f.isLink) 'link',
    if (f.isImage) 'image',
    if (_acts(d) && !_says(d)) 'can be tapped',
    if (f.isSlider || d.hasAction(SemanticsAction.increase)) 'adjustable',
    if (d.role == SemanticsRole.tab) 'tab',
    if (f.isChecked == CheckedState.isTrue) 'checked',
    if (f.isChecked == CheckedState.isFalse) 'not checked',
    if (f.isToggled == Tristate.isTrue) 'on',
    if (f.isToggled == Tristate.isFalse) 'off',
    if (f.isSelected == Tristate.isTrue) 'selected',
    if (f.isExpanded == Tristate.isTrue) 'expanded',
    if (f.isExpanded == Tristate.isFalse) 'collapsed',
    if (f.isEnabled == Tristate.isFalse) 'disabled',
  ].join(', ');
  return f.isLiveRegion ? '(told) $said' : said;
}
