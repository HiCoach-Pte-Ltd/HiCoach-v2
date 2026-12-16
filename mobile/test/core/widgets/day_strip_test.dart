import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/day_strip.dart';

import '../../support/pump.dart';

const _days = [
  HcDayStripDay(name: 'Sun', date: '13', label: 'Sun 13 Dec'),
  HcDayStripDay(name: 'Mon', date: '14', label: 'Mon 14 Dec', today: true),
  HcDayStripDay(name: 'Fri', date: '18', label: 'Fri 18 Dec', off: true),
];

void main() {
  _oneDayIsReadOnce();
  testWidgets('shows each day, and "Day off" under a day off', (t) async {
    await t.pumpWidget(
      wrap(HcDayStrip(days: _days, selectedIndex: 0, onSelected: (_) {})),
    );
    for (final s in ['Sun', '13', 'Mon', '14', 'Fri', '18', 'Day off']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  testWidgets('a tap picks a day; a day off cannot be picked', (t) async {
    final picked = <int>[];
    await t.pumpWidget(
      wrap(HcDayStrip(days: _days, selectedIndex: 0, onSelected: picked.add)),
    );
    await t.tap(find.text('14'));
    await t.tap(find.text('18'));
    expect(picked, [1]);
  });

  testWidgets('a day off can say nothing under it, and why in its label', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      wrap(
        HcDayStrip(
          days: const [
            HcDayStripDay(
              name: 'Tue',
              date: '15',
              label: 'Tue 15 Dec, no times',
              off: true,
              offNote: null,
            ),
          ],
          selectedIndex: null,
          onSelected: (_) {},
        ),
      ),
    );
    expect(find.text('Day off'), findsNothing);
    expect(find.bySemanticsLabel('Tue 15 Dec, no times'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('screen readers hear the date, today and day off', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      wrap(HcDayStrip(days: _days, selectedIndex: 0, onSelected: (_) {})),
    );
    expect(find.bySemanticsLabel('Sun 13 Dec'), findsOneWidget);
    expect(find.bySemanticsLabel('Mon 14 Dec, today'), findsOneWidget);
    expect(find.bySemanticsLabel('Fri 18 Dec, day off'), findsOneWidget);
    handle.dispose();
  });
}

void _oneDayIsReadOnce() {
  testWidgets('a strip of one day is read as that day, not twice', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      wrap(
        HcDayStrip(
          label: 'Sat 9 Jan',
          days: const [
            HcDayStripDay(name: 'Sat', date: '9', label: 'Sat 9 Jan'),
          ],
          selectedIndex: null,
          onSelected: (_) {},
        ),
      ),
    );
    await t.pump();
    final node = t.getSemantics(find.bySemanticsLabel(RegExp('Sat 9 Jan')));
    expect(node.label, 'Sat 9 Jan');
    handle.dispose();
  });
}
