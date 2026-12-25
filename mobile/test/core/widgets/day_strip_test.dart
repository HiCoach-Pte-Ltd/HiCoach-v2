import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/day_strip.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/students/students_screen_test.dart' show loadAppFonts;
import '../../support/pump.dart';
import '../../support/word_split.dart';

const _days = [
  HcDayStripDay(name: 'Sun', date: '13', label: 'Sun 13 Dec'),
  HcDayStripDay(name: 'Mon', date: '14', label: 'Mon 14 Dec', today: true),
  HcDayStripDay(name: 'Fri', date: '18', label: 'Fri 18 Dec', off: true),
];

void main() {
  testWidgets('shows each day, and "Day off" under a day off', (t) async {
    await t.pumpWidget(
      wrap(HcDayStrip(days: _days, selectedIndex: 0, onSelected: (_) {})),
    );
    for (final s in ['Sun', '13', 'Mon', '14', 'Fri', '18', 'Day off']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  testWidgets('the first day of another month says its month', (t) async {
    expect(HcDayStripDay.monthChanges('Thu 31 Dec', 'Sat 2 Jan'), isTrue);
    expect(HcDayStripDay.monthChanges('Sat 2 Jan', 'Sun 3 Jan'), isFalse);
    await t.pumpWidget(
      wrap(
        HcDayStrip(
          days: const [
            HcDayStripDay(name: 'Thu', date: '31', label: 'Thu 31 Dec'),
            HcDayStripDay(
              name: 'Fri',
              date: '1',
              label: 'Fri 1 Jan',
              newMonth: true,
            ),
            HcDayStripDay(name: 'Sat', date: '2', label: 'Sat 2 Jan'),
          ],
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );
    for (final s in ['31', '1 Jan', '2']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  testWidgets('a holiday says Holiday, and is read out as one', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      wrap(
        HcDayStrip(
          days: const [
            HcDayStripDay(
              name: 'Fri',
              date: '18',
              label: 'Fri 18 Dec',
              off: true,
              offWord: 'Holiday',
            ),
          ],
          selectedIndex: null,
          onSelected: (_) {},
        ),
      ),
    );
    expect(find.text('Holiday'), findsOneWidget);
    expect(find.text('Day off'), findsNothing);
    expect(find.bySemanticsLabel('Fri 18 Dec, holiday'), findsOneWidget);
    handle.dispose();
  });

  // A phone's strip with the page's 20 px at each side, in the app's own fonts.
  for (final (width, text) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('"Day off" and "Holiday" keep off the edge of their day at '
        '$width px and ${text}x text', (t) async {
      await t.runAsync(loadAppFonts);
      await t.pumpWidget(
        wrap(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(text)),
            child: Center(
              child: SizedBox(
                width: width - 40,
                child: HcDayStrip(
                  days: [
                    for (var i = 0; i < 7; i++)
                      HcDayStripDay(
                        name: 'Wed',
                        date: '3$i',
                        label: 'Wed 3$i Dec',
                        off: true,
                        offWord: i.isEven ? 'Day off' : 'Holiday',
                      ),
                  ],
                  selectedIndex: null,
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(brokenWords(t), isEmpty);
      for (final (i, word) in [(0, 'Day off'), (1, 'Holiday')]) {
        final day = t.getRect(find.byKey(ValueKey('hc-day-$i')));
        final said = t.getRect(find.text(word).first);
        expect(said.left - day.left, greaterThanOrEqualTo(3), reason: word);
        expect(day.right - said.right, greaterThanOrEqualTo(3), reason: word);
      }
      if (text == 1) {
        final off = t.renderObject<RenderBox>(find.text('Day off').first);
        final one = t.renderObject<RenderBox>(find.text('Holiday').first);
        expect(off.size.height, one.size.height, reason: 'on one line');
      }
    });
  }

  testWidgets('every day has the same text size at 320 px and 2x text', (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    await t.pumpWidget(
      wrap(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: SizedBox(
              width: 280,
              child: HcDayStrip(
                days: [
                  for (final (i, name) in names.indexed)
                    HcDayStripDay(
                      name: name,
                      date: '${i + 7}',
                      label: '$name ${i + 7} Dec',
                    ),
                ],
                selectedIndex: 0,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    // As drawn, so with any shrinking to fit.
    Set<int> heights(Iterable<String> words) => {
      for (final w in words) (t.getRect(find.text(w)).height * 10).round(),
    };
    expect(heights(names), hasLength(1));
    expect(heights([for (var i = 7; i < 14; i++) '$i']), hasLength(1));
  });

  testWidgets("a calendar's weekday names share one size and don't touch at "
      '320 px and 2x text', (t) async {
    await t.runAsync(loadAppFonts);
    await t.pumpWidget(
      wrap(
        const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(child: SizedBox(width: 262, child: HcWeekdayHeads())),
        ),
      ),
    );
    final words = t.renderObjectList<RenderParagraph>(find.byType(RichText));
    expect(words, hasLength(7));
    expect({for (final w in words) w.textScaler.scale(12)}, hasLength(1));
    for (final w in words) {
      expect(
        w.size.width - w.getMaxIntrinsicWidth(double.infinity),
        greaterThan(3),
      );
    }
    expect(brokenWords(t), isEmpty);
  });

  testWidgets('its letters keep apart over the squares of "Busy and empty '
      'hours" at 320 px and 2x text', (t) async {
    await t.runAsync(loadAppFonts);
    await t.pumpWidget(
      wrap(
        const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: SizedBox(width: 166, child: HcWeekdayHeads.letters()),
          ),
        ),
      ),
    );
    for (final w in t.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    )) {
      expect(
        w.size.width - w.getMaxIntrinsicWidth(double.infinity),
        greaterThan(3),
      );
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
