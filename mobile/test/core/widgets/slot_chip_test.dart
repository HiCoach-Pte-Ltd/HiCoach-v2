import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/slot_chip.dart';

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

  testWidgets('a blocked chip with no reason shows only the time', (t) async {
    await t.pumpWidget(
      wrap(const HcSlotChip(time: '7:00 am', state: SlotChipState.blocked)),
    );
    expect(find.text('7:00 am'), findsOneWidget);
  });
}
