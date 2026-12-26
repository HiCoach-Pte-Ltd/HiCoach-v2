import 'dart:async';

import 'package:dio/dio.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/class_card.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:hi_coach/features/holiday/holiday_preview.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import 'holiday_support.dart';

const setLabel = 'Set holiday and cancel 2 lessons';

Finder setButton([String label = setLabel]) =>
    find.widgetWithText(OutlinedButton, label);

/// Dates picked, Continue tapped: the review.
Future<TestApp> openReview(
  WidgetTester t, {
  ResponseBody Function(RequestOptions)? previewReply,
  ResponseBody Function(RequestOptions)? setReply,
  String first = 'Thu 24 Dec',
  String last = 'Sun 27 Dec',
}) async {
  final app = await openDates(
    t,
    previewReply: previewReply,
    setReply: setReply,
  );
  await pickDays(t, first, last);
  await t.tap(find.text('Continue'));
  await t.pumpAndSettle();
  return app;
}

/// Mon 14 - Wed 16 Dec, set at Sun 13 Dec 8:00 pm: Ravi is within 24 hours.
Map<String, dynamic> shortNotice() {
  final b = example('coach_holiday_preview');
  final ravi = {
    'lesson': {
      'id': '11111111-0000-5000-8000-000000000001',
      'starts_at': '2026-12-14T19:00:00+08:00',
      'ends_at': '2026-12-14T20:00:00+08:00',
      'learner_name': 'Ravi Nair',
      'payer_name': null,
      'location_name': 'Condo court, Novena',
      'private_note': null,
      'status': 'confirmed',
      'late_cancellation': false,
      'series': {'weekday': 1},
      'reschedule': null,
    },
    'within_24_hours': true,
    'outcome': [
      'Ravi gets the lesson back as 1 h of credit.',
      'You get 1 penalty point.',
    ],
  };
  final chloe = (b['lessons'] as List)[1] as Map<String, dynamic>;
  chloe['outcome'] = [
    '1 h of credit goes back to Lisa\'s credits.',
    'No penalty: more than 24 hours away.',
  ];
  return b
    ..['starts_on'] = '2026-12-14'
    ..['ends_on'] = '2026-12-16'
    ..['days'] = 3
    ..['set_at'] = '2026-12-13T20:00:00+08:00'
    ..['lessons'] = [ravi, chloe]
    ..['requests'] = {
      'count': 2,
      'line': '2 requests in these dates are declined: James Wu and Priya Lim.',
    }
    ..['students'] = [
      {'name': 'Ravi Nair', 'line': 'Lessons resume Mon 21 Dec.'},
      {
        'name': 'Lisa Moh, for Chloe',
        'line': "Chloe's lessons carry on Sat 19 Dec.",
      },
    ]
    ..['what_happens'] = [
      "The lessons leave your Google Calendar and your students'.",
      'Your hours are blocked Mon 14 – Wed 16 Dec, so no one can book them.',
    ];
}

void main() {
  test('the holiday example parses, a week not created yet has no id', () {
    parseExample('coach_holiday_preview', readExample('coach_holiday_preview'));
    final p = HolidayPreview.fromJson(example('coach_holiday_preview'));
    expect(p.days, 4);
    expect(p.lessons, hasLength(2));
    expect(p.lessons.first.outcome, [
      "Sarah isn't charged. Nothing is taken from the card.",
    ]);
    expect(p.done, isNull);

    final body = example('coach_holiday_preview');
    final first = (body['lessons'] as List).first as Map<String, dynamic>;
    (first['lesson'] as Map<String, dynamic>)['id'] = null;
    first['outcome'] = ['Skipped. Nothing is charged.'];
    final skipped = HolidayPreview.fromJson(body).lessons.first;
    expect(skipped.isCreated, isFalse);
    expect(p.lessons.first.isCreated, isTrue);

    final done = HolidayPreview.fromJson(doneBody()).done!;
    expect(done.title, '2 lessons cancelled');
    expect(done.told, 'Sarah Chen and Lisa Moh have been told');
    expect(
      () => HolidayPreview.fromJson(
        example('coach_holiday_preview')..remove('days'),
      ),
      throwsFormatException,
    );
  });

  testPhone('Week view offers "Set a holiday", which asks who is away', (
    t,
  ) async {
    final app = holidayApp();
    await openSchedule(t, app);
    expect(find.text('Set a holiday'), findsOneWidget, reason: 'Week view');
    await t.tap(find.text('Day'));
    await t.pumpAndSettle();
    expect(find.text('Set a holiday'), findsNothing, reason: 'Week view only');
    await t.tap(find.text('Week'));
    await t.pumpAndSettle();
    await t.tap(find.text('Set a holiday'));
    await t.pumpAndSettle();
    expect(find.text('Who is away?'), findsOneWidget);
    await t.tap(find.text('Me'));
    await t.pumpAndSettle();
    expect(find.text('Tap your first day away, then your last.'), findsOne);
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
  });

  testPhone('the Holiday-dates board: tap 24 then 27', (t) async {
    final handle = t.ensureSemantics();
    final app = await openDates(t);
    expect(find.text('Set a holiday'), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/holidays/preview'), isEmpty);
    expect(find.text('2 lessons fall in these dates'), findsNothing);

    await t.tap(find.bySemanticsLabel('Thu 24 Dec'));
    await t.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Thu 24 Dec, first day of the holiday'),
      findsOneWidget,
    );
    // Still one day only: nothing is asked of the API yet.
    expect(app.requestsTo('GET', '/api/v1/coach/holidays/preview'), isEmpty);

    await t.tap(find.bySemanticsLabel('Sun 27 Dec'));
    await t.pumpAndSettle();
    expect(find.text('Thu 24 – Sun 27 Dec'), findsOneWidget);
    expect(find.text('· 4 days'), findsOneWidget);
    expect(find.text('2 lessons fall in these dates'), findsOneWidget);
    expect(
      find.text('You see each one before anything is cancelled.'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Fri 25 Dec, in the holiday'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Sun 27 Dec, last day of the holiday'),
      findsOneWidget,
    );
    final asked = app.requestsTo('GET', '/api/v1/coach/holidays/preview');
    expect(asked, hasLength(1));
    expect(asked.single.queryParameters, {
      'starts_on': '2026-12-24',
      'ends_on': '2026-12-27',
    });
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNotNull,
    );
    handle.dispose();
  });

  testPhone('picking again starts a new range; a later last day before the '
      'first starts over from it', (t) async {
    final handle = t.ensureSemantics();
    final app = await openDates(t);
    await pickDays(t, 'Thu 24 Dec', 'Sun 27 Dec');
    await t.tap(find.bySemanticsLabel('Mon 28 Dec'));
    await t.pumpAndSettle();
    expect(find.text('Mon 28 Dec'), findsOneWidget);
    expect(find.text('2 lessons fall in these dates'), findsNothing);
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNull,
    );
    // A last day before the first day makes it the first day.
    await t.tap(find.bySemanticsLabel('Sun 27 Dec'));
    await t.pumpAndSettle();
    expect(find.text('Sun 27 Dec'), findsOneWidget);
    expect(
      app.requestsTo('GET', '/api/v1/coach/holidays/preview'),
      hasLength(1),
    );
    handle.dispose();
  });

  testPhone('past days and days of an existing holiday can\'t be picked', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final app = await openDates(
      t,
      schedule: scheduleWith([
        {'starts_on': '2026-12-28', 'ends_on': '2026-12-29'},
      ]),
    );
    await t.tap(find.bySemanticsLabel('Tue 8 Dec, past'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Tue 8 Dec, past'), findsOneWidget);
    expect(find.text('Tue 8 Dec'), findsNothing);
    // Today can be picked.
    expect(find.bySemanticsLabel('Sat 12 Dec, today'), findsOneWidget);

    await t.tap(find.bySemanticsLabel('Mon 28 Dec, already a holiday'));
    await t.pumpAndSettle();
    expect(find.text('Mon 28 Dec'), findsNothing);
    await pickDays(t, 'Thu 24 Dec', 'Sun 27 Dec');
    expect(find.text('Thu 24 – Sun 27 Dec'), findsOneWidget);
    expect(
      app.requestsTo('GET', '/api/v1/coach/holidays/preview'),
      hasLength(1),
    );
    handle.dispose();
  });

  testPhone('months turn, and the past month cannot be opened', (t) async {
    final handle = t.ensureSemantics();
    await openDates(t);
    expect(find.byTooltip('Previous month'), findsOneWidget);
    await t.tap(find.byTooltip('Previous month'));
    await t.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
    await t.tap(find.byTooltip('Next month'));
    await t.pumpAndSettle();
    expect(find.text('January 2027'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Fri 1 Jan'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Sun 3 Jan'));
    await t.pumpAndSettle();
    expect(find.text('Fri 1 – Sun 3 Jan'), findsOneWidget);
    handle.dispose();
  });

  testPhone('a failed preview says so with Try again, and does not retry '
      'itself', (t) async {
    var calls = 0;
    final app = await openDates(
      t,
      previewReply: (_) {
        calls++;
        return calls == 1
            ? errorReply(500, 'server_error')
            : jsonReply(200, example('coach_holiday_preview'));
      },
    );
    await pickDays(t, 'Thu 24 Dec', 'Sun 27 Dec');
    await t.pump(const Duration(seconds: 30));
    expect(
      app.requestsTo('GET', '/api/v1/coach/holidays/preview'),
      hasLength(1),
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNull,
    );
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('2 lessons fall in these dates'), findsOneWidget);
  });

  testPhone('dates the API refuses show its message, no Try again', (t) async {
    await openDates(
      t,
      previewReply: (_) => errorReply(409, 'holiday_overlaps'),
    );
    await pickDays(t, 'Thu 24 Dec', 'Sun 27 Dec');
    expect(find.text('test message for holiday_overlaps'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNull,
    );
  });

  testPhone('the Holiday-review board', (t) async {
    await openReview(t);
    for (final s in [
      'Review your holiday',
      'Thu 24 – Sun 27 Dec · 4 days',
      'Thu 24 Dec',
      'Sarah Chen',
      'Sat 26 Dec',
      'Chloe (Lisa Moh)',
      "Sarah isn't charged. Nothing is taken from the card.",
      "1 h of credit goes back to Lisa's credits.",
      'Students who will be told',
      'Lessons to cancel · 2',
      'Lessons resume Thu 31 Dec.',
      'Lisa Moh, for Chloe',
      "Chloe's lessons resume Sat 2 Jan.",
      'They get your holiday dates and when their lessons resume.',
      'What happens',
      'No penalty: every lesson is more than 24 hours away.',
      "The lessons leave your Google Calendar and your students'.",
      'Your hours are blocked Thu 24 – Sun 27 Dec, so no one can book them.',
      setLabel,
    ]) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    expect(find.text('Within 24 hours'), findsNothing);
    expect(find.textContaining('If you set it now'), findsNothing);
    expect(find.byType(HcLessonCard), findsNWidgets(2));
    expect(setButton(), findsOneWidget);
  });

  testPhone(
    'the short-notice review: "If you set it now, Sun 13 Dec, 8:00 pm", '
    '"Within 24 hours" on Ravi, and the requests line',
    (t) async {
      await openReview(
        t,
        previewReply: (_) => jsonReply(200, shortNotice()),
        first: 'Mon 14 Dec',
        last: 'Wed 16 Dec',
      );
      for (final s in [
        'Mon 14 – Wed 16 Dec · 3 days\n'
            'If you set it now, Sun 13 Dec, 8:00 pm',
        'Within 24 hours',
        'Ravi Nair',
        'Ravi gets the lesson back as 1 h of credit.',
        'You get 1 penalty point.',
        'No penalty: more than 24 hours away.',
        '2 requests in these dates are declined: James Wu and Priya Lim.',
        'Lessons resume Mon 21 Dec.',
        "Chloe's lessons carry on Sat 19 Dec.",
      ]) {
        expect(find.text(s), findsWidgets, reason: s);
      }
      expect(find.text('Within 24 hours'), findsOneWidget);
    },
  );

  testPhone('a holiday longer than a month shows its length before the coach '
      'sets it', (t) async {
    const warning =
        'This holiday is more than 1 month long (41 days). Is that right?';
    await openReview(
      t,
      previewReply: (_) => jsonReply(
        200,
        example('coach_holiday_preview')..['warning'] = warning,
      ),
    );
    expect(find.text(warning), findsOneWidget);
    expect(find.text('Review your holiday'), findsOneWidget);
  });

  testPhone('a series week not created yet shows its date with "Skipped. '
      'Nothing is charged." and is not tappable', (t) async {
    final body = example('coach_holiday_preview');
    final lessons = body['lessons'] as List;
    final week = <String, dynamic>{
      'lesson': {
        ...(lessons.first as Map<String, dynamic>)['lesson']
            as Map<String, dynamic>,
        'id': null,
        'starts_at': '2026-12-31T18:00:00+08:00',
        'ends_at': '2026-12-31T19:00:00+08:00',
      },
      'within_24_hours': false,
      'outcome': ['Skipped. Nothing is charged.'],
    };
    body['lessons'] = [...lessons, week];
    await openReview(t, previewReply: (_) => jsonReply(200, body));
    expect(find.text('Skipped. Nothing is charged.'), findsOneWidget);
    expect(find.text('Thu 31 Dec'), findsOneWidget);
    final cards = t
        .widgetList<HcLessonCard>(find.byType(HcLessonCard))
        .toList();
    expect(cards, hasLength(3));
    expect(cards.last.onTap, isNull);
    // A skipped week is not a cancelled lesson: the count stays 2.
    expect(find.text('Lessons to cancel · 2'), findsOneWidget);
    expect(setButton(), findsOneWidget);
    await t.tap(find.text('Skipped. Nothing is charged.'));
    await t.pumpAndSettle();
    expect(find.text('Review your holiday'), findsOneWidget);
  });

  testPhone('no lessons in the dates: the review says "No lessons fall in '
      'these dates."', (t) async {
    final body = example('coach_holiday_preview')
      ..['lessons'] = []
      ..['students'] = []
      ..['what_happens'] = [
        'Your hours are blocked Thu 24 – Sun 27 Dec, so no one can book them.',
      ];
    await openReview(t, previewReply: (_) => jsonReply(200, body));
    expect(find.text('No lessons fall in these dates.'), findsOneWidget);
    expect(find.text('Lessons to cancel · 0'), findsNothing);
    expect(find.text('Students who will be told'), findsNothing);
    expect(find.byType(HcLessonCard), findsNothing);
    expect(
      find.text(
        'Your hours are blocked Thu 24 – Sun 27 Dec, so no one can book them.',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Set holiday'), findsOneWidget);
  });

  testPhone('only classes in the dates: they are counted, each with its day', (
    t,
  ) async {
    Map<String, dynamic> weekly(int day, {required bool soon}) => {
      'id': 'k$day',
      'title': 'Weekly rally',
      'starts_at': '2026-12-${day}T09:00:00+08:00',
      'ends_at': '2026-12-${day}T10:00:00+08:00',
      'location_name': 'Bishan Park court 2',
      'capacity': 2,
      'joined': 1,
      'joined_line': '1 of 2 joined',
      'weekly': true,
      'outcome': 'Cancelled. Its student is told, and nobody is charged.',
      'within_24_hours': soon,
    };
    final body = example('coach_holiday_preview')
      ..['lessons'] = []
      ..['students'] = []
      ..['classes'] = [weekly(24, soon: true), weekly(27, soon: false)];
    await openDates(t, previewReply: (_) => jsonReply(200, body));
    await pickDays(t, 'Thu 24 Dec', 'Sun 27 Dec');
    expect(find.text('2 classes fall in these dates'), findsOneWidget);

    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.textContaining('No lessons'), findsNothing);
    // When it is set decides the penalty point for the class so soon.
    expect(find.textContaining('If you set it now, '), findsOneWidget);
    expect(find.text('Classes to cancel · 2'), findsOneWidget);
    expect(find.text('Thu 24 Dec'), findsOneWidget);
    expect(find.text('Sun 27 Dec'), findsOneWidget);
    expect(find.text('Within 24 hours'), findsOneWidget);
    expect(setButton('Set holiday and cancel 2 classes'), findsOneWidget);
  });

  testPhone('a group class in the dates is listed as cancelled', (t) async {
    const outcome =
        'Cancelled. Its 2 students are told, and nobody is charged.';
    final body = example('coach_holiday_preview')
      ..['classes'] = [
        {
          'id': 'k1',
          'title': "Beginners' clinic",
          'starts_at': '2026-12-26T08:00:00+08:00',
          'ends_at': '2026-12-26T09:30:00+08:00',
          'location_name': 'Kallang Tennis Centre',
          'capacity': 4,
          'joined': 2,
          'joined_line': '2 of 4 joined',
          'weekly': true,
          'outcome': outcome,
        },
      ];
    await openReview(t, previewReply: (_) => jsonReply(200, body));
    expect(find.text('Classes to cancel · 1'), findsOneWidget);
    expect(find.byType(HcClassCard), findsOneWidget);
    expect(find.text("Beginners' clinic"), findsOneWidget);
    expect(find.text(outcome), findsOneWidget);
    expect(
      setButton('Set holiday and cancel 2 lessons and 1 class'),
      findsOneWidget,
    );
    // A server from before classes sends no list: none are shown.
    expect(
      HolidayPreview.fromJson(
        example('coach_holiday_preview')..remove('classes'),
      ).classes,
      isEmpty,
    );
    // A class less than 24 hours away gets a penalty point, as a lesson does;
    // a server from before that sends no flag.
    final parsed = HolidayPreview.fromJson(body).classes.single;
    expect(parsed.within24Hours, isFalse);
    final late = (body['classes'] as List).single as Map<String, dynamic>;
    late['within_24_hours'] = true;
    expect(HolidayPreview.fromJson(body).classes.single.within24Hours, isTrue);
  });

  testPhone('setting it shows the Holiday-done board; "Back to schedule" '
      'returns to Week view', (t) async {
    final app = await openReview(t);
    expect(app.requestsTo('GET', '/api/v1/coach/schedule'), hasLength(1));
    expect(app.requestsTo('GET', '/api/v1/coach/home'), hasLength(1));
    final told = browserHistory(t);
    await t.tap(setButton());
    await t.pumpAndSettle();
    expect(told.single.$2, isTrue, reason: "takes the form's place");
    final posted = app.requestsTo('POST', '/api/v1/coach/holidays').single;
    expect(posted.data, {
      'starts_on': '2026-12-24',
      'ends_on': '2026-12-27',
      'shown': example('coach_holiday_preview')['shown'],
    });
    for (final s in [
      'Holiday set',
      'Thu 24 – Sun 27 Dec',
      '2 lessons cancelled',
      "Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec. Sarah isn't charged; "
          "Lisa has the credit back.",
      'Sarah Chen and Lisa Moh have been told',
      'Weekly lessons resume after your holiday',
      'Sarah Chen on Thu 31 Dec. Chloe on Sat 2 Jan.',
      'Your hours are blocked',
      'No one can book Thu 24 – Sun 27 Dec.',
      'Back to schedule',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    // Schedule and Home are read again (Home when its tab is next shown).
    await t.tap(find.text('Back to schedule'));
    await t.pumpAndSettle();
    expect(find.text('Set a holiday'), findsOneWidget, reason: 'Week view');
    expect(find.text('Tap your first day away, then your last.'), findsNothing);
    expect(app.requestsTo('GET', '/api/v1/coach/schedule'), hasLength(2));
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', '/api/v1/coach/home'), hasLength(2));
  });

  testPhone("the browser's Back from a holiday that is set goes to Schedule, "
      'never to where it could be set again', (t) async {
    final app = await openReview(t);
    await t.tap(setButton());
    await t.pumpAndSettle();
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(find.text('Set a holiday'), findsOneWidget, reason: 'Week view');
    expect(app.requestsTo('POST', '/api/v1/coach/holidays'), hasLength(1));
  });

  /// 20 students: five are named, and a tap on the row names them all.
  Map<String, dynamic> many() {
    final names = [for (var i = 1; i <= 20; i++) 'Student $i'];
    Map<String, dynamic> long(String each, [String end = '']) => {
      'short':
          '${[for (final n in names.take(5)) '$n$each'].join(', ')} '
          'and 15 more$end',
      'all': [for (final n in names) '$n$each'],
    };
    final body = doneBody();
    (body['done'] as Map<String, dynamic>)
      ..['title'] = '20 lessons cancelled'
      ..['long'] = {
        'lessons': {
          ...long(' on Thu 24 Dec'),
          'short':
              'Student 1, Student 2, Student 3, Student 4, Student 5 and '
              '15 more. Nobody is charged.',
        },
        'told': long('', ' have been told'),
        'resume': long(' on Thu 31 Dec', '.'),
      };
    return body;
  }

  testPhone('a holiday that touches 20 students names five, and a tap on the '
      'row names them all', (t) async {
    await openReview(t, setReply: (_) => jsonReply(201, many()));
    await t.tap(setButton());
    await t.pumpAndSettle();
    expect(
      find.textContaining('Student 5 and 15 more. Nobody is charged.'),
      findsOneWidget,
    );
    expect(find.textContaining('Student 20'), findsNothing);
    expect(find.textContaining('Sarah Chen'), findsNothing);
    for (final (row, last) in [
      ('20 lessons cancelled', 'Student 20 on Thu 24 Dec'),
      (
        'Student 1, Student 2, Student 3, Student 4, Student 5 and 15 more '
            'have been told',
        'Student 20',
      ),
      ('Weekly lessons resume after your holiday', 'Student 20 on Thu 31 Dec'),
    ]) {
      await t.ensureVisible(find.text(row));
      await t.tap(find.text(row));
      await t.pumpAndSettle();
      expect(find.text(last), findsOneWidget, reason: '$row opens');
      expect(
        t.getSemantics(find.text(row)),
        isSemantics(isButton: true, hasExpandedState: true, isExpanded: true),
      );
      await t.tap(find.text(row));
      await t.pumpAndSettle();
      expect(find.text(last), findsNothing, reason: '$row shuts');
    }
  });

  testPhone('when few of them have weekly lessons, those stay a sentence', (
    t,
  ) async {
    final body = many();
    ((body['done'] as Map)['long'] as Map).remove('resume');
    await openReview(t, setReply: (_) => jsonReply(201, body));
    await t.tap(setButton());
    await t.pumpAndSettle();
    expect(find.text('20 lessons cancelled'), findsOneWidget);
    expect(
      find.text('Sarah Chen on Thu 31 Dec. Chloe on Sat 2 Jan.'),
      findsOneWidget,
    );
  });

  testPhone('a holiday that cancels nothing says so', (t) async {
    final body = doneBody()
      ..['lessons'] = []
      ..['students'] = []
      ..['done'] = {
        'title': 'No lessons cancelled',
        'lines': <String>[],
        'told': null,
        'resume': null,
      };
    await openReview(
      t,
      previewReply: (_) => jsonReply(200, body),
      setReply: (_) => jsonReply(201, body),
    );
    await t.tap(find.widgetWithText(FilledButton, 'Set holiday'));
    await t.pumpAndSettle();
    expect(find.text('Holiday set'), findsOneWidget);
    expect(find.text('No lessons cancelled'), findsOneWidget);
    expect(find.text('Weekly lessons resume after your holiday'), findsNothing);
    expect(find.text('Your hours are blocked'), findsOneWidget);
  });

  // On the web the address can be typed or bookmarked: no Schedule is behind
  // the holiday screens then, and leaving them left an empty page.
  for (final (button, lands) in [
    ('Back to schedule', 'Upcoming'),
    ('See your holidays', 'Your holidays'),
  ]) {
    testPhone('"$button" leads on when the app opened at Set a holiday', (
      t,
    ) async {
      final app = holidayApp();
      await openSchedule(t, app);
      app.container.read(routerProvider).go(Routes.holiday);
      await t.pumpAndSettle();
      await pickDays(t, 'Thu 24 Dec', 'Sun 27 Dec');
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await t.tap(setButton());
      await t.pumpAndSettle();
      await t.tap(find.text(button));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text(lands), findsWidgets);
      expect(find.text('Holiday set'), findsNothing);
    });
  }

  testPhone('button disabled while sending', (t) async {
    final gate = Completer<void>();
    final app = await openReview(t);
    app.adapter.hold = gate.future;
    await t.tap(setButton());
    await t.pump();
    expect(t.widget<OutlinedButton>(setButton()).onPressed, isNull);
    await t.tap(setButton(), warnIfMissed: false);
    await t.pump();
    gate.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '/api/v1/coach/holidays'), hasLength(1));
    expect(find.text('Holiday set'), findsOneWidget);
  });

  testPhone('a refusal shows the API message and reads the review again', (
    t,
  ) async {
    final app = await openReview(
      t,
      setReply: (_) => errorReply(409, 'holiday_overlaps'),
    );
    await t.tap(setButton());
    await t.pumpAndSettle();
    expect(find.text('test message for holiday_overlaps'), findsOneWidget);
    expect(find.text('Holiday set'), findsNothing);
    expect(
      app.requestsTo('GET', '/api/v1/coach/holidays/preview'),
      hasLength(3), // dates, review opening, after the refusal
    );
  });

  testPhone('it would do something else by now: the review says what, and '
      'one more press sends that', (t) async {
    var changed = false;
    final app = await openReview(
      t,
      previewReply: (_) => jsonReply(200, {
        ...example('coach_holiday_preview'),
        if (changed) ...{
          'shown': 'now',
          'what_happens': ['This is new.'],
        },
      }),
      setReply: (_) {
        if (changed) return jsonReply(201, doneBody());
        changed = true;
        return errorReply(409, 'shown_changed');
      },
    );
    await t.tap(setButton());
    await t.pumpAndSettle();
    expect(find.text('test message for shown_changed'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.text('This is new.', skipOffstage: false), findsOneWidget);
    await t.tap(setButton());
    await t.pumpAndSettle();
    expect(
      [
        for (final sent in app.requestsTo('POST', '/api/v1/coach/holidays'))
          (sent.data as Map)['shown'],
      ],
      [example('coach_holiday_preview')['shown'], 'now'],
    );
    expect(find.text('Holiday set'), findsOneWidget);
  });

  testPhone('set with the answer lost: the review stays, and pressing again '
      'says it is set', (t) async {
    var set = false;
    final app = await openReview(
      t,
      previewReply: (_) => set
          ? errorReply(409, 'holiday_overlaps')
          : jsonReply(200, example('coach_holiday_preview')),
      setReply: (o) {
        if (set) return jsonReply(201, doneBody());
        set = true;
        return noAnswer(o);
      },
    );
    await t.tap(setButton());
    await t.pumpAndSettle();
    expect(find.textContaining('This may have gone through'), findsOneWidget);
    expect(find.text('test message for holiday_overlaps'), findsNothing);
    // The message covers the button for a few seconds.
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await t.tap(setButton());
    await t.pumpAndSettle();
    expect(find.text('Holiday set'), findsOneWidget);
    expect(app.requestsTo('POST', '/api/v1/coach/holidays'), hasLength(2));
  });

  testPhone('the review reads the preview again as it opens and shows the new '
      'answer', (t) async {
    var calls = 0;
    final app = await openReview(
      t,
      previewReply: (_) {
        calls++;
        return jsonReply(
          200,
          calls == 1 ? example('coach_holiday_preview') : shortNotice(),
        );
      },
    );
    expect(
      app.requestsTo('GET', '/api/v1/coach/holidays/preview'),
      hasLength(2),
    );
    expect(
      find.textContaining('If you set it now, Sun 13 Dec, 8:00 pm'),
      findsOneWidget,
    );
    expect(find.text('You get 1 penalty point.'), findsOneWidget);
    expect(
      find.text('No penalty: every lesson is more than 24 hours away.'),
      findsNothing,
    );
  });

  testPhone('Back does nothing while sending', (t) async {
    final gate = Completer<void>();
    final app = await openReview(t);
    app.adapter.hold = gate.future;
    await t.tap(setButton());
    await t.pump();
    expect(
      t
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Symbols.chevron_left_rounded),
          )
          .onPressed,
      isNull,
    );
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.text('Review your holiday'), findsOneWidget);
    gate.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(find.text('Holiday set'), findsOneWidget);
    expect(find.text('2 lessons cancelled'), findsOneWidget);
  });
}
