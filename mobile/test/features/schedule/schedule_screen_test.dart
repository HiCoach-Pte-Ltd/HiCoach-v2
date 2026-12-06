import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import 'schedule_support.dart';

Finder semantic(String label) => find.bySemanticsLabel(label);

/// Section titles are drawn in capitals.
Finder title(String text) => find.text(text.toUpperCase());

void main() {
  testPhone('week view groups lessons by week and marks the holiday', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final app = scheduleApp();
    await openSchedule(t, app);
    for (final s in [
      'This week · Mon 7 – Sun 13 Dec',
      'Mon 14 – Sun 20 Dec',
      'Mon 21 – Sun 27 Dec',
      'Mon 28 Dec – Sun 3 Jan',
    ]) {
      expect(title(s), findsOneWidget, reason: s);
    }
    for (final s in [
      'Holiday · Thu 24 – Sun 27 Dec',
      'Busy · Google Calendar',
      'Until 9:00 pm. Students can\'t book this time.',
      'Reschedule requested',
      'Google Calendar connected',
      'Mon 7 Dec – Sun 3 Jan',
      '4 weeks',
      'Chloe (Lisa Moh)',
      'Sat 2 Jan',
    ]) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    expect(semantic('Sat 12 Dec, today, 2 lessons'), findsOneWidget);
    expect(semantic('Thu 24 Dec, holiday'), findsOneWidget);
    expect(semantic('Tue 15 Dec'), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/schedule'), hasLength(1));
    handle.dispose();
  });

  testPhone('the grid draws the first of a month with its month', (t) async {
    final handle = t.ensureSemantics();
    await openSchedule(t, scheduleApp());
    // Fri 1 Jan: "1 Jan" in the grid (its label for screen readers is full).
    expect(find.text('1 Jan'), findsOneWidget);
    expect(semantic('Fri 1 Jan'), findsOneWidget);
    expect(find.text('31'), findsOneWidget);
    handle.dispose();
  });

  testPhone('day view shows today and "No more lessons today"', (t) async {
    final handle = t.ensureSemantics();
    await openSchedule(t, scheduleApp());
    await t.tap(find.text('Day'));
    await t.pumpAndSettle();
    expect(title('Today · Sat 12 Dec'), findsOneWidget);
    expect(find.text('2 lessons'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsOneWidget);
    expect(find.text('Chloe (Lisa Moh)'), findsOneWidget);
    expect(find.text('No more lessons today'), findsOneWidget);
    expect(find.text('Priya Lim'), findsNothing);
    // Another day of the week.
    await t.tap(semantic('Sun 13 Dec'));
    await t.pumpAndSettle();
    expect(find.text('Priya Lim'), findsOneWidget);
    expect(find.text('Alex Tan'), findsOneWidget);
    expect(find.text('Reschedule requested'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsNothing);
    // A day with nothing on.
    await t.tap(semantic('Mon 7 Dec'));
    await t.pumpAndSettle();
    expect(find.text('Free day'), findsOneWidget);
    expect(find.text('No lessons this day'), findsNothing);
    await t.tap(find.widgetWithText(TextButton, 'Send a lesson link'));
    await t.pumpAndSettle();
    expect(
      find.text('Lesson links are coming in a later update.'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testPhone('a week with no lessons says Free week and offers a link', (
    t,
  ) async {
    final schedule = example('coach_schedule')..['lessons'] = [];
    await openSchedule(t, scheduleApp(schedule: schedule));
    expect(find.text('Free week'), findsWidgets);
    expect(find.text('No lessons this week'), findsNothing);
    await t.tap(find.widgetWithText(TextButton, 'Send a lesson link').first);
    await t.pumpAndSettle();
    expect(
      find.text('Lesson links are coming in a later update.'),
      findsOneWidget,
    );
    expect(find.text('Schedule'), findsOneWidget); // the tab bar stays
  });

  testPhone('tapping a day in the four-week grid opens it in Day view', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await openSchedule(t, scheduleApp());
    await t.tap(semantic('Mon 14 Dec, 1 lesson'));
    await t.pumpAndSettle();
    expect(find.text('Ravi Nair'), findsOneWidget);
    expect(title('Mon 14 Dec'), findsOneWidget);
    handle.dispose();
  });

  group('requests', () {
    testPhone('show both times for a reschedule and the same-time note', (
      t,
    ) async {
      final app = scheduleApp();
      await openSchedule(t, app);
      await t.tap(find.text('Requests'));
      await t.pumpAndSettle();
      for (final s in [
        'James Wu',
        "James's note",
        "First lesson. I'd like to work on my serve.",
        'Priya Lim also asked for this time. If you accept James, Priya is '
            'told and shown your other open times.',
        'James Wu also asked for this time. If you accept Priya, James is '
            'told and shown your other open times.',
        'Sarah Koh',
        'Every Wed',
        '7:00 pm · 1 hr, from Wed 16 Dec',
        'Accept every Wed',
        'Alex Tan',
        'Booked',
        'New time',
        'Sun 13 Dec, 10:00 am',
        'Sun 13 Dec, 7:00 am · 1 hr',
        'The 10:00 am lesson stands unless you accept.',
        "Alex's note",
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      // James and Priya both asked for Tue 15 Dec, 6:00 pm at Kallang.
      expect(find.text('Tue 15 Dec, 6:00 pm · 1 hr'), findsNWidgets(2));
      expect(find.text('Kallang Tennis Centre'), findsNWidgets(2));
      expect(find.text('Priya Lim'), findsOneWidget);
      expect(find.text('Requested'), findsNWidgets(3));
      final booked = t.widget<Text>(find.text('Sun 13 Dec, 10:00 am'));
      expect(booked.style?.decoration, TextDecoration.lineThrough);
      final fresh = t.widget<Text>(find.text('Sun 13 Dec, 7:00 am · 1 hr'));
      expect(fresh.style?.decoration, isNot(TextDecoration.lineThrough));
      expect(app.requestsTo('GET', '/api/v1/coach/requests'), hasLength(1));
    });

    testPhone('the Requests control carries the count from the API', (t) async {
      final handle = t.ensureSemantics();
      await openSchedule(t, scheduleApp());
      expect(semantic('Requests, 4'), findsOneWidget);
      handle.dispose();
    });

    testPhone('Accept and Decline are shown but do nothing in this slice', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      final app = scheduleApp();
      await openSchedule(t, app);
      await t.tap(find.text('Requests'));
      await t.pumpAndSettle();
      final buttons = find.byType(OutlinedButton);
      expect(buttons, findsNWidgets(8));
      for (final b in t.widgetList<OutlinedButton>(buttons)) {
        expect(b.onPressed, isNull);
      }
      expect(find.text('Decline'), findsNWidgets(4));
      expect(semantic('Accept, Coming soon'), findsNWidgets(3));
      expect(semantic('Accept every Wed, Coming soon'), findsOneWidget);
      expect(semantic('Decline, Coming soon'), findsNWidgets(4));
      // A button that is off does nothing: no request, and still on Requests.
      final before = app.adapter.requests.length;
      await t.tap(find.text('Decline').first, warnIfMissed: false);
      await t.tap(find.text('Accept').first, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(app.adapter.requests.length, before);
      expect(find.text('Decline'), findsNWidgets(4));
      handle.dispose();
    });

    testPhone('no requests shows a calm line', (t) async {
      await openSchedule(t, scheduleApp(requests: {'requests': []}));
      await t.tap(find.text('Requests'));
      await t.pumpAndSettle();
      expect(find.text('All caught up'), findsOneWidget);
      expect(
        find.text('Share your booking page so students can ask for times.'),
        findsOneWidget,
      );
      expect(find.text('No requests waiting'), findsNothing);
      await t.tap(find.widgetWithText(TextButton, 'Share your booking page'));
      await t.pumpAndSettle();
      expect(
        find.text('Inviting students is coming in a later update.'),
        findsOneWidget,
      );
    });
  });

  testPhone('no calendar connected: no connected line and no busy blocks', (
    t,
  ) async {
    final schedule = example('coach_schedule')
      ..['calendar_connected'] = false
      ..['busy'] = [];
    await openSchedule(t, scheduleApp(schedule: schedule));
    expect(find.text('Google Calendar connected'), findsNothing);
    expect(find.text('Busy · Google Calendar'), findsNothing);
    expect(find.text('Holiday · Thu 24 – Sun 27 Dec'), findsOneWidget);
  });

  testPhone('a failed load shows the error and Try again reloads', (t) async {
    var fail = true;
    final app = scheduleApp(
      scheduleReply: (o) =>
          fail ? offline(o) : jsonReply(200, example('coach_schedule')),
    );
    await openSchedule(t, app);
    expect(find.text("Couldn't load your schedule."), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't load your schedule."), findsNothing);
    expect(find.text('Marcus Tan'), findsOneWidget);
  });

  testPhone('the Schedule badge shows on every tab', (t) async {
    await scheduleApp().pump(t);
    await t.tap(find.text('Students'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('hc-tab-badge')), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
  });
}
