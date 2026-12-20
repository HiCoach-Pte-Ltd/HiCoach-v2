import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/lesson_action_bar.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump.dart';

const labels = [
  'Reschedule',
  'Message',
  'Weather cancellation',
  'Skip a week',
  'Cancel',
];

Future<void> pumpBar(WidgetTester t, double width, int count) async {
  await t.pumpWidget(
    wrap(
      Center(
        child: SizedBox(
          width: width,
          child: HcLessonActionBar(
            actions: [
              for (final l in labels.take(count))
                HcLessonAction(
                  icon: Symbols.circle_rounded,
                  label: l,
                  onTap: () {},
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The width a bar needs for [columns] items side by side at this text size.
/// The test font is wider than the app's, so widths come from measuring.
Future<double> widthFor(WidgetTester t, int columns) async {
  await pumpBar(t, 400, 1);
  final item = HcLessonActionBar.itemWidthFor(
    t.element(find.byType(HcLessonActionBar)),
    labels,
  );
  return item * columns + 8 * (columns - 1);
}

/// The middle of [label]'s item: labels in one row share it, even when one
/// wraps to two lines.
double top(WidgetTester t, String label) => t.getCenter(find.text(label)).dy;

/// Every word of every label sits on one line: a label may wrap between
/// words, never inside one.
void expectNoWordSplit(WidgetTester t) {
  for (final label in labels) {
    final finder = find.text(label);
    if (finder.evaluate().isEmpty) continue;
    final paragraph = t.renderObject<RenderParagraph>(finder);
    var start = 0;
    for (final word in label.split(' ')) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + word.length),
      );
      expect(
        boxes.map((b) => b.top).toSet(),
        hasLength(1),
        reason: '"$word" of "$label" is split across lines',
      );
      start += word.length + 1;
    }
  }
}

void main() {
  testWidgets('five actions that fit four a row sit three and two', (t) async {
    await pumpBar(t, await widthFor(t, 4), 5);
    expect(top(t, 'Reschedule'), top(t, 'Weather cancellation'));
    expect(top(t, 'Skip a week'), greaterThan(top(t, 'Reschedule')));
    expect(top(t, 'Skip a week'), top(t, 'Cancel'));
    // The second row keeps the first row's column widths.
    expect(
      t.getSize(find.text('Cancel')).width,
      lessThanOrEqualTo(t.getSize(find.byType(HcLessonActionBar)).width / 3),
    );
    expectNoWordSplit(t);
  });

  testWidgets('four actions with room for four stay in one row', (t) async {
    await pumpBar(t, await widthFor(t, 4), 4);
    expect(top(t, 'Reschedule'), top(t, 'Skip a week'));
    expectNoWordSplit(t);
  });

  testWidgets('five actions with room for five stay in one row', (t) async {
    // The test font's five items are wider than the default 800px window.
    t.view.physicalSize = const Size(1600, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await pumpBar(t, await widthFor(t, 5), 5);
    expect(top(t, 'Reschedule'), top(t, 'Cancel'));
  });

  testWidgets(
    'four actions short of room for four don\'t split "cancellation"',
    (t) async {
      await pumpBar(t, await widthFor(t, 4) - 8, 4);
      expect(top(t, 'Skip a week'), greaterThan(top(t, 'Reschedule')));
      expectNoWordSplit(t);
    },
  );

  testWidgets('at 200% text the words still break only between words', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final wide = await widthFor(t, 2);
    await pumpBar(t, wide, 5);
    expectNoWordSplit(t);
  });
}
