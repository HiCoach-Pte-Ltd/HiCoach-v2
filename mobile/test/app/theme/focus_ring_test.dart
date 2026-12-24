import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/focus_ring.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/focus_ring.dart';

void main() {
  const c = HiCoachColors.brand;

  Future<void> show(WidgetTester t, Widget child, {bool onDark = false}) =>
      t.pumpWidget(
        MaterialApp(
          theme: buildHiCoachTheme(),
          home: Scaffold(
            backgroundColor: onDark ? c.ink : c.paper2,
            body: Center(child: child),
          ),
        ),
      );

  // Coach screens audit, finding 8: a text or icon button showed the keyboard
  // only as a faint tint, and a button with an edge of its own not at all.
  for (final (what, onDark, button) in <(String, bool, Widget)>[
    ('text', false, TextButton(onPressed: () {}, child: const Text('Undo'))),
    (
      'icon',
      false,
      IconButton(onPressed: () {}, icon: const Icon(Icons.close)),
    ),
    (
      'red',
      false,
      OutlinedButton(
        onPressed: () {},
        style: ButtonStyle(
          side: hcButtonSide(c, rest: BorderSide(color: c.danger)),
        ),
        child: const Text('Cancel lesson'),
      ),
    ),
    (
      'text on Ink',
      true,
      TextButton(
        onPressed: () {},
        style: ButtonStyle(side: hcButtonSide(c, onDark: true)),
        child: const Text('Withdraw'),
      ),
    ),
    (
      'chip',
      false,
      HcFocusRing(
        radius: BorderRadius.circular(HiCoachShape.radiusPill),
        child: Material(
          shape: StadiumBorder(side: BorderSide(color: c.line)),
          child: InkWell(
            onTap: () {},
            child: const SizedBox(width: 100, height: 44),
          ),
        ),
      ),
    ),
  ]) {
    testWidgets('Tab puts the 2px ring around a $what button', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await show(t, button, onDark: onDark);
      await pressTab(t);
      expect(await wearsFocusRing(t), isTrue);
    });
  }

  testWidgets('a tap shows no ring', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final chip = FocusNode();
    addTearDown(chip.dispose);
    await show(
      t,
      HcFocusRing(
        radius: BorderRadius.circular(HiCoachShape.radiusPill),
        child: InkWell(
          focusNode: chip,
          onTap: () {},
          child: const SizedBox(width: 100, height: 44),
        ),
      ),
    );
    await t.tap(find.byType(InkWell));
    chip.requestFocus();
    await t.pumpAndSettle();
    expect(chip.hasPrimaryFocus, isTrue);
    expect(await wearsFocusRing(t), isFalse);
  });
}
