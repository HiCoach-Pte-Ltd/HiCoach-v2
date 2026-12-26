import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_error.dart' show unreadableAnswer;
import 'package:hi_coach/features/lesson/reschedule_options.dart' show isoDate;
import 'package:hi_coach/features/lesson/skip_week_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import 'lesson_screen_test.dart' show waiting;
import 'lesson_support.dart';

const lessonId = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';
const takenWeek = 'Sun 20 Dec is taken';

ResponseBody periodOptions(RequestOptions _) =>
    jsonReply(200, example('coach_series_change_options'));

/// The picker of an "all later" change: every free slot carries the line to
/// show once it is chosen.
ResponseBody allLaterOptions(RequestOptions _) {
  final body = example('coach_series_change_options');
  body['scope'] = 'all_later';
  body['scope_line'] = 'This and all future lessons.';
  for (final day in body['days'] as List) {
    for (final s in (day as Map)['slots'] as List) {
      if ((s as Map)['state'] == 'free') {
        s['scope_line'] = 'From Sun 13 Dec, every Sun at 9:00 am.';
      }
    }
  }
  return jsonReply(200, body);
}

/// `week_options` for the week of Sun 20 Dec: three suggestions and the
/// week's seven days (Mon 14 to Sun 20) with free times at 5:00 pm, and
/// 8:00 am on the Sunday.
ResponseBody weekOptions(RequestOptions _) => jsonReply(200, weekBody());

Map<String, dynamic> weekBody() {
  Map<String, dynamic> slot(String day, String from, String to) => {
    'starts_at': '${day}T$from:00+08:00',
    'ends_at': '${day}T$to:00+08:00',
    'state': 'free',
    'learner_name': null,
    'line': null,
  };
  Map<String, dynamic> suggestion(String day, String from, String label) => {
    'starts_at': '${day}T$from:00+08:00',
    'ends_at': '${day}T$from:00+08:00',
    'label': label,
  };
  return {
    'date': '2026-12-19',
    'title': 'Another time for Sun 20 Dec',
    'suggestions': [
      suggestion('2026-12-20', '08:00', 'Sun 20 Dec, 8:00 am'),
      suggestion('2026-12-20', '10:00', 'Sun 20 Dec, 10:00 am'),
      suggestion('2026-12-14', '09:00', 'Mon 14 Dec, 9:00 am'),
    ],
    'days': [
      for (var d = 14; d <= 20; d++)
        {
          'date': '2026-12-$d',
          'day_off': false,
          'hours': [],
          'hours_line': 'Your hours',
          'slots': [
            if (d == 20) slot('2026-12-20', '08:00', '09:00'),
            slot('2026-12-$d', '17:00', '18:00'),
          ],
          'no_free_line': null,
        },
    ],
  };
}

/// The picker with two taken weeks at 9:00 am: Sun 20 Dec and Sun 3 Jan.
ResponseBody twoTaken(RequestOptions _) {
  final body = example('coach_series_change_options');
  for (final s in ((body['days'] as List).first as Map)['slots'] as List) {
    if (((s as Map)['taken_weeks'] as List).isNotEmpty) {
      s['taken_weeks'] = [
        {'date': '2026-12-19', 'line': takenWeek},
        {'date': '2027-01-02', 'line': 'Sun 3 Jan is taken'},
      ];
    }
  }
  return jsonReply(200, body);
}

/// `week_options` of either taken week of [twoTaken].
ResponseBody eitherWeek(RequestOptions o) {
  final body = weekBody();
  if (o.queryParameters['date'] != '2027-01-02') return jsonReply(200, body);
  body
    ..['date'] = '2027-01-02'
    ..['title'] = 'Another time for Sun 3 Jan'
    ..['suggestions'] = [
      {
        'starts_at': '2027-01-03T08:00:00+08:00',
        'ends_at': '2027-01-03T09:00:00+08:00',
        'label': 'Sun 3 Jan, 8:00 am',
      },
    ];
  for (final (i, d) in (body['days'] as List).cast<Map>().indexed) {
    d
      ..['date'] = isoDate(DateTime.utc(2026, 12, 28 + i))
      ..['slots'] = <Object?>[];
  }
  return jsonReply(200, body);
}

/// Chloe's lesson, Reschedule, then the sheet's [label]; for the period the
/// end date [until] is picked too.
Future<TestApp> openSeriesPicker(
  WidgetTester t, {
  required String label,
  String until = 'Sat 2 Jan',
  ResponseBody Function(RequestOptions)? optionsReply,
  ResponseBody Function(RequestOptions)? proposeReply,
  ResponseBody Function(RequestOptions)? weekOptionsReply,
}) async {
  final app = await pumpLesson(
    t,
    optionsReply: optionsReply ?? periodOptions,
    proposeReply: proposeReply,
    weekOptionsReply: weekOptionsReply ?? weekOptions,
  );
  await t.tap(find.text('Reschedule'));
  await t.pumpAndSettle();
  await t.tap(find.text(label));
  await t.pumpAndSettle();
  if (label == 'From this lesson until…') {
    await t.tap(find.text(until));
    await t.pumpAndSettle();
  }
  return app;
}

Future<void> tapScrolled(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

ResponseBody sentReply(RequestOptions _) {
  final body = example('coach_lesson');
  waiting(body);
  body['actions'] = ['message', 'cancel'];
  return jsonReply(201, body);
}

void main() {
  test('the series change example parses', () {
    parseExample(
      'coach_series_change_options',
      readExample('coach_series_change_options'),
    );
  });

  test('the skipped week example parses', () {
    parseExample(
      'coach_series_week_skipped',
      readExample('coach_series_week_skipped'),
    );
    final done = SkippedWeek.fromJson(example('coach_series_week_skipped'));
    expect(done.date, DateTime.utc(2027, 1, 18));
    expect(done.dates, [DateTime.utc(2027, 1, 18)]);
  });

  testPhone('another week starts with no time chosen for a weekly lesson', (
    t,
  ) async {
    await openSeriesPicker(t, label: 'From this lesson until…');
    await tapScrolled(t, find.text('9:00 am'));
    expect(find.text('Send Sun 13 Dec, 9:00 am to Lisa'), findsOneWidget);
    await tapScrolled(t, find.byTooltip('Next week'));
    expect(find.text('Send Sun 13 Dec, 9:00 am to Lisa'), findsNothing);
    expect(find.text('Pick a time'), findsOneWidget);
  });

  testPhone('"From this lesson until…" opens the end picker of the series\' '
      'own dates', (t) async {
    await pumpLesson(t, optionsReply: periodOptions);
    await t.tap(find.text('Reschedule'));
    await t.pumpAndSettle();
    await t.tap(find.text('From this lesson until…'));
    await t.pumpAndSettle();
    expect(find.text('Until which lesson?'), findsOneWidget);
    expect(find.text('Sat 19 Dec'), findsOneWidget);
    // Sat 26 Dec is skipped: no lesson to end on.
    expect(find.text('Sat 26 Dec'), findsNothing);
    expect(find.text('Sat 2 Jan'), findsOneWidget);
    expect(
      find.text("After it, Chloe's lessons go back to Saturdays at 11:00 am."),
      findsOneWidget,
    );
    expect(find.text('Go back'), findsOneWidget);
  });

  testPhone('end dates followed by different things each say their own', (
    t,
  ) async {
    const captions = [
      "After it, Chloe's lessons go back to Saturdays at 11:00 am.",
      "After it, Chloe's lessons are on Sundays at 9:00 am.",
    ];
    await pumpLesson(
      t,
      change: (j) {
        final series = j['series'] as Map;
        final choices = (series['until_choices'] as List).take(2).toList();
        for (final (i, c) in choices.indexed) {
          (c as Map)['caption'] = captions[i];
        }
        series['until_choices'] = choices;
      },
    );
    await t.tap(find.text('Reschedule'));
    await t.pumpAndSettle();
    await t.tap(find.text('From this lesson until…'));
    await t.pumpAndSettle();
    for (final caption in captions) {
      expect(find.text(caption), findsOneWidget, reason: caption);
    }
  });

  testPhone('Go back on the end picker returns to the lesson', (t) async {
    final app = await pumpLesson(t, optionsReply: periodOptions);
    await t.tap(find.text('Reschedule'));
    await t.pumpAndSettle();
    await t.tap(find.text('From this lesson until…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Go back'));
    await t.pumpAndSettle();
    expect(find.text('Until which lesson?'), findsNothing);
    expect(find.text("Chloe's backhand"), findsOneWidget);
    expect(
      app.requestsTo(
        'GET',
        '/api/v1/coach/lessons/$lessonId/reschedule_options',
      ),
      isEmpty,
    );
  });

  testPhone('the picker shows the period line', (t) async {
    final app = await openSeriesPicker(t, label: 'From this lesson until…');
    expect(find.text('Pick a new time'), findsOneWidget);
    expect(
      find.textContaining(
        'From Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at '
        '11:00 am.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    final q = app
        .requestsTo('GET', '/api/v1/coach/lessons/$lessonId/reschedule_options')
        .single
        .queryParameters;
    expect(q['scope'], 'until');
    expect(q['until_on'], '2027-01-02');
  });

  testPhone('choosing a time with taken weeks lists them before sending', (
    t,
  ) async {
    await openSeriesPicker(t, label: 'From this lesson until…');
    expect(find.text('Some weeks are taken at this time'), findsNothing);
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    for (final s in [
      'Some weeks are taken at this time',
      takenWeek,
      'Skip this week',
      'Pick another time',
      "Skipped weeks aren't charged. Lisa can pick another time for them.",
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    FontWeight? weight(String label) =>
        t.widget<Text>(find.text(label)).style?.fontWeight;
    expect(weight('Skip this week'), FontWeight.w600);
    expect(weight('Pick another time'), FontWeight.w400);
    // Another time has no taken week: nothing is listed.
    await t.tap(find.text('7:00 am'));
    await t.pumpAndSettle();
    expect(find.text(takenWeek), findsNothing);
  });

  testPhone('"Pick another time" shows the suggested times first, then the '
      'rest of that week', (t) async {
    final app = await openSeriesPicker(t, label: 'From this lesson until…');
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time'));
    for (final s in [
      'Another time for Sun 20 Dec',
      'Suggested times',
      'Sun 20 Dec, 8:00 am',
      'Sun 20 Dec, 10:00 am',
      'Mon 14 Dec, 9:00 am',
      'Or any free time that week',
      'Mon 14 – Sun 20 Dec',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    // Suggestions come above the day strip.
    expect(
      t.getTopLeft(find.text('Sun 20 Dec, 8:00 am')).dy,
      lessThan(t.getTopLeft(find.text('Or any free time that week')).dy),
    );
    final q = app
        .requestsTo('GET', '/api/v1/coach/lessons/$lessonId/week_options')
        .single
        .queryParameters;
    expect(q, {
      'scope': 'until',
      'until_on': '2027-01-02',
      'date': '2026-12-19',
      'starts_at': '2026-12-13T09:00:00+08:00',
    });
  });

  testPhone('choosing a time shows the choice on the taken week', (t) async {
    await openSeriesPicker(t, label: 'From this lesson until…');
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time'));
    await t.tap(find.text('Sun 20 Dec, 8:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Another time for Sun 20 Dec'), findsNothing);
    expect(find.text('Sun 20 Dec moves to 8:00 am'), findsOneWidget);
    // Another day of that week, from the strip.
    await tapScrolled(t, find.text('Sun 20 Dec moves to 8:00 am'));
    await t.tap(find.text('19'));
    await t.pumpAndSettle();
    await t.tap(find.text('5:00 pm'));
    await t.pumpAndSettle();
    expect(
      find.text('Sun 20 Dec moves to Sat 19 Dec, 5:00 pm'),
      findsOneWidget,
    );
    // Back to skipping.
    await tapScrolled(t, find.text('Skip this week'));
    expect(find.text('Pick another time'), findsOneWidget);
  });

  testPhone('a day off and a busy time in that week cannot be picked, and a '
      'day with nothing free says so', (t) async {
    final body = weekBody();
    final days = (body['days'] as List).cast<Map<String, dynamic>>();
    days[0]
      ..['day_off'] = true
      ..['hours_line'] = null
      ..['slots'] = <Object?>[];
    days[1]
      ..['slots'] = <Object?>[]
      ..['no_free_line'] = 'No free times on Tue 15 Dec.';
    ((days[6]['slots'] as List).first as Map)
      ..['state'] = 'lesson'
      ..['learner_name'] = 'Priya Lim'
      ..['line'] = 'Priya Lim';
    await openSeriesPicker(
      t,
      label: 'From this lesson until…',
      weekOptionsReply: (_) => jsonReply(200, body),
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time'));
    Finder inSheet(String text) => find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text(text),
    );
    // It opens on the first day that isn't off.
    expect(inSheet('No free times on Tue 15 Dec.'), findsOneWidget);
    await t.tap(inSheet('14'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(inSheet('No free times on Tue 15 Dec.'), findsOneWidget);
    await t.tap(inSheet('20'));
    await t.pumpAndSettle();
    expect(inSheet('Priya Lim'), findsOneWidget);
    await t.tap(inSheet('8:00 am'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await t.tap(inSheet('5:00 pm'));
    await t.pumpAndSettle();
    expect(find.text('Sun 20 Dec moves to 5:00 pm'), findsOneWidget);
  });

  testPhone("the week's times that don't come say why, and Try again asks "
      'again; a refusal has none', (t) async {
    // One that can't be read: the app doesn't ask again by itself.
    ResponseBody Function() answer = () => jsonReply(200, <String, dynamic>{});
    await openSeriesPicker(
      t,
      label: 'From this lesson until…',
      weekOptionsReply: (_) => answer(),
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time'));
    expect(find.text("Couldn't load times."), findsOneWidget);
    answer = () => errorReply(409, 'not_movable');
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('test message for not_movable'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await t.tap(find.text('Go back'));
    await t.pumpAndSettle();
    expect(find.text('Pick another time'), findsOneWidget);
  });

  testPhone('of two taken weeks each keeps its own choice, also when there is '
      "no signal or the answer can't be read", (t) async {
    ResponseBody Function(RequestOptions) answer = offline;
    final app = await openSeriesPicker(
      t,
      label: 'From this lesson until…',
      optionsReply: twoTaken,
      weekOptionsReply: eitherWeek,
      proposeReply: (o) => answer(o),
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time').first);
    await t.tap(find.text('Sun 20 Dec, 8:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time'));
    expect(find.text('Mon 28 Dec – Sun 3 Jan'), findsOneWidget);
    await t.tap(find.text('Sun 3 Jan, 8:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Sun 20 Dec moves to 8:00 am'), findsOneWidget);
    expect(find.text('Sun 3 Jan moves to 8:00 am'), findsOneWidget);
    await tapScrolled(t, find.text('Skip this week').last);
    await tapScrolled(t, find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    expect(find.text('Sun 20 Dec moves to 8:00 am'), findsOneWidget);
    // Once the message is gone from over the button.
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    answer = (_) => jsonReply(201, <String, dynamic>{});
    await tapScrolled(t, find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    expect(find.text(unreadableAnswer), findsOneWidget);
    expect(find.text('Pick a new time'), findsOneWidget);
    expect(
      app
          .requestsTo(
            'POST',
            '/api/v1/coach/lessons/$lessonId/reschedule_requests',
          )
          .last
          .data['weeks'],
      [
        {
          'date': '2026-12-19',
          'choice': 'move',
          'starts_at': '2026-12-20T08:00:00+08:00',
        },
        {'date': '2027-01-02', 'choice': 'skip'},
      ],
    );
  });

  testPhone('closing the week picker keeps the week skipped', (t) async {
    await openSeriesPicker(t, label: 'From this lesson until…');
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time'));
    await t.tap(find.text('Go back'));
    await t.pumpAndSettle();
    expect(find.text('Another time for Sun 20 Dec'), findsNothing);
    expect(find.text('Pick another time'), findsOneWidget);
  });

  testPhone('sending posts scope, until_on and one entry per taken week', (
    t,
  ) async {
    final app = await openSeriesPicker(
      t,
      label: 'From this lesson until…',
      proposeReply: sentReply,
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pumpAndSettle();
    final posts = app
        .requestsTo(
          'POST',
          '/api/v1/coach/lessons/$lessonId/reschedule_requests',
        )
        .toList();
    expect(posts.single.data, {
      'starts_at': '2026-12-13T09:00:00+08:00',
      'scope': 'until',
      'until_on': '2027-01-02',
      'weeks': [
        {'date': '2026-12-19', 'choice': 'skip'},
      ],
    });
    expect(find.text('Pick a new time'), findsNothing);
    expect(find.text('Request sent to Lisa'), findsOneWidget);
  });

  testPhone('another time for a week is sent as a move', (t) async {
    final app = await openSeriesPicker(
      t,
      label: 'From this lesson until…',
      proposeReply: sentReply,
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time'));
    await t.tap(find.text('Sun 20 Dec, 8:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo(
            'POST',
            '/api/v1/coach/lessons/$lessonId/reschedule_requests',
          )
          .single
          .data['weeks'],
      [
        {
          'date': '2026-12-19',
          'choice': 'move',
          'starts_at': '2026-12-20T08:00:00+08:00',
        },
      ],
    );
  });

  testPhone('choosing another time clears the choices of the taken weeks', (
    t,
  ) async {
    await openSeriesPicker(t, label: 'From this lesson until…');
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await tapScrolled(t, find.text('Pick another time'));
    await t.tap(find.text('Sun 20 Dec, 8:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('7:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Sun 20 Dec moves to 8:00 am'), findsNothing);
    expect(find.text('Pick another time'), findsOneWidget);
  });

  testPhone(
    '"This and all future lessons" shows "From Sun 13 Dec, every Sun at '
    '9:00 am."',
    (t) async {
      final app = await openSeriesPicker(
        t,
        label: 'This and all future lessons',
        optionsReply: allLaterOptions,
        proposeReply: sentReply,
      );
      expect(find.text('Until which lesson?'), findsNothing);
      expect(
        find.textContaining('This and all future lessons.', findRichText: true),
        findsOneWidget,
      );
      await t.tap(find.text('9:00 am'));
      await t.pumpAndSettle();
      expect(
        find.textContaining(
          'From Sun 13 Dec, every Sun at 9:00 am.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      final q = app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/$lessonId/reschedule_options',
          )
          .single
          .queryParameters;
      expect(q['scope'], 'all_later');
      expect(q.containsKey('until_on'), isFalse);
      await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
      await t.pumpAndSettle();
      expect(
        app
            .requestsTo(
              'POST',
              '/api/v1/coach/lessons/$lessonId/reschedule_requests',
            )
            .single
            .data,
        {
          'starts_at': '2026-12-13T09:00:00+08:00',
          'scope': 'all_later',
          'weeks': [
            {'date': '2026-12-19', 'choice': 'skip'},
          ],
        },
      );
    },
  );

  testPhone('button disabled while sending', (t) async {
    final gate = Completer<void>();
    final app = await openSeriesPicker(
      t,
      label: 'From this lesson until…',
      proposeReply: sentReply,
    );
    Iterable<RequestOptions> posts() => app.requestsTo(
      'POST',
      '/api/v1/coach/lessons/$lessonId/reschedule_requests',
    );
    app.adapter.hold = gate.future;
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pump(const Duration(milliseconds: 50));
    expect(posts(), hasLength(1));
    final button = t.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pump(const Duration(milliseconds: 50));
    expect(posts(), hasLength(1));
    gate.complete();
    await t.pumpAndSettle();
    expect(posts(), hasLength(1));
    expect(find.text('Request sent to Lisa'), findsOneWidget);
  });

  group('Skip a week', () {
    const seriesId = '73bbbad9-ee0c-5fc0-8bf6-5445dcae3090';
    const path = '/api/v1/coach/series/$seriesId/skipped_weeks';
    const done =
        "Chloe's Sat 19 Dec lesson is skipped. Lisa Moh is told and can pick "
        'another time for that week.';

    Future<TestApp> open(
      WidgetTester t, {
      ResponseBody Function(RequestOptions)? skipReply,
    }) async {
      final app = await pumpLesson(t, skipReply: skipReply);
      await t.tap(find.text('Skip a week'));
      await t.pumpAndSettle();
      return app;
    }

    testPhone('the lesson offers the action only when the API does', (t) async {
      await pumpLesson(
        t,
        change: (j) => (j['actions'] as List).remove('skip_week'),
      );
      expect(find.text('Skip a week'), findsNothing);
    });

    testPhone('lists the API\'s weeks; the button waits for a choice', (
      t,
    ) async {
      await open(t);
      expect(find.text('Sat 12 Dec'), findsOneWidget);
      expect(find.text('Sat 19 Dec'), findsOneWidget);
      expect(find.text('Sat 26 Dec'), findsNothing);
      expect(find.text('Sat 6 Mar'), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(find.text('Pick the weeks'), findsOneWidget);
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(find.text('Skip Sat 19 Dec'), findsOneWidget);
      expect(
        t.widget<Text>(find.text('Sat 19 Dec')).style?.fontWeight,
        FontWeight.w600,
      );
      // Several can be ticked; tapping one again unticks it.
      await t.tap(find.text('Sat 12 Dec'));
      await t.pumpAndSettle();
      expect(find.text('Skip 2 weeks'), findsOneWidget);
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(find.text('Skip Sat 12 Dec'), findsOneWidget);
    });

    testPhone('several weeks are skipped in one call, in the order offered', (
      t,
    ) async {
      final app = await open(
        t,
        skipReply: (_) => jsonReply(201, {
          'date': '2026-12-12',
          'dates': ['2026-12-12', '2026-12-19'],
          'line': 'Both skipped.',
        }),
      );
      await t.tap(find.text('Sat 19 Dec'));
      await t.tap(find.text('Sat 12 Dec'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip 2 weeks'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', path).single.data, {
        'dates': ['2026-12-12', '2026-12-19'],
        'shown': ['1797044400-1', '1797649200-0'],
      });
      expect(find.text('Both skipped.'), findsOneWidget);
    });

    testPhone('skipping posts the usual date, shows the API line and reloads '
        'the lesson', (t) async {
      final app = await open(
        t,
        skipReply: (_) => jsonReply(201, {'date': '2026-12-19', 'line': done}),
      );
      final readAgain = await holdPages(t, app);
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(readAgain(), ['home', 'schedule', 'requests']);
      expect(app.requestsTo('POST', path).single.data, {
        'dates': ['2026-12-19'],
        'shown': ['1797649200-0'],
      });
      expect(find.text(done), findsOneWidget);
      expect(find.text('Pick the weeks'), findsNothing);
      expect(
        app.requestsTo('GET', '/api/v1/coach/lessons/$lessonId'),
        hasLength(2),
      );
    });

    testPhone("a refusal shows the API's message and keeps the sheet", (
      t,
    ) async {
      final app = await open(
        t,
        skipReply: (_) => errorReply(409, 'not_skippable'),
      );
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(find.text('test message for not_skippable'), findsOneWidget);
      expect(find.text('Skip Sat 19 Dec'), findsOneWidget);
      // The lesson under it is read again.
      expect(
        app.requestsTo('GET', '/api/v1/coach/lessons/$lessonId'),
        hasLength(2),
      );
    });

    testPhone("an answer that can't be read says so, and what it may have "
        'changed is read again', (t) async {
      final app = await open(
        t,
        skipReply: (_) => jsonReply(201, <String, dynamic>{}),
      );
      final readAgain = await holdPages(t, app);
      final lesson = app
          .requestsTo('GET', '/api/v1/coach/lessons/$lessonId')
          .length;
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(find.text(unreadableAnswer), findsOneWidget);
      expect(readAgain(), containsAll(['requests', 'home', 'schedule']));
      expect(
        app.requestsTo('GET', '/api/v1/coach/lessons/$lessonId'),
        hasLength(lesson + 1),
      );
    });

    testPhone('a week changed since: nothing is skipped, and the sheet shows '
        'the weeks as they are now, still ticked', (t) async {
      var changed = false;
      const point = 'You get 1 penalty point for Fri 18 Dec.';
      final app = await pumpLesson(
        t,
        lessonReply: (_) {
          final j = example('coach_lesson');
          if (changed) {
            (((j['series'] as Map)['skip_choices'] as List)[1] as Map)
              ..['label'] = 'Fri 18 Dec'
              ..['penalty_line'] = point
              ..['shown'] = 'new';
          }
          return jsonReply(200, j);
        },
        skipReply: (_) {
          if (changed) {
            return jsonReply(201, {'date': '2026-12-19', 'line': done});
          }
          changed = true;
          return errorReply(409, 'shown_changed');
        },
      );
      await t.tap(find.text('Skip a week'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(find.text('test message for shown_changed'), findsOneWidget);
      expect(find.text(point), findsOneWidget);
      await t.tap(find.text('Skip Fri 18 Dec'));
      await t.pumpAndSettle();
      expect(find.text(done), findsOneWidget);
      expect(app.requestsTo('POST', path).last.data, {
        'dates': ['2026-12-19'],
        'shown': ['new'],
      });
    });

    testPhone('when the changed weeks cannot be read again, the sheet closes '
        'and says why nothing was skipped', (t) async {
      var changed = false;
      await pumpLesson(
        t,
        lessonReply: (_) => changed
            ? errorReply(503, 'server_error')
            : jsonReply(200, example('coach_lesson')),
        skipReply: (_) {
          changed = true;
          return errorReply(409, 'shown_changed');
        },
      );
      await t.tap(find.text('Skip a week'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pump(const Duration(seconds: 6));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('test message for shown_changed'), findsOneWidget);
      expect(find.text('Skip weeks'), findsNothing);
      await t.pumpAndSettle();
    });

    testPhone('a penalty point is said also when another week is ticked', (
      t,
    ) async {
      await open(t);
      await t.tap(find.text('Sat 12 Dec'));
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(
        find.text(
          'You get 1 penalty point for Sat 12 Dec, because the lesson is less '
          'than 24 hours away.',
        ),
        findsOneWidget,
      );
    });

    testPhone('button disabled while sending', (t) async {
      final gate = Completer<void>();
      final app = await open(
        t,
        skipReply: (_) =>
            jsonReply(201, {'date': '2026-12-19', 'line': 'Skipped.'}),
      );
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      app.adapter.hold = gate.future;
      // Twice, before the button can go off.
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pump(const Duration(milliseconds: 50));
      expect(app.requestsTo('POST', path), hasLength(1));
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, 'Go back'))
            .onPressed,
        isNull,
      );
      await t.tap(find.text('Skip Sat 19 Dec'), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 50));
      expect(app.requestsTo('POST', path), hasLength(1));
      gate.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', path), hasLength(1));
    });
  });
}
