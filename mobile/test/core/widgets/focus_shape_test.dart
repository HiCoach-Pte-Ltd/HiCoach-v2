import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/day_strip.dart';
import 'package:hi_coach/core/widgets/focus_ring.dart';
import 'package:hi_coach/core/widgets/pressable.dart';
import 'package:hi_coach/core/widgets/slot_chip.dart';
import 'package:hi_coach/core/widgets/why_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/focus_ring.dart';
import '../../support/pump.dart';

void main() {
  testWidgets('the ring on a rounded chip follows its corners', (t) async {
    await t.pumpWidget(
      wrap(
        Column(
          children: [
            HcSlotChip(
              time: '9:00 am',
              state: SlotChipState.free,
              onTap: () {},
            ),
            HcDayStrip(
              days: const [
                HcDayStripDay(name: 'Sun', date: '13', label: 'Sun 13 Dec'),
              ],
              selectedIndex: 0,
              onSelected: (_) {},
            ),
            HcWhyPicker(
              whys: const {'too_far': 'Too far'},
              chosen: null,
              caption: 'Why?',
              onChanged: (_) {},
            ),
          ],
        ),
      ),
    );
    final chips = t.widgetList<HcPressable>(find.byType(HcPressable));
    expect(chips, hasLength(3));
    for (final chip in chips) {
      expect(chip.radius, isNot(BorderRadius.zero));
    }
  });

  testWidgets('the arrow keys show the day they are on', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDatePicker(
              context: context,
              dayBuilder: hcCalendarDay,
              initialDate: DateTime(2027, 6, 15),
              firstDate: DateTime(2027, 6),
              lastDate: DateTime(2027, 6, 30),
            ),
            child: const Text('Pick'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Pick'));
    await t.pumpAndSettle();

    Color ringOn(String day) {
      final box = t.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.text(day),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is DecoratedBox &&
                    w.position == DecorationPosition.foreground,
              ),
            )
            .first,
      );
      final edge = (box.decoration as ShapeDecoration).shape as CircleBorder;
      return edge.side.style == BorderStyle.none
          ? Colors.transparent
          : edge.side.color;
    }

    expect(ringOn('15'), Colors.transparent);
    for (var i = 0; i < 6 && ringOn('15') == Colors.transparent; i++) {
      await pressTab(t);
    }
    expect(ringOn('15'), isNot(Colors.transparent));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(ringOn('15'), Colors.transparent);
    expect(ringOn('16'), isNot(Colors.transparent));
  });
}
