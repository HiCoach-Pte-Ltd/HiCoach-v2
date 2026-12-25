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

  testPhone('the days of the weeks keep apart at 320 px and 2x text', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 700);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await openSchedule(t, scheduleApp());
    for (final (left, right) in [('15', '16'), ('16', '17'), ('22', '23')]) {
      expect(
        t.getRect(find.text(right)).left - t.getRect(find.text(left)).right,
        greaterThanOrEqualTo(6),
        reason: '$left beside $right',
      );
      expect(
        t.getRect(find.text(left)).height,
        t.getRect(find.text(right)).height,
      );
    }
  });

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

  testPhone('a holiday of one day keeps its word on one line under the day', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 2400);
    final body = example('coach_schedule');
    final holiday = (body['holidays'] as List).first as Map<String, dynamic>;
    holiday['ends_on'] = holiday['starts_on'];
    await openSchedule(t, scheduleApp(schedule: body));
    // The second one is the legend's.
    final word = find.text('Holiday').first;
    final caption = HiCoachText.caption;
    expect(t.getSize(word).height, caption.fontSize! * caption.height!);
    expect(
      t.getRect(word).top,
      greaterThanOrEqualTo(t.getRect(find.text('24').first).bottom),
    );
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

  // Findings 5, 7, 9 and 10.

  Future<void> openDay(WidgetTester t) async {
    await openSchedule(t, scheduleApp());
    await t.tap(find.text('Day'));
    await t.pumpAndSettle();
  }

  testPhone('Day view steps a week at a time within the loaded weeks', (
    t,
  ) async {
    await openDay(t);
    // The sample loads Mon 7 Dec to Sun 3 Jan; today is Sat 12 Dec.
    expect(find.text('Mon 7 – Sun 13 Dec'), findsOneWidget);
    final back = find.byTooltip('Previous week');
    final on = find.byTooltip('Next week');
    await t.tap(back);
    await t.pumpAndSettle();
    expect(find.text('Today · Sat 12 Dec'), findsOneWidget);

    await t.tap(on);
    await t.pumpAndSettle();
    expect(find.text('Sat 19 Dec'), findsWidgets);
    expect(find.text('Mon 14 – Sun 20 Dec'), findsOneWidget);

    for (var i = 0; i < 4; i++) {
      await t.tap(on);
      await t.pumpAndSettle();
    }
    // Stops at the last loaded week.
    expect(find.text('Mon 28 Dec – Sun 3 Jan'), findsOneWidget);
    expect(find.text('Sat 2 Jan'), findsWidgets);
  });

  testPhone("today's next lesson is marked, and Confirmed is left out", (
    t,
  ) async {
    await openDay(t);
    // 8:45 am: the 9:00 am lesson is next, the 11:00 am one is not.
    expect(find.text('Next'), findsOneWidget);
    final next = t.getRect(find.text('Next'));
    expect(t.getRect(find.text('9:00 am')).top, greaterThan(next.top));
    expect(find.text('Confirmed'), findsNothing);

    // Sun 13 Dec: a lesson the student asked to move still says so.
    await t.tap(find.bySemanticsLabel('Sun 13 Dec'));
    await t.pumpAndSettle();
    expect(find.text('Next'), findsNothing);
    expect(find.text('Reschedule requested'), findsOneWidget);
    expect(find.text('Confirmed'), findsNothing);
  });

  testWidgets('beside the menu on an upright iPad the title keeps its room', (
    t,
  ) async {
    t.view.physicalSize = const Size(1032, 1376);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await openSchedule(t, scheduleApp());
    final title = t.getRect(find.text('Schedule').last);
    final filters = t.getRect(find.byType(HcSegmentedControl).first);
    // Beside the filters, which leave the title and the calendar's name under
    // it more than the 108 they had.
    expect(filters.center.dy, closeTo(title.center.dy, 24));
    expect(filters.left - title.left, greaterThan(200));
    expect(t.takeException(), isNull);
  });

  testWidgets('on a tablet the schedule reads at a column, not full width', (
    t,
  ) async {
    t.view.physicalSize = const Size(820, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await openSchedule(t, scheduleApp());
    final calendar = t.getRect(
      find
          .ancestor(of: find.text('4 weeks'), matching: find.byType(Container))
          .first,
    );
    expect(calendar.width, lessThanOrEqualTo(720));
    expect(calendar.center.dx, closeTo(410, 1));
    expect(
      t.getRect(find.byType(HcSegmentedControl).last).width,
      lessThanOrEqualTo(720),
    );
  });
}
