import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/features/lesson/lesson_details.dart';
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
  body['scope_line'] = 'This and all later lessons.';
  for (final day in body['days'] as List) {
    for (final s in (day as Map)['slots'] as List) {
      if ((s as Map)['state'] == 'free') {
        s['scope_line'] = 'From Sat 12 Dec, every Sun at 9:00 am.';
      }
    }
  }
  return jsonReply(200, body);
}

/// `week_options` for the week of Sun 20 Dec: three suggestions and the
/// week's seven days (Mon 14 to Sun 20) with free times at 5:00 pm, and
/// 8:00 am on the Sunday.
ResponseBody weekOptions(RequestOptions _) {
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
  return jsonReply(200, {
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
  });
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
    expect(find.text('Sat 26 Dec'), findsOneWidget);
    expect(
      find.text("After it, Chloe's lessons go back to Saturdays at 11:00 am."),
      findsOneWidget,
    );
    expect(find.text('Go back'), findsOneWidget);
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
      'SOME WEEKS ARE TAKEN AT THIS TIME',
      takenWeek,
      'Skip this week',
      'Pick another time',
      "Skipped weeks aren't charged. Lisa can pick another time for them.",
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    Finder selected(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
      matching: find.byIcon(Icons.radio_button_checked),
    );
    expect(selected('Skip this week'), findsOneWidget);
    expect(selected('Pick another time'), findsNothing);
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
      'SUGGESTED TIMES',
      'Sun 20 Dec, 8:00 am',
      'Sun 20 Dec, 10:00 am',
      'Mon 14 Dec, 9:00 am',
      'OR ANY FREE TIME THAT WEEK',
      'Mon 14 – Sun 20 Dec',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    // Suggestions come above the day strip.
    expect(
      t.getTopLeft(find.text('Sun 20 Dec, 8:00 am')).dy,
      lessThan(t.getTopLeft(find.text('OR ANY FREE TIME THAT WEEK')).dy),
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

  testPhone('"This and all later lessons" shows "From Sat 12 Dec, every Sun at '
      '9:00 am."', (t) async {
    final app = await openSeriesPicker(
      t,
      label: 'This and all later lessons',
      optionsReply: allLaterOptions,
      proposeReply: sentReply,
    );
    expect(find.text('Until which lesson?'), findsNothing);
    expect(
      find.textContaining('This and all later lessons.', findRichText: true),
      findsOneWidget,
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    expect(
      find.textContaining(
        'From Sat 12 Dec, every Sun at 9:00 am.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    final q = app
        .requestsTo('GET', '/api/v1/coach/lessons/$lessonId/reschedule_options')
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
  });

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
    final details = LessonDetails.fromJson(example('coach_lesson'));

    Future<(TestApp, List<bool?>)> open(
      WidgetTester t,
      ResponseBody Function(RequestOptions) reply,
    ) async {
      final app = TestApp(
        token: 'tok',
        now: saturdayMorning,
        reply: (o) => o.path.endsWith('/skipped_weeks')
            ? reply(o)
            : errorReply(404, 'not_found'),
      );
      addTearDown(app.container.dispose);
      final answers = <bool?>[];
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: app.container,
          child: MaterialApp(
            theme: buildHiCoachTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async => answers.add(
                    await showSkipWeekSheet(
                      context,
                      seriesId: 'series-1',
                      details: details,
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      return (app, answers);
    }

    testPhone('lists the next twelve dates; skipping posts the usual date and '
        "shows the API's line", (t) async {
      final (app, answers) = await open(
        t,
        (_) => jsonReply(201, {
          'date': '2026-12-19',
          'line':
              "Chloe's Sat 19 Dec lesson is skipped. Lisa Moh is told and can "
              'pick another time for that week.',
        }),
      );
      expect(find.text('Sat 19 Dec'), findsOneWidget);
      expect(find.text('Sat 6 Mar'), findsOneWidget);
      expect(find.text('Sat 13 Mar'), findsNothing);
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pumpAndSettle();
      final post = app
          .requestsTo('POST', '/api/v1/coach/series/series-1/skipped_weeks')
          .single;
      expect(post.data, {'date': '2026-12-19'});
      expect(
        find.text(
          "Chloe's Sat 19 Dec lesson is skipped. Lisa Moh is told and can "
          'pick another time for that week.',
        ),
        findsOneWidget,
      );
      expect(answers, [true]);
      expect(find.text('Skip a week'), findsNothing);
    });

    testPhone("a refusal shows the API's message and keeps the sheet", (
      t,
    ) async {
      final (_, answers) = await open(
        t,
        (_) => errorReply(409, 'not_skippable'),
      );
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(find.text('test message for not_skippable'), findsOneWidget);
      expect(find.text('Skip a week'), findsOneWidget);
      expect(answers, isEmpty);
    });

    testPhone('button disabled while sending', (t) async {
      final gate = Completer<void>();
      final (app, _) = await open(
        t,
        (_) => jsonReply(201, {'date': '2026-12-19', 'line': 'Skipped.'}),
      );
      Iterable<RequestOptions> posts() =>
          app.requestsTo('POST', '/api/v1/coach/series/series-1/skipped_weeks');
      await t.tap(find.text('Sat 19 Dec'));
      await t.pumpAndSettle();
      app.adapter.hold = gate.future;
      await t.tap(find.text('Skip Sat 19 Dec'));
      await t.pump(const Duration(milliseconds: 50));
      expect(posts(), hasLength(1));
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await t.tap(find.text('Skip Sat 19 Dec'), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 50));
      expect(posts(), hasLength(1));
      gate.complete();
      await t.pumpAndSettle();
      expect(posts(), hasLength(1));
    });
  });
}
