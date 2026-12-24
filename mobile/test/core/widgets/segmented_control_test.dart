import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/widgets.dart'
    show
        Border,
        BoxDecoration,
        Center,
        Color,
        Container,
        EdgeInsets,
        Padding,
        Size,
        SizedBox,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/widgets/segmented_control.dart';

import '../../app/theme/hicoach_theme_test.dart' show contrast;
import '../../support/pump.dart';

void main() {
  testWidgets('shows labels and counts, reports taps, marks the selection', (
    t,
  ) async {
    int? picked;
    await t.pumpWidget(
      wrap(
        HcSegmentedControl(
          segments: const [
            HcSegment('Requests', count: 4),
            HcSegment('Upcoming'),
            HcSegment('Completed'),
          ],
          selectedIndex: 1,
          onChanged: (i) => picked = i,
        ),
      ),
    );
    expect(find.text('Requests'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    final sem = t.getSemantics(find.bySemanticsLabel('Upcoming'));
    expect(sem.flagsCollection.isSelected, Tristate.isTrue);
    expect(sem.role, SemanticsRole.tab);
    await t.tap(find.text('Completed'));
    expect(picked, 2);
  });

  testWidgets('each segment is at least 44px tall', (t) async {
    await t.pumpWidget(
      wrap(
        HcSegmentedControl(
          segments: const [HcSegment('Day'), HcSegment('Week')],
          selectedIndex: 0,
          onChanged: (_) {},
        ),
      ),
    );
    expect(
      t.getSize(find.byKey(const ValueKey('hc-segment-0'))).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('a short label beside long ones is still 44px wide', (t) async {
    // The booking page's lengths at 200% on a 360px phone: "1 h" was 38.
    await t.pumpWidget(
      wrap(
        Center(
          child: SizedBox(
            width: 380,
            child: HcSegmentedControl(
              segments: const [
                HcSegment('m'),
                HcSegment('30 minutes'),
                HcSegment('90 minutes'),
              ],
              selectedIndex: 0,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    final widths = [
      for (var i = 0; i < 3; i++)
        t.getSize(find.byKey(ValueKey('hc-segment-$i'))).width,
    ];
    expect(widths, everyElement(greaterThanOrEqualTo(44)));
    // One row still, and nothing past its edge.
    expect(
      t.getTopLeft(find.byKey(const ValueKey('hc-segment-0'))).dy,
      t.getTopLeft(find.byKey(const ValueKey('hc-segment-2'))).dy,
    );
  });

  testWidgets('a disabled segment cannot be picked', (t) async {
    int? picked;
    await t.pumpWidget(
      wrap(
        HcSegmentedControl(
          segments: const [HcSegment('Day'), HcSegment('Week', enabled: false)],
          selectedIndex: 0,
          onChanged: (i) => picked = i,
        ),
      ),
    );
    await t.tap(find.text('Week'));
    expect(picked, isNull);
    expect(
      t.getSemantics(find.bySemanticsLabel('Week')).flagsCollection.isEnabled,
      Tristate.isFalse,
    );
  });

  testWidgets('count pill is at least 20x20', (t) async {
    await t.pumpWidget(
      wrap(
        HcSegmentedControl(
          segments: const [
            HcSegment('Requests', count: 4),
            HcSegment('Upcoming'),
          ],
          selectedIndex: 0,
          onChanged: (_) {},
        ),
      ),
    );
    final size = t.getSize(
      find.ancestor(of: find.text('4'), matching: find.byType(Container)).first,
    );
    expect(size.width, greaterThanOrEqualTo(20));
    expect(size.height, greaterThanOrEqualTo(20));
  });

  testWidgets('the track and the picked segment have an edge of 3:1, in the '
      'light and on Ink', (t) async {
    const c = HiCoachColors.brand;
    for (final dark in [false, true]) {
      await t.pumpWidget(
        wrap(
          HcSegmentedControl(
            segments: const [HcSegment('Day'), HcSegment('Week')],
            selectedIndex: 0,
            onChanged: (_) {},
            onDark: dark,
          ),
        ),
      );
      final boxes = t
          .widgetList<Container>(
            find.descendant(
              of: find.byType(HcSegmentedControl),
              matching: find.byType(Container),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .toList();
      Color edge(BoxDecoration box) => (box.border! as Border).top.color;
      final [track, picked, ...] = boxes;
      for (final around in dark ? [c.ink, c.ink2] : [c.paper, c.paper2]) {
        expect(contrast(edge(track), around), greaterThanOrEqualTo(3));
        expect(contrast(edge(picked), around), greaterThanOrEqualTo(3));
      }
    }
  });

  // On a phone the count pill was as wide as the segment and "Completed" broke
  // mid-word ("Complete" / "d"), seen on a 411px-wide emulator on 7 Dec 2026.
  testWidgets('on a phone the count stays a pill and labels stay whole', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      wrap(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: HcSegmentedControl(
            segments: const [
              HcSegment('Requests', count: 3),
              HcSegment('Upcoming'),
              HcSegment('Completed'),
              HcSegment('Cancelled'),
            ],
            selectedIndex: 1,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    final pill = find
        .ancestor(of: find.text('3'), matching: find.byType(Container))
        .first;
    expect(t.getSize(pill).width, lessThan(40));
    final line = t.getSize(find.text('Upcoming')).height;
    for (final label in ['Requests', 'Completed', 'Cancelled']) {
      expect(t.getSize(find.text(label)).height, line, reason: label);
    }
  });

  // Audit 002, finding 4: each label used to shrink on its own, so "Completed"
  // read smaller than "Upcoming" and a 320px phone showed them at about 10px.
  Future<void> pumpFilters(WidgetTester t, double width) => t.pumpWidget(
    wrap(
      Center(
        child: SizedBox(
          width: width,
          child: HcSegmentedControl(
            segments: const [
              HcSegment('Requests', count: 3),
              HcSegment('Upcoming'),
              HcSegment('Completed'),
              HcSegment('Cancelled'),
            ],
            selectedIndex: 1,
            onChanged: (_) {},
          ),
        ),
      ),
    ),
  );
  // The height a label is drawn at, after any shrinking: the label style is
  // 14px on a 20px line, so 12px text is drawn about 17px tall.
  double drawn(WidgetTester t, String label) =>
      t.getRect(find.text(label)).height;
  const fullLine = 20.0;
  const labels = ['Requests', 'Upcoming', 'Completed', 'Cancelled'];

  testWidgets('labels that need to shrink shrink together, never below 12px', (
    t,
  ) async {
    // Test text is wider than the app's fonts: at 540px these do not fit at
    // full size, but do a little smaller.
    await pumpFilters(t, 540);
    final height = drawn(t, 'Requests');
    expect(height, lessThan(fullLine));
    expect(height, greaterThanOrEqualTo(fullLine * 12 / 14 - 0.01));
    for (final label in labels) {
      expect(drawn(t, label), closeTo(height, 0.01), reason: label);
    }
    // The count stays on the label's line.
    expect(
      t.getCenter(find.text('3')).dy,
      closeTo(t.getCenter(find.text('Requests')).dy, 1),
    );
  });

  testWidgets('too narrow even at 12px: two rows, every label whole and seen', (
    t,
  ) async {
    // Test text is wider than the app's fonts: 360px here is like a 320px
    // phone with the real ones.
    await pumpFilters(t, 360);
    final control = t.getRect(find.byType(HcSegmentedControl));
    for (final label in labels) {
      expect(drawn(t, label), closeTo(fullLine, 0.01), reason: label);
      final rect = t.getRect(find.text(label));
      expect(control.contains(rect.topLeft), isTrue, reason: label);
      expect(control.contains(rect.bottomRight), isTrue, reason: label);
    }
    expect(
      t.getCenter(find.text('Completed')).dy,
      greaterThan(t.getRect(find.text('Requests')).bottom),
    );
  });

  testWidgets('a name too long for half the width: a row each, the name '
      'wrapping at full size', (t) async {
    const long = 'Muhammad Danish Iskandar bin Abdul Rahman Al-Haddad';
    int? picked;
    await t.pumpWidget(
      wrap(
        Center(
          child: SizedBox(
            width: 280,
            child: HcSegmentedControl(
              segments: const [
                HcSegment('Me'),
                HcSegment(long),
                HcSegment('A new child'),
              ],
              selectedIndex: 0,
              onChanged: (i) => picked = i,
            ),
          ),
        ),
      ),
    );
    final control = t.getRect(find.byType(HcSegmentedControl));
    final name = t.getRect(find.text(long));
    // Drawn at least two whole lines tall, so not shrunk to fit one.
    expect(name.height, greaterThanOrEqualTo(2 * fullLine));
    expect(control.contains(name.topLeft), isTrue);
    expect(control.contains(name.bottomRight), isTrue);
    expect(t.getRect(find.text('Me')).bottom, lessThan(name.top));
    expect(t.getRect(find.text('A new child')).top, greaterThan(name.bottom));
    await t.tap(find.text(long));
    expect(picked, 1);
  });

  testWidgets('2 to 4 segments only', (t) {
    expect(
      () => HcSegmentedControl(
        segments: const [HcSegment('One')],
        selectedIndex: 0,
        onChanged: (_) {},
      ),
      throwsAssertionError,
    );
    return Future.value();
  });
}
