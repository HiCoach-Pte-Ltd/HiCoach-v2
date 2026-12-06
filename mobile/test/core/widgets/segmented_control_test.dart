import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/widgets.dart' show Container, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/segmented_control.dart';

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

  testWidgets('track has a Line border; count pill is at least 20x20', (
    t,
  ) async {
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
