import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:hi_coach/core/widgets/status_chip.dart';
import 'package:hi_coach/core/widgets/class_card.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/schedule/requests_view.dart';
import 'package:hi_coach/features/schedule/schedule_screen.dart';
import 'package:hi_coach/features/schedule/week_view.dart' show LessonDots;
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/small_large.dart';
import '../students/students_screen_test.dart' show loadAppFonts;
import 'schedule_support.dart';

Finder semantic(String label) => find.bySemanticsLabel(label);

/// Section titles are drawn as written, in sentence case.
Finder title(String text) => find.text(text);

/// The sample's Schedule with two group classes.
Map<String, dynamic> withClasses() =>
    example('coach_schedule')
      ..['group_classes'] = [
        classCard(),
        // Early on Sunday, nobody in it yet.
        classCard(
          id: 'c2',
          start: '2026-12-13T06:00:00+08:00',
          end: '2026-12-13T07:30:00+08:00',
          joined: 0,
        ),
      ];

void main() {
  testPhone('week view groups lessons by week and marks the holiday', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final app = scheduleApp();
    await openSchedule(t, app);
    for (final s in [
      'This week · Sat 12 – Sun 13 Dec',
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

  testPhone('a tapped notice shows Requests on an open Schedule, each time', (
    t,
  ) async {
    await openSchedule(t, scheduleApp());
    void notice() =>
        GoRouter.of(t.element(find.byType(ScheduleScreen)))
            .go(Routes.scheduleRequests);
    expect(find.byType(RequestsView), findsNothing);
    notice();
    await t.pumpAndSettle();
    expect(find.byType(RequestsView), findsOneWidget);

    await t.tap(find.text('Upcoming'));
    await t.pumpAndSettle();
    expect(find.byType(RequestsView), findsNothing);
    notice();
    await t.pumpAndSettle();
    expect(find.byType(RequestsView), findsOneWidget);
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

  testPhone(
    'on the first of a month, today is the number alone in its circle',
    (t) async {
      final handle = t.ensureSemantics();
      await openSchedule(t, scheduleApp(now: DateTime.utc(2027, 1, 1, 1)));
      expect(semantic('Fri 1 Jan, today'), findsOneWidget);
      expect(find.text('1 Jan'), findsNothing);
      expect(find.text('1'), findsOneWidget);
      handle.dispose();
    },
  );

  testPhone('Day view has a dot under a date for each lesson and class', (
    t,
  ) async {
    await openSchedule(t, scheduleApp(schedule: withClasses()));
    await t.tap(find.text('Day'));
    await t.pumpAndSettle();
    // Mon 7 to Sun 13 Dec: nothing until today, Sat 12 Dec.
    final dots = t.widgetList<LessonDots>(find.byType(LessonDots)).toList();
    expect([for (final d in dots) d.count], [0, 0, 0, 0, 0, 3, 3]);
    // Today is the day chosen: its dots are Ink on the green.
    expect(dots[5].color, isNot(dots[6].color));
    final heights = {
      for (final day in ['7', '12', '13']) t.getRect(find.text(day).first).top,
    };
    expect(heights, hasLength(1), reason: 'the dates stay in line');
  });

  testPhone('with large text the seven days of Day view are one size', (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    await openSchedule(t, scheduleApp());
    await t.tap(find.text('Day'));
    await t.pumpAndSettle();
    await smallPhoneLargeText(t);
    // The heading scrolls away there and the week is under it.
    await t.drag(find.byType(NestedScrollView), const Offset(0, -300));
    await t.pumpAndSettle();
    final heights = {
      for (final day in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
        t.getRect(find.text(day)).height.round(),
    };
    expect(heights, hasLength(1));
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
    await t.tap(semantic('Sun 13 Dec, 2 lessons'));
    await t.pumpAndSettle();
    expect(find.text('Priya Lim'), findsOneWidget);
    expect(find.text('Alex Tan'), findsOneWidget);
    expect(find.text('Reschedule requested'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsNothing);
    // A past day with nothing on is no time to fill.
    await t.tap(semantic('Mon 7 Dec'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(HcEmptyStateCard, 'No lessons'), findsOneWidget);
    expect(find.text('Free day'), findsNothing);
    expect(find.text('Send a lesson link'), findsNothing);
    // A day to come with nothing on: the link starts on that day.
    await t.tap(find.byTooltip('Next week'));
    await t.pumpAndSettle();
    await t.tap(semantic('Fri 18 Dec'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(HcEmptyStateCard, 'Free day'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Send a lesson link'));
    await t.pumpAndSettle();
    expect(find.text('Send lesson link'), findsOneWidget); // New lesson
    expect(find.text('Fri 18 Dec'), findsOneWidget);
    handle.dispose();
  });

  testPhone('a holiday or busy time is not a free day', (t) async {
    final handle = t.ensureSemantics();
    await openSchedule(t, scheduleApp());
    await t.tap(find.text('Day'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Next week'));
    await t.pumpAndSettle();
    // Busy in Google Calendar from 7 to 9 pm, free before it.
    await t.tap(semantic('Tue 15 Dec'));
    await t.pumpAndSettle();
    expect(find.text('Busy · Google Calendar'), findsOneWidget);
    expect(find.widgetWithText(HcEmptyStateCard, 'No lessons'), findsOneWidget);
    expect(find.text('Free day'), findsNothing);
    expect(find.text('Send a lesson link'), findsOneWidget);
    // On holiday: nothing to send a link for.
    await t.tap(find.byTooltip('Next week'));
    await t.pumpAndSettle();
    await t.tap(semantic('Fri 25 Dec'));
    await t.pumpAndSettle();
    expect(find.text('Holiday · Thu 24 – Sun 27 Dec'), findsOneWidget);
    expect(find.text('Free day'), findsNothing);
    expect(find.text('Send a lesson link'), findsNothing);
    handle.dispose();
  });

  testPhone('this week starts at today, with an earlier lesson that still '
      'needs an answer', (t) async {
    final schedule = example('coach_schedule');
    final lessons = (schedule['lessons'] as List).cast<Map<String, dynamic>>();
    Map<String, dynamic> past(String who, String status) =>
        (deepCopy(lessons[0]) as Map<String, dynamic>)
          ..['learner_name'] = who
          ..['starts_at'] = '2026-12-10T09:00:00+08:00'
          ..['ends_at'] = '2026-12-10T10:00:00+08:00'
          ..['status'] = status;
    lessons.insertAll(0, [
      past('Ended Tan', 'completed'),
      past('Asking Lim', 'waiting_for_coach'),
    ]);
    await openSchedule(t, scheduleApp(schedule: schedule));
    expect(find.text('Marcus Tan'), findsOneWidget); // today
    expect(find.text('Asking Lim'), findsOneWidget);
    expect(find.text('Ended Tan'), findsNothing);
  });

  testPhone('a week with nothing left says so', (t) async {
    final schedule = example('coach_schedule');
    final lessons = (schedule['lessons'] as List).cast<Map<String, dynamic>>();
    lessons.removeRange(0, 4); // Sat 12 and Sun 13 Dec
    await openSchedule(t, scheduleApp(schedule: schedule));
    expect(
      find.widgetWithText(HcEmptyStateCard, 'Nothing more this week'),
      findsOneWidget,
    );
    expect(find.text('Free week'), findsNothing);
  });

  testPhone('a week with no lessons says Free week and offers a link', (
    t,
  ) async {
    final schedule = example('coach_schedule')..['lessons'] = [];
    await openSchedule(t, scheduleApp(schedule: schedule));
    expect(find.widgetWithText(HcEmptyStateCard, 'Free week'), findsWidgets);
    expect(find.text('No lessons this week'), findsNothing);
    await t.tap(find.widgetWithText(TextButton, 'Send a lesson link').first);
    await t.pumpAndSettle();
    expect(find.text('Send lesson link'), findsOneWidget); // New lesson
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
    testPhone('show both times for a reschedule and the same-time stack', (
      t,
    ) async {
      final app = scheduleApp();
      await openSchedule(t, app);
      // Home has already read the requests for its own cards.
      final reads = app.requestsTo('GET', '/api/v1/coach/requests').length;
      await t.tap(find.text('Requests'));
      await t.pumpAndSettle();
      for (final s in [
        'James Wu',
        "James's note",
        "First lesson. I'd like to work on my serve.",
        '2 students asked for this time',
        'Sarah Koh',
        'Every Wed',
        '7:00 pm · 1 h, from Wed 16 Dec',
        'Accept every Wed',
        'Alex Tan',
        'Booked',
        'New time',
        'Sun 13 Dec, 10:00 am',
        'Sun 13 Dec, 7:00 am · 1 h',
        'The 10:00 am lesson stands unless you accept.',
        "Alex's note",
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      // What accepting does is not in the smallest text.
      expect(
        t
            .widget<Text>(
              find.text('The 10:00 am lesson stands unless you accept.'),
            )
            .style!
            .fontSize,
        14,
      );
      // James and Priya both asked for Tue 15 Dec, 6:00 pm at Kallang: one
      // stack, James's card in front and Priya's behind it.
      expect(find.text('Tue 15 Dec, 6:00 pm · 1 h'), findsOneWidget);
      expect(find.text('Kallang Tennis Centre'), findsOneWidget);
      expect(find.text('Priya'), findsOneWidget);
      expect(find.text('Priya Lim'), findsNothing);
      expect(find.text('Requested'), findsNWidgets(2));
      final booked = t.widget<Text>(find.text('Sun 13 Dec, 10:00 am'));
      expect(booked.style?.decoration, TextDecoration.lineThrough);
      final fresh = t.widget<Text>(find.text('Sun 13 Dec, 7:00 am · 1 h'));
      expect(fresh.style?.decoration, isNot(TextDecoration.lineThrough));
      expect(
        app.requestsTo('GET', '/api/v1/coach/requests'),
        hasLength(reads + 1),
      );
    });

    testPhone('the Requests control carries the count from the API', (t) async {
      final handle = t.ensureSemantics();
      await openSchedule(t, scheduleApp());
      expect(semantic('Requests, 4'), findsOneWidget);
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
      expect(find.text('Your booking page'), findsOneWidget); // Invite
    });
  });

  testPhone('no calendar connected: no connected line and no busy blocks', (
    t,
  ) async {
    final schedule = example('coach_schedule')
      ..['calendar_connected'] = false
      ..['calendar_label'] = null
      ..['busy_label'] = null
      ..['busy'] = [];
    await openSchedule(t, scheduleApp(schedule: schedule));
    expect(find.text('Google Calendar connected'), findsNothing);
    expect(find.text('Busy · Google Calendar'), findsNothing);
    expect(find.text('Holiday · Thu 24 – Sun 27 Dec'), findsOneWidget);
  });

  testPhone('the connected line and busy rows say what the server says, as '
      'for Apple Calendar', (t) async {
    final schedule = example('coach_schedule')
      ..['calendar_label'] = 'Apple Calendar connected'
      ..['busy_label'] = 'Busy · Apple Calendar';
    await openSchedule(t, scheduleApp(schedule: schedule));
    expect(find.text('Apple Calendar connected'), findsOneWidget);
    expect(find.text('Busy · Apple Calendar'), findsWidgets);
    expect(find.textContaining('Google Calendar'), findsNothing);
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

  group('group classes', () {
    testPhone('Day view lists a class with the lessons, by start time', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      final app = scheduleApp(schedule: withClasses());
      await openSchedule(t, app);
      await t.tap(find.text('Day'));
      await t.pumpAndSettle();
      expect(find.text('2 lessons, 1 class'), findsOneWidget);
      expect(find.text('Group class · 2 of 4 joined'), findsOneWidget);
      expect(find.byIcon(Symbols.groups_rounded), findsOneWidget);
      // The 3 pm class comes after the 11 am lesson.
      expect(
        t.getTopLeft(find.text("Beginners' clinic")).dy,
        greaterThan(t.getTopLeft(find.text('Chloe (Lisa Moh)')).dy),
      );

      // Sunday's class has nobody in it: it waits, before the 8 am lesson.
      await t.tap(semantic('Sun 13 Dec, 2 lessons, 1 class'));
      await t.pumpAndSettle();
      expect(find.text('Group class · 0 of 4 joined'), findsOneWidget);
      expect(find.byIcon(Symbols.hourglass_empty_rounded), findsWidgets);
      expect(
        t.getTopLeft(find.text("Beginners' clinic")).dy,
        lessThan(t.getTopLeft(find.text('Priya Lim')).dy),
      );

      // Tapping it opens the class.
      await t.tap(find.text("Beginners' clinic"));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('GET', '/api/v1/coach/group_classes/c2'),
        isNotEmpty,
      );
      handle.dispose();
    });

    testPhone('Week view lists classes and counts them on the grid', (t) async {
      final handle = t.ensureSemantics();
      await openSchedule(t, scheduleApp(schedule: withClasses()));
      expect(find.text("Beginners' clinic"), findsNWidgets(2));
      expect(find.text('Group class · 2 of 4 joined'), findsOneWidget);
      expect(find.text('Group class · 0 of 4 joined'), findsOneWidget);
      expect(semantic('Sat 12 Dec, today, 2 lessons, 1 class'), findsOneWidget);
      handle.dispose();
    });

    testPhone('a class that is over has the chip a lesson has', (t) async {
      final schedule = example('coach_schedule')
        ..['group_classes'] = [
          classCard(
            start: '2026-12-12T07:00:00+08:00',
            end: '2026-12-12T08:00:00+08:00',
            ended: 'completed',
          ),
          classCard(
            id: 'c2',
            start: '2026-12-12T06:00:00+08:00',
            end: '2026-12-12T07:00:00+08:00',
            ended: 'stopped_by_weather',
          ),
          classCard(
            id: 'c3',
            start: '2026-12-12T05:00:00+08:00',
            end: '2026-12-12T06:00:00+08:00',
            ended: 'missed_by_coach',
          ),
          classCard(
            id: 'c4',
            start: '2026-12-12T04:00:00+08:00',
            end: '2026-12-12T05:00:00+08:00',
            ended: 'waiting_for_answer',
          ),
        ];
      await openSchedule(t, scheduleApp(schedule: schedule));
      Finder chip(String text) => find.descendant(
        of: find.byType(HcStatusChip),
        matching: find.text(text),
      );
      expect(chip('Stopped by weather'), findsOneWidget);
      expect(chip("You didn't show up"), findsOneWidget);
      expect(chip('Waiting for your answer'), findsOneWidget);
      // Grey words, as a lesson that is over.
      expect(
        t.widget<Text>(find.text("Beginners' clinic").first).style?.color,
        HiCoachColors.brand.grey,
      );
      await t.tap(find.text('Day'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(HcClassCard),
          matching: chip('Completed'),
        ),
        findsOneWidget,
      );
      expect(chip('Stopped by weather'), findsOneWidget);
    });

    testPhone('an empty weekly class holds its time, so it does not wait', (
      t,
    ) async {
      final schedule = example('coach_schedule')
        ..['group_classes'] = [classCard(joined: 0, weekly: true)];
      await openSchedule(t, scheduleApp(schedule: schedule));
      await t.tap(find.text('Day'));
      await t.pumpAndSettle();
      expect(find.text('Weekly class · 0 of 4 joined'), findsOneWidget);
      expect(find.byIcon(Symbols.groups_rounded), findsOneWidget);
    });

    testPhone('a day with only a class is not a free day', (t) async {
      final handle = t.ensureSemantics();
      final schedule = example('coach_schedule')
        ..['group_classes'] = [
          classCard(
            start: '2026-12-08T15:00:00+08:00',
            end: '2026-12-08T16:30:00+08:00',
          ),
        ];
      await openSchedule(t, scheduleApp(schedule: schedule));
      await t.tap(semantic('Tue 8 Dec, 1 class'));
      await t.pumpAndSettle();
      expect(find.text('1 class'), findsOneWidget);
      expect(find.text('Free day'), findsNothing);
      handle.dispose();
    });

    testPhone('an answer without classes still loads', (t) async {
      final schedule = example('coach_schedule')..remove('group_classes');
      await openSchedule(t, scheduleApp(schedule: schedule));
      expect(find.text('Marcus Tan'), findsOneWidget);
    });
  });

  testPhone('the Schedule badge shows on every tab', (t) async {
    await scheduleApp().pump(t);
    await t.tap(find.text('Students'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('hc-tab-badge')), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
  });
}
