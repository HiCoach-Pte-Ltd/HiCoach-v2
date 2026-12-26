import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/pressable.dart';
import 'package:hi_coach/core/widgets/radio_row.dart';
import 'package:material_ui/material_ui.dart';

/// Whether what [finder] finds (a button, a row, or the words on one) does
/// anything when pressed.
bool canPress(WidgetTester t, Finder finder) {
  final pressable = find.byWidgetPredicate(
    (w) =>
        w is ButtonStyleButton ||
        w is IconButton ||
        w is HcPressable ||
        w is HcRadioRow,
  );
  Finder found = find.descendant(
    of: finder.first,
    matching: pressable,
    matchRoot: true,
  );
  if (found.evaluate().isEmpty) {
    found = find.ancestor(of: finder.first, matching: pressable);
  }
  return switch (t.widget(found.first)) {
    final ButtonStyleButton b => b.enabled,
    final IconButton b => b.onPressed != null,
    final HcPressable p => p.onTap != null,
    final HcRadioRow r => r.onTap != null,
    final other => throw StateError('$other'),
  };
}
