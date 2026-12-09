import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_text.dart';
import 'package:hi_coach/core/widgets/segmented_control.dart';
import 'package:material_ui/material_ui.dart';

import 'schedule_support.dart';

// Audit 002 (docs/reviews/2026-12-09-coach-schedule-design-audit.md),
// findings 1, 3, 6 and 8, as a coach meets them on Schedule.
void main() {
  /// Presses Tab until the focused control shows [text]; false if it never
  /// does within [limit] presses.
  Future<bool> tabTo(WidgetTester t, String text, {int limit = 60}) async {
    for (var i = 0; i < limit; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused == null) continue;
      final shows = find.descendant(
        of: find.byWidget(focused.widget),
        matching: find.text(text),
      );
      if (shows.evaluate().isNotEmpty) return true;
    }
    return false;
  }

  testPhone('the keyboard switches to Day and opens a day from the grid', (
    t,
  ) async {
    await openSchedule(t, scheduleApp());
    expect(await tabTo(t, 'Day'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('Today · Sat 12 Dec'), findsOneWidget);

    await openSchedule(t, scheduleApp());
    expect(await tabTo(t, '14'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(find.text('Mon 14 Dec'), findsOneWidget);
    expect(find.text('Ravi Nair'), findsOneWidget);
  });

  testPhone('Day and Week show only on Upcoming', (t) async {
    final handle = t.ensureSemantics();
    await openSchedule(t, scheduleApp());
    expect(find.semantics.byLabel('Day'), findsOne);
    for (final list in ['Requests', 'Completed', 'Cancelled']) {
      await t.tap(find.text(list).first);
      await t.pumpAndSettle();
      // Not seen, not read out, not reached with Tab, not tappable.
      expect(find.semantics.byLabel('Day'), findsNothing, reason: list);
      expect(find.semantics.byLabel('Week'), findsNothing, reason: list);
      expect(await tabTo(t, 'Week', limit: 20), isFalse, reason: list);
      expect(find.text('Day').hitTestable(), findsNothing, reason: list);
    }
    handle.dispose();
  });

  testPhone('a 10 o\'clock lesson keeps its time on one line', (t) async {
    await openSchedule(t, scheduleApp());
    // Alex Tan, Sun 13 Dec at 10:00 am.
    final line =
        HiCoachText.startTime.fontSize! * HiCoachText.startTime.height!;
    expect(t.getSize(find.text('10:00 am')).height, line);
  });

  testPhone('the lists start a gap below the header', (t) async {
    await openSchedule(t, scheduleApp());
    final header = t.getRect(find.byType(HcSegmentedControl).last).bottom;
    final calendar = t.getRect(
      find
          .ancestor(of: find.text('4 weeks'), matching: find.byType(Container))
          .first,
    );
    // The header's own 16px padding, then a 16px gap.
    expect(calendar.top - header, greaterThanOrEqualTo(32));
  });
}
