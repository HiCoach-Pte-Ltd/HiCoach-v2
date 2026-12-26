import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show FilledButton, IconButton;
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/lesson/reschedule_options.dart';
import 'package:hi_coach/features/lesson/series_scope_sheet.dart';

import '../../support/fake_api.dart';
import 'lesson_screen_test.dart' show waiting;
import 'lesson_support.dart';

const lessonId = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';

/// Opens the picker from Chloe's lesson: Reschedule, then "This lesson only".
Future<TestApp> openPicker(
  WidgetTester t, {
  ResponseBody Function(RequestOptions)? optionsReply,
  ResponseBody Function(RequestOptions)? proposeReply,
}) async {
  final app = await pumpLesson(
    t,
    optionsReply: optionsReply,
    proposeReply: proposeReply,
  );
  await t.tap(find.text('Reschedule'));
  await t.pumpAndSettle();
  await t.tap(find.text('This lesson only'));
  await t.pumpAndSettle();
  return app;
}

/// The 201 answer: Chloe's lesson with the coach's request waiting.
ResponseBody sentReply(RequestOptions _) {
  final body = example('coach_lesson');
  waiting(body);
  body['actions'] = ['message', 'cancel'];
  return jsonReply(201, body);
}

void main() {
  test('the picker examples parse with takenWeeks', () {
    final one = RescheduleOptions.fromJson(example('coach_reschedule_options'));
    expect(one.days, hasLength(7));
    expect(one.days.first.slots.every((s) => s.takenWeeks.isEmpty), isTrue);
    final series = RescheduleOptions.fromJson(
      example('coach_series_change_options'),
    );
    final taken = series.days.first.slots
        .firstWhere((s) => s.takenWeeks.isNotEmpty)
        .takenWeeks;
    expect(taken.single.line, 'Sun 20 Dec is taken');
  });

  testPhone('Sun 13 Dec, as the Reschedule-pick board', (t) async {
    await openPicker(t);
    for (final s in [
      'Pick a new time',
      'Chloe (Lisa Moh)',
      'Booked Sat 12 Dec, 11:00 am · Condo court, East Coast',
      'Your Sunday hours: 7:00 am – 11:00 am',
      'Sun 13 Dec · 1-hour lessons',
      '7:00 am',
      '8:00 am',
      'Priya Lim',
      '9:00 am',
      '10:00 am',
      'Alex Tan',
      'Day off',
      'Pick a time',
      "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson "
          'stays on Sat 12 Dec, 11:00 am.',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(
      find.textContaining(
        'This lesson only. The weekly lesson stays on Saturdays at 11:00 am.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.text('Chosen'), findsNothing);
  });

  testPhone("the picker opens on the lesson's own day", (t) async {
    await openPicker(
      t,
      optionsReply: (_) {
        final body = example('coach_reschedule_options');
        (body['lesson'] as Map)
          ..['starts_at'] = '2026-12-16T11:00:00+08:00'
          ..['ends_at'] = '2026-12-16T12:00:00+08:00';
        return jsonReply(200, body);
      },
    );
    expect(find.text('Wed 16 Dec · 1-hour lessons'), findsOneWidget);
  });

  testPhone('taken slots and a day off are not tappable', (t) async {
    await openPicker(t);
    await t.tap(find.text('8:00 am'));
    await t.tap(find.text('10:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Chosen'), findsNothing);
    expect(find.text('Pick a time'), findsOneWidget);
    await t.tap(find.text('Day off'));
    await t.pumpAndSettle();
    expect(find.text('Sun 13 Dec · 1-hour lessons'), findsOneWidget);
  });

  testPhone("a day in the coach's holiday says so, and no time in it is "
      'called busy', (t) async {
    void holiday(Map<String, dynamic> body, int day) {
      final d = (body['days'] as List)[day] as Map;
      d['holiday'] = true;
      for (final s in (d['slots'] as List).cast<Map>()) {
        s
          ..['state'] = 'busy'
          ..['line'] = 'Holiday'
          ..['button'] = null;
      }
    }

    final app = await openPicker(
      t,
      optionsReply: (_) {
        final body = example('coach_reschedule_options');
        holiday(body, 0);
        return jsonReply(200, body);
      },
    );
    // Opens on the first day with times, not on the holiday.
    expect(find.text('Mon 14 Dec · 1-hour lessons'), findsOneWidget);
    expect(find.text('Holiday'), findsOneWidget);
    expect(find.text('Crossed out: busy'), findsOneWidget);
    await t.tap(find.text('Holiday'));
    await t.pumpAndSettle();
    expect(find.text('Mon 14 Dec · 1-hour lessons'), findsOneWidget);
    expect(app.requestsTo('POST', '/api/v1'), isEmpty);
  });

  testPhone('a week that is all holiday says Holiday, not busy', (t) async {
    await openPicker(
      t,
      optionsReply: (_) {
        final body = example('coach_reschedule_options');
        for (final d in (body['days'] as List).cast<Map>()) {
          d['holiday'] = true;
        }
        return jsonReply(200, body);
      },
    );
    // Seven days, and the line under the first.
    expect(find.text('Holiday'), findsNWidgets(8));
    expect(find.text('Crossed out: busy'), findsNothing);
    expect(find.text('Your Sunday hours: 7:00 am – 11:00 am'), findsNothing);
    expect(find.text('8:00 am'), findsNothing);
  });

  testPhone('another day shows its own times and hours', (t) async {
    await openPicker(t);
    await t.tap(find.text('14'));
    await t.pumpAndSettle();
    expect(find.text('Mon 14 Dec · 1-hour lessons'), findsOneWidget);
    expect(
      find.text('Your Monday hours: 7:00 am – 10:00 am and 5:00 pm – 9:00 pm'),
      findsOneWidget,
    );
  });

  testPhone('a held slot reads "Ravi Nair\'s series" and is not tappable', (
    t,
  ) async {
    await openPicker(
      t,
      optionsReply: (_) {
        final body = example('coach_reschedule_options');
        final slot =
            (((body['days'] as List)[1] as Map)['slots'] as List).firstWhere(
              (s) => (s as Map)['state'] == 'lesson',
            ) as Map;
        slot
          ..['state'] = 'series'
          ..['line'] = "Ravi Nair's weekly lesson";
        return jsonReply(200, body);
      },
    );
    await t.tap(find.text('14'));
    await t.pumpAndSettle();
    expect(find.text("Ravi Nair's weekly lesson"), findsOneWidget);
    await t.tap(find.text("Ravi Nair's weekly lesson"));
    await t.pumpAndSettle();
    expect(find.text('Chosen'), findsNothing);
  });

  testPhone("the lesson's own time is shown, not tappable, with no new copy", (
    t,
  ) async {
    await openPicker(
      t,
      optionsReply: (_) {
        final body = example('coach_reschedule_options');
        final slot =
            (((body['days'] as List)[0] as Map)['slots'] as List)[0] as Map;
        slot
          ..['state'] = 'current'
          ..['line'] = null
          ..['button'] = null;
        return jsonReply(200, body);
      },
    );
    await t.tap(find.text('7:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Chosen'), findsNothing);
    expect(find.text('Pick a time'), findsOneWidget);
  });

  testPhone('choosing 9:00 am makes the primary button "Send Sun 13 Dec, '
      '9:00 am to Lisa"', (t) async {
    await openPicker(t);
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Send Sun 13 Dec, 9:00 am to Lisa'), findsOneWidget);
    expect(find.text('Chosen'), findsOneWidget);
    expect(find.text('Pick a time'), findsNothing);
    expect(
      find.text(
        "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson "
        'stays on Sat 12 Dec, 11:00 am.',
      ),
      findsOneWidget,
    );
  });

  testPhone('sending posts and returns to the lesson showing "Request sent '
      'to Lisa"', (t) async {
    final app = await openPicker(t, proposeReply: sentReply);
    final readAgain = await holdPages(t, app);
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pumpAndSettle();
    expect(readAgain(), ['home', 'schedule', 'requests']);
    final post = app
        .requestsTo(
          'POST',
          '/api/v1/coach/lessons/$lessonId/reschedule_requests',
        )
        .single;
    expect(post.data, {
      'starts_at': '2026-12-13T09:00:00+08:00',
      'scope': 'this_lesson',
    });
    expect(find.text('Pick a new time'), findsNothing);
    expect(find.text('Request sent to Lisa'), findsOneWidget);
    expect(find.text("Chloe's backhand"), findsOneWidget);
  });

  testPhone('a week with no free time offers the next free day', (t) async {
    final app = await openPicker(
      t,
      optionsReply: (o) {
        final body = example('coach_reschedule_options');
        final days = body['days'] as List;
        if (o.queryParameters['from'] == '2026-12-14') {
          body['days'] = days.sublist(1);
        } else {
          final sunday = days[0] as Map;
          for (final s in sunday['slots'] as List) {
            (s as Map)
              ..['state'] = 'lesson'
              ..['line'] = 'Priya Lim'
              ..['button'] = null;
          }
          sunday
            ..['no_free_line'] = 'No free times on Sun 13 Dec.'
            ..['next_free'] = {
              'date': '2026-12-14',
              'button': 'Next free day: Mon 14 Dec',
            };
        }
        return jsonReply(200, body);
      },
    );
    expect(find.text('No free times on Sun 13 Dec.'), findsOneWidget);
    await t.tap(find.text('Next free day: Mon 14 Dec'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/$lessonId/reschedule_options',
          )
          .last
          .queryParameters['from'],
      '2026-12-14',
    );
    expect(find.text('Mon 14 Dec · 1-hour lessons'), findsOneWidget);
    expect(find.text('No free times on Sun 13 Dec.'), findsNothing);
  });

  testPhone('next week asks the API from the day after the last day shown', (
    t,
  ) async {
    final app = await openPicker(t);
    await t.tap(find.byTooltip('Next week'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/$lessonId/reschedule_options',
          )
          .last
          .queryParameters['from'],
      '2026-12-20',
    );
  });

  testPhone('the first request starts at today and Previous week is off', (
    t,
  ) async {
    final app = await openPicker(
      t,
      // The first page starts today, Sat 12 Dec.
      optionsReply: (_) {
        final body = example('coach_reschedule_options');
        ((body['days'] as List)[0] as Map)['date'] = '2026-12-12';
        return jsonReply(200, body);
      },
    );
    final first = app
        .requestsTo('GET', '/api/v1/coach/lessons/$lessonId/reschedule_options')
        .first;
    expect(first.queryParameters['scope'], 'this_lesson');
    expect(first.queryParameters.containsKey('from'), isFalse);
    Finder arrow(String tooltip) => find.ancestor(
      of: find.byTooltip(tooltip),
      matching: find.byType(IconButton),
    );
    expect(t.widget<IconButton>(arrow('Previous week')).onPressed, isNull);
    expect(t.widget<IconButton>(arrow('Next week')).onPressed, isNotNull);
  });

  testPhone('paging to another week keeps the times picked for this lesson', (
    t,
  ) async {
    await openPicker(t);
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Send Sun 13 Dec, 9:00 am to Lisa'), findsOneWidget);
    await t.tap(find.byTooltip('Next week'));
    await t.pumpAndSettle();
    // Several times can be offered across weeks (decided 7 Dec 2026).
    expect(find.text('Send Sun 13 Dec, 9:00 am to Lisa'), findsOneWidget);
  });

  testPhone('the picker says several times can be offered', (t) async {
    await openPicker(t);
    expect(
      find.text('Pick one time, or several for Lisa to choose from.'),
      findsOneWidget,
    );
  });

  testPhone('picking two times sends both for Lisa to choose from', (t) async {
    final app = await openPicker(t, proposeReply: sentReply);
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('7:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Chosen'), findsNWidgets(2));
    expect(find.text('Send 2 times'), findsOneWidget);
    expect(
      find.text('Lisa picks one: Sun 13 Dec, 7:00 am · Sun 13 Dec, 9:00 am'),
      findsOneWidget,
    );
    await t.tap(find.text('Send 2 times'));
    await t.pumpAndSettle();
    final post = app
        .requestsTo(
          'POST',
          '/api/v1/coach/lessons/$lessonId/reschedule_requests',
        )
        .single;
    expect(post.data, {
      'times': ['2026-12-13T07:00:00+08:00', '2026-12-13T09:00:00+08:00'],
      'scope': 'this_lesson',
    });
    expect(find.text('Request sent to Lisa'), findsOneWidget);
  });

  testPhone('tapping a picked time again takes it off', (t) async {
    final app = await openPicker(t, proposeReply: sentReply);
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('7:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    expect(find.text('Chosen'), findsOneWidget);
    expect(find.text('Send 2 times'), findsNothing);
    expect(find.textContaining('Lisa picks one'), findsNothing);
    await t.tap(find.text('Send Sun 13 Dec, 7:00 am to Lisa'));
    await t.pumpAndSettle();
    final post = app
        .requestsTo(
          'POST',
          '/api/v1/coach/lessons/$lessonId/reschedule_requests',
        )
        .single;
    expect(post.data, {
      'starts_at': '2026-12-13T07:00:00+08:00',
      'scope': 'this_lesson',
    });
  });

  testPhone('a coach with no weekly hours is sent to set them, and the times '
      'are read again after', (t) async {
    var set = false;
    final app = await openPicker(
      t,
      optionsReply: (_) {
        final body = example('coach_reschedule_options');
        if (!set) {
          body['next_free_date'] = null;
          for (final Map<String, dynamic> d in body['days'] as List) {
            d
              ..['day_off'] = true
              ..['hours'] = <Object>[]
              ..['hours_line'] = null
              ..['slots'] = <Object>[]
              ..['no_free_line'] = null
              ..['next_free'] = null;
          }
        }
        return jsonReply(200, body);
      },
    );
    expect(
      find.text(
        "You haven't set your weekly hours yet, so there are no times to "
        'pick here.',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Set your hours'));
    await t.pumpAndSettle();
    final router = app.container.read(routerProvider);
    expect(router.state.uri.path, Routes.setupHours);
    set = true;
    router.pop();
    await t.pumpAndSettle();
    expect(find.text('Set your hours'), findsNothing);
    expect(find.text('9:00 am'), findsOneWidget);
  });

  testPhone('button disabled while sending', (t) async {
    final gate = Completer<void>();
    final app = await openPicker(t, proposeReply: sentReply);
    Iterable<RequestOptions> posts() => app.requestsTo(
      'POST',
      '/api/v1/coach/lessons/$lessonId/reschedule_requests',
    );
    // Hold the answer back: the adapter waits for [gate] before replying.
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

  testPhone('a refused time shows the API message, then reloads', (t) async {
    var loads = 0;
    final app = await openPicker(
      t,
      optionsReply: (_) {
        loads++;
        return jsonReply(200, example('coach_reschedule_options'));
      },
      proposeReply: (_) => errorReply(422, 'slot_not_offered'),
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pumpAndSettle();
    expect(find.text('test message for slot_not_offered'), findsOneWidget);
    expect(loads, 2);
    expect(find.text('Chosen'), findsNothing);
    expect(find.text('Pick a time'), findsOneWidget);
    expect(find.text('Pick a new time'), findsOneWidget);
    // The lesson is read again too (a request may already be waiting on it):
    // the screen under the picker reloads once the coach is back on it.
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('GET', '/api/v1/coach/lessons/$lessonId'),
      hasLength(2),
    );
  });

  testPhone('with no signal the picked time stays, to be sent again', (
    t,
  ) async {
    var loads = 0;
    await openPicker(
      t,
      optionsReply: (_) {
        loads++;
        return jsonReply(200, example('coach_reschedule_options'));
      },
      proposeReply: offline,
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    // Nothing was sent, so nothing can have changed.
    expect(find.text('Send Sun 13 Dec, 9:00 am to Lisa'), findsOneWidget);
    expect(loads, 1);
  });

  testPhone('Close while sending: a failed call still reloads the lesson', (
    t,
  ) async {
    final gate = Completer<void>();
    final app = await openPicker(
      t,
      proposeReply: (_) => errorReply(409, 'reschedule_waiting'),
    );
    expect(
      app.requestsTo('GET', '/api/v1/coach/lessons/$lessonId'),
      hasLength(1),
    );
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    app.adapter.hold = gate.future;
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.text('Pick a new time'), findsNothing);
    gate.complete();
    await t.pumpAndSettle();
    expect(
      app.requestsTo('GET', '/api/v1/coach/lessons/$lessonId'),
      hasLength(2),
    );
  });

  testPhone('Close just as the answer lands goes back once, to the lesson', (
    t,
  ) async {
    final gate = Completer<void>();
    final app = await openPicker(t, proposeReply: sentReply);
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    app.adapter.hold = gate.future;
    await t.tap(find.text('Send Sun 13 Dec, 9:00 am to Lisa'));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byTooltip('Close'));
    // The page is still sliding away when the answer lands.
    await t.pump(const Duration(milliseconds: 20));
    gate.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(find.text('Pick a new time'), findsNothing);
    expect(find.text("Chloe's backhand"), findsOneWidget);
  });

  testPhone('a request already waiting shows the API message, and the lesson '
      'is read again', (t) async {
    final app = await openPicker(
      t,
      optionsReply: (_) => errorReply(409, 'reschedule_waiting'),
    );
    expect(find.text('test message for reschedule_waiting'), findsOneWidget);
    // Asking again gets the same answer, so it isn't offered, nor done unseen.
    expect(find.text('Try again'), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(
      app.requestsTo(
        'GET',
        '/api/v1/coach/lessons/$lessonId/reschedule_options',
      ),
      hasLength(1),
    );
    await t.tap(find.text('Back to the lesson'));
    await t.pumpAndSettle();
    expect(find.text("Chloe's backhand"), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$lessonId').length, 2);
  });

  testPhone('a failure that may pass offers Try again', (t) async {
    var fail = true;
    var asked = 0;
    await openPicker(
      t,
      optionsReply: (_) {
        asked++;
        return fail
            ? errorReply(503, 'server_error')
            : jsonReply(200, example('coach_reschedule_options'));
      },
    );
    expect(find.text('Back to the lesson'), findsNothing);
    fail = false;
    // At once: times left failed are asked for again by themselves later.
    asked = 0;
    await t.tap(find.text('Try again'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 1));
    expect(asked, 1);
    await t.pumpAndSettle();
    expect(find.text('Try again'), findsNothing);
    expect(find.text('9:00 am'), findsWidgets);
  });

  testPhone('close returns to the lesson without sending', (t) async {
    final app = await openPicker(t);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.text("Chloe's backhand"), findsOneWidget);
    expect(
      app.requestsTo(
        'POST',
        '/api/v1/coach/lessons/$lessonId/reschedule_requests',
      ),
      isEmpty,
    );
  });

  testPhone('the period route asks the API for that scope and end date', (
    t,
  ) async {
    final app = await pumpLesson(t);
    app.container
        .read(routerProvider)
        .push(
          Routes.reschedule(
            lessonId,
            scope: SeriesScope.until,
            until: '2027-01-02',
          ),
        );
    await t.pumpAndSettle();
    final q = app
        .requestsTo('GET', '/api/v1/coach/lessons/$lessonId/reschedule_options')
        .single
        .queryParameters;
    expect(q['scope'], 'until');
    expect(q['until_on'], '2027-01-02');
  });

  testPhone('a period route with no end date shows the lesson instead', (
    t,
  ) async {
    final app = await pumpLesson(t);
    app.container
        .read(routerProvider)
        .push('/lessons/$lessonId/reschedule?scope=until');
    await t.pumpAndSettle();
    expect(find.text('Pick a new time'), findsNothing);
    expect(find.text("Chloe's backhand"), findsOneWidget);
  });
}
