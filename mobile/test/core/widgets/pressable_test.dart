import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/pressable.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump.dart';

// Audit 002, finding 1: cards, rows, segments and tabs could not be reached
// or used from the keyboard in the browser.
void main() {
  Widget pressable(VoidCallback? onTap) => HcPressable(
    onTap: onTap,
    builder: (_, _) =>
        const SizedBox(width: 120, height: 48, child: Text('Go')),
  );

  testWidgets('Tab reaches it, and Enter or Space taps it', (t) async {
    var taps = 0;
    await t.pumpWidget(wrap(pressable(() => taps++)));
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.context, isNotNull);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    expect(taps, 2);
    await t.tap(find.text('Go'));
    expect(taps, 3);
  });

  testWidgets('a mouse over it gets the hand cursor', (t) async {
    await t.pumpWidget(wrap(pressable(() {})));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: t.getCenter(find.text('Go')));
    await t.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );
  });

  testWidgets('without onTap, Tab passes it by', (t) async {
    var next = 0;
    await t.pumpWidget(
      wrap(
        Column(
          children: [
            pressable(null),
            TextButton(onPressed: () => next++, child: const Text('Next')),
          ],
        ),
      ),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    // The first Tab lands on the button after it.
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(next, 1);
  });

  // A browser moves its own focus, and so tells a screen reader, only to a
  // node that says it has the focus.
  for (final (where, build) in <(String, Widget Function(VoidCallback))>[
    (
      'around it',
      (tap) => HcTapSemantics(
        button: true,
        label: 'Open',
        excludeSemantics: true,
        onTap: tap,
        child: HcPressable(onTap: tap, builder: (_, _) => const Text('Go')),
      ),
    ),
    (
      'in its builder',
      (tap) => HcPressable(
        onTap: tap,
        tapInBuilder: true,
        builder: (_, _) => HcTapSemantics(
          inBuilder: true,
          container: true,
          button: true,
          onTap: tap,
          child: const Text('Open'),
        ),
      ),
    ),
    (
      'merged with it',
      (tap) => MergeSemantics(
        child: Semantics(
          button: true,
          child: HcPressable(onTap: tap, builder: (_, _) => const Text('Open')),
        ),
      ),
    ),
  ]) {
    testWidgets('its named node says when Tab is on it: semantics $where', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(
        wrap(
          Column(
            children: [
              build(() {}),
              TextButton(onPressed: () {}, child: const Text('Next')),
            ],
          ),
        ),
      );
      Matcher node({required bool focused}) => isSemantics(
        label: 'Open',
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        isFocused: focused,
      );
      final open = find.semantics.byLabel('Open');
      expect(open, node(focused: false));
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(open, node(focused: true));
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(open, node(focused: false));
      // A screen reader that goes to it takes the keyboard there.
      t.semantics.performAction(open, SemanticsAction.focus);
      await t.pumpAndSettle();
      expect(open, node(focused: true));
      handle.dispose();
    });
  }
}
