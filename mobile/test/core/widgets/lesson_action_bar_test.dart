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

/// The middle of [label]'s item: labels in one row share it, even when one
/// wraps to two lines.
double top(WidgetTester t, String label) => t.getCenter(find.text(label)).dy;

void main() {
  testWidgets('five actions on a phone sit three and two', (t) async {
    await pumpBar(t, 327, 5);
    expect(top(t, 'Reschedule'), top(t, 'Weather cancellation'));
    expect(top(t, 'Skip a week'), greaterThan(top(t, 'Reschedule')));
    expect(top(t, 'Skip a week'), top(t, 'Cancel'));
    // The second row keeps the first row's column widths.
    expect(
      t.getSize(find.text('Cancel')).width,
      lessThanOrEqualTo(t.getSize(find.byType(HcLessonActionBar)).width / 3),
    );
  });

  testWidgets('four actions on a phone stay in one row', (t) async {
    await pumpBar(t, 327, 4);
    expect(top(t, 'Reschedule'), top(t, 'Skip a week'));
  });

  testWidgets('five actions on a wide screen stay in one row', (t) async {
    await pumpBar(t, 600, 5);
    expect(top(t, 'Reschedule'), top(t, 'Cancel'));
  });
}
