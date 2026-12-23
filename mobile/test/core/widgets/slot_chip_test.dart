import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/widgets/slot_chip.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump.dart';

void main() {
  testWidgets('a free chip shows its time and takes a tap', (t) async {
    var taps = 0;
    await t.pumpWidget(
      wrap(
        HcSlotChip(
          time: '9:00 am',
          state: SlotChipState.free,
          onTap: () => taps++,
        ),
      ),
    );
    await t.tap(find.text('9:00 am'));
    expect(taps, 1);
    expect(find.text('Chosen'), findsNothing);
    // Its edge can be seen: Grey, as a box to type in (docs/brand.md).
    final box = t.widget<Container>(find.byType(Container).first);
    final edge = (box.decoration! as BoxDecoration).border! as Border;
    expect(edge.top.color, HiCoachColors.brand.grey);
  });

  testWidgets('a chosen chip says "Chosen", not colour alone', (t) async {
    await t.pumpWidget(
      wrap(const HcSlotChip(time: '9:00 am', state: SlotChipState.chosen)),
    );
    expect(find.text('Chosen'), findsOneWidget);
  });

  testWidgets('a blocked chip names the reason and ignores taps', (t) async {
    var taps = 0;
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      wrap(
        HcSlotChip(
          time: '8:00 am',
          state: SlotChipState.blocked,
          note: 'Priya Lim',
          semanticLabel: "8:00 am, Priya Lim's lesson",
          onTap: () => taps++,
        ),
      ),
    );
    await t.tap(find.text('8:00 am'));
    expect(taps, 0);
    expect(find.text('Priya Lim'), findsOneWidget);
    expect(
      find.bySemanticsLabel("8:00 am, Priya Lim's lesson"),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a blocked chip can say why when tapped', (t) async {
    var said = 0;
    await t.pumpWidget(
      wrap(
        HcSlotChip(
          time: '7:30 am',
          state: SlotChipState.blocked,
          onTapBlocked: () => said++,
        ),
      ),
    );
    await t.tap(find.text('7:30 am'));
    expect(said, 1);
  });

  testWidgets('an off chip takes no tap; a free one can carry a note', (
    t,
  ) async {
    var taps = 0;
    await t.pumpWidget(
      wrap(
        Column(
          children: [
            HcSlotChip(
              time: '5:30 pm',
              state: SlotChipState.off,
              onTap: () => taps++,
            ),
            HcSlotChip(
              time: '6:00 pm',
              state: SlotChipState.free,
              freeNote: 'Busy for you',
              onTap: () => taps++,
            ),
          ],
        ),
      ),
    );
    await t.tap(find.text('5:30 pm'));
    expect(taps, 0);
    expect(find.text('Busy for you'), findsOneWidget);
    await t.tap(find.text('6:00 pm'));
    expect(taps, 1);
  });

  testWidgets('a blocked chip with no reason shows only the time', (t) async {
    await t.pumpWidget(
      wrap(const HcSlotChip(time: '7:00 am', state: SlotChipState.blocked)),
    );
    expect(find.text('7:00 am'), findsOneWidget);
  });
}
