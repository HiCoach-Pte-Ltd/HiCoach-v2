import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_error.dart' show unreadableAnswer;
import 'package:hi_coach/features/lesson/weather_options.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import 'lesson_support.dart';

/// 9:20 am on Sat 12 Dec: Marcus's 9:00 am lesson is under way.
final nineTwenty = DateTime.utc(2026, 12, 12, 1, 20);

const marcusId = 'ce730386-0718-54ed-9b83-1bb9c7193159';

/// Marcus Tan's Sat 12 Dec 9:00 am lesson (the weather options example's
/// lesson card), a one-off.
void marcus(Map<String, dynamic> j) {
  j['title'] = 'Tennis lesson';
  j['series'] = null;
  j['payment'] = null;
  j['actions'] = ['reschedule', 'message', 'report_weather', 'cancel'];
  j['cancel'] = {
    'withdraw': false,
    'reasons': {
      'this_lesson': ['weather', 'student_asked', 'other'],
    },
  };
  j['lesson'] = example('coach_weather_options')['lesson'];
}

/// The weather report as the API answers it at 9:20 am: 30 min played, and
/// the waiver up to the time played.
ResponseBody reportedReply(RequestOptions _) {
  final body = example('coach_lesson');
  marcus(body);
  body['actions'] = ['message', 'waive'];
  body['weather'] = {
    'stopped_at': '2026-12-12T09:20:00+08:00',
    'played_minutes': 30,
    'unplayed_minutes': 30,
    'line':
        'Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 min '
        'of credit back.',
    'waived_minutes': null,
    'waived_at': null,
    'waived_line': null,
    'waiver': weatherWaiver(),
  };
  return jsonReply(200, body);
}

/// A waiver stepper up to the 30 min played.
Map<String, dynamic> weatherWaiver({int? current}) => {
  'max_minutes': 30,
  'of_line': 'of 30 min',
  'current_minutes': current,
  'options': [
    for (var m = 5; m <= 30; m += 5)
      {
        'minutes': m,
        'label': '$m min',
        'button': m == current ? null : 'Give back $m min',
        'lines': [
          'Marcus gets $m min of credit back with you.',
          "Your earnings for this lesson don't change.",
        ],
      },
  ],
};

Future<TestApp> openWeatherSheet(
  WidgetTester t, {
  ResponseBody Function(RequestOptions)? optionsReply,
  ResponseBody Function(RequestOptions)? reportReply,
  ResponseBody Function(RequestOptions)? lessonReply,
}) async {
  final app = await pumpLesson(
    t,
    now: nineTwenty,
    change: marcus,
    weatherOptionsReply: optionsReply,
    weatherReportReply: reportReply ?? reportedReply,
    lessonReply: lessonReply,
  );
  await t.tap(find.text('Weather stop'));
  await t.pumpAndSettle();
  return app;
}

void main() {
  test('the weather example parses', () {
    parseExample('coach_weather_options', readExample('coach_weather_options'));
    final o = WeatherOptions.fromJson(example('coach_weather_options'));
    expect(o.stepLine, 'Time played rounds up to the next 15 minutes.');
    expect(o.beforeStart, isNull);
    expect(o.stopTimes, hasLength(6));
    expect(o.stopTimes[4].label, '9:20 am');
    expect(o.stopTimes[4].playedMinutes, 30);
    expect(o.stopTimes[4].stoppedAtWire, '2026-12-12T09:20:00+08:00');
  });

  testPhone(
    'Weather stop opens "When did weather stop play?" with the API\'s times',
    (t) async {
      final app = await openWeatherSheet(t);
      for (final s in [
        'When did weather stop play?',
        'Marcus Tan · Sat 12 Dec, 9:00 am',
        'Time played rounds up to the next 15 minutes.',
        '9:00 am',
        '9:05 am',
        '9:10 am',
        '9:15 am',
        '9:20 am',
        '9:25 am',
        'Go back',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      // Nothing is chosen yet: no outcome, and the button is off.
      expect(find.textContaining('min played'), findsNothing);
      final button = find.widgetWithText(FilledButton, 'Weather stop');
      expect(button, findsOneWidget);
      expect(t.widget<FilledButton>(button).onPressed, isNull);
      expect(
        app
            .requestsTo(
              'GET',
              '/api/v1/coach/lessons/$marcusId/weather_options',
            )
            .length,
        1,
      );
    },
  );

  testPhone('while the times load, the sheet says so', (t) async {
    final app = await pumpLesson(t, now: nineTwenty, change: marcus);
    final answer = slow(app);
    await t.tap(find.text('Weather stop'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('When did weather stop play?'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    answer();
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading'), findsNothing);
  });

  testPhone('choosing 9:20 am shows its lines and "Weather stop at 9:20 am"', (
    t,
  ) async {
    await openWeatherSheet(t);
    await t.tap(find.text('9:20 am'));
    await t.pumpAndSettle();
    for (final s in [
      '30 min played. Marcus gets 30 min of credit for booked or new lessons with you.',
      "Marcus's card is charged in full.",
      "Your earnings for this lesson don't change.",
      'Weather stop at 9:20 am',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    FontWeight? weight(String label) =>
        t.widget<Text>(find.text(label)).style?.fontWeight;
    expect(weight('9:20 am'), FontWeight.w600);
    expect(weight('9:25 am'), FontWeight.w400);
    // Nothing played at the start.
    await t.tap(find.text('9:00 am'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Nothing played. Marcus gets 1 h of credit for booked or new lessons with you.',
      ),
      findsOneWidget,
    );
  });

  testPhone('reporting posts stopped_at; the lesson shows the weather line and '
      '"Make an exception for Marcus"', (t) async {
    final app = await openWeatherSheet(t);
    final readAgain = await holdPages(t, app);
    await t.tap(find.text('9:20 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Weather stop at 9:20 am'));
    await t.pumpAndSettle();
    expect(readAgain(), ['home', 'schedule', 'requests']);
    final post = app
        .requestsTo('POST', '/api/v1/coach/lessons/$marcusId/weather_report')
        .single;
    expect(post.data, {'stopped_at': '2026-12-12T09:20:00+08:00'});
    expect(find.text('Weather reported. Marcus is told.'), findsOneWidget);
    expect(find.text('When did weather stop play?'), findsNothing);
    expect(
      find.text(
        'Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 min '
        'of credit back.',
      ),
      findsOneWidget,
    );
    // The waive section is on the screen, not behind a button.
    expect(find.text('Make an exception for Marcus'), findsOneWidget);
    expect(find.text('of 30 min'), findsOneWidget);
    expect(find.text('Give credit back'), findsNothing);
    expect(find.text('Weather stop'), findsNothing);
    // Schedule and Home are read again.
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', '/api/v1/coach/home').length, greaterThan(1));
  });

  testPhone('on an older page the sheet still offers "Cancel for weather", '
      'which opens the cancel sheet with Weather chosen', (t) async {
    final example0 = example('coach_weather_options')
      ..['stop_times'] = <Object>[]
      ..['before_start'] = {
        'line': "The lesson hasn't started. If weather stops it before then, cancel it for weather.",
        'button': 'Cancel for weather',
      };
    final app = await openWeatherSheet(
      t,
      optionsReply: (_) => jsonReply(200, example0),
    );
    expect(
      find.text(
        "The lesson hasn't started. If weather stops it before then, cancel it for weather.",
      ),
      findsOneWidget,
    );
    expect(
      find.text('Time played rounds up to the next 15 minutes.'),
      findsNothing,
    );
    expect(find.text('Weather stop at 9:20 am'), findsNothing);
    // Nothing was stopped: the title is the button that opened it.
    expect(find.text('When did weather stop play?'), findsNothing);
    expect(find.text('Weather cancellation'), findsWidgets);
    await t.tap(find.text('Cancel for weather'));
    await t.pumpAndSettle();
    expect(find.text('Why are you cancelling?'), findsOneWidget);
    expect(find.text('When did weather stop play?'), findsNothing);
    FontWeight? weight(String label) =>
        t.widget<Text>(find.text(label)).style?.fontWeight;
    expect(weight('Weather'), FontWeight.w600);
    expect(weight("I'm not able to make it"), FontWeight.w400);
    final q = app
        .requestsTo(
          'GET',
          '/api/v1/coach/lessons/$marcusId/cancellation_preview',
        )
        .single
        .queryParameters;
    expect(q, {'reason': 'weather', 'scope': 'this_lesson'});
  });

  testPhone('before the start, "Weather cancellation" goes straight to the '
      'cancel sheet with Weather chosen, once weather can cancel', (t) async {
    Future<TestApp> tapped({required bool offered}) async {
      final app = await pumpLesson(
        t,
        now: DateTime.utc(2026, 12, 12, 0, 30), // 8:30 am in Singapore
        change: (j) {
          marcus(j);
          if (!offered) {
            (j['cancel'] as Map)['reasons'] = {
              'this_lesson': ['student_asked', 'other'],
            };
          }
        },
      );
      await t.tap(find.text('Weather cancellation'));
      await t.pumpAndSettle();
      return app;
    }

    final app = await tapped(offered: true);
    expect(find.text('Why are you cancelling?'), findsOneWidget);
    expect(
      t.widget<Text>(find.text('Weather')).style?.fontWeight,
      FontWeight.w600,
    );
    const options = '/api/v1/coach/lessons/$marcusId/weather_options';
    expect(app.requestsTo('GET', options), isEmpty);

    // Too early: the sheet that says from when.
    await t.pumpWidget(const SizedBox());
    final early = await tapped(offered: false);
    expect(find.text('Why are you cancelling?'), findsNothing);
    expect(early.requestsTo('GET', options), isNotEmpty);
  });

  testPhone(
    'more than 2 hours before the start the sheet says when weather can '
    'cancel the lesson, with no button',
    (t) async {
      final example0 = example('coach_weather_options')
        ..['stop_times'] = <Object>[]
        ..['before_start'] = {
          'line':
              "The lesson hasn't started. You can cancel it for weather from 2 "
              'hours before it starts.',
          'button': null,
        };
      await openWeatherSheet(t, optionsReply: (_) => jsonReply(200, example0));
      expect(
        find.text(
          "The lesson hasn't started. You can cancel it for weather from 2 "
          'hours before it starts.',
        ),
        findsOneWidget,
      );
      expect(find.text('Cancel for weather'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.text('Go back'), findsOneWidget);
    },
  );

  testPhone('the snackbar names the parent when a parent pays', (t) async {
    final app = await pumpLesson(
      t,
      now: nineTwenty,
      change: (j) {
        marcus(j);
        (j['lesson'] as Map<String, dynamic>)
          ..['learner_name'] = 'Chloe'
          ..['payer_name'] = 'Lisa Moh';
      },
      weatherReportReply: reportedReply,
    );
    await t.tap(find.text('Weather stop'));
    await t.pumpAndSettle();
    await t.tap(find.text('9:20 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Weather stop at 9:20 am'));
    await t.pumpAndSettle();
    expect(find.text('Weather reported. Lisa is told.'), findsOneWidget);
    expect(
      app.requestsTo('POST', '/api/v1/coach/lessons/$marcusId/weather_report'),
      hasLength(1),
    );
  });

  testPhone('button disabled while sending', (t) async {
    final gate = Completer<void>();
    final app = await openWeatherSheet(t);
    await t.tap(find.text('9:20 am'));
    await t.pumpAndSettle();
    app.adapter.hold = gate.future;
    await t.tap(find.text('Weather stop at 9:20 am'));
    await t.pump();
    final button = find.widgetWithText(FilledButton, 'Weather stop at 9:20 am');
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    await t.tap(button, warnIfMissed: false);
    await t.pump();
    gate.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('POST', '/api/v1/coach/lessons/$marcusId/weather_report')
          .length,
      1,
    );
  });

  testPhone('a refusal shows the API message and reads the lesson again', (
    t,
  ) async {
    final app = await openWeatherSheet(
      t,
      reportReply: (_) => errorReply(409, 'not_reportable'),
    );
    await t.tap(find.text('9:20 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Weather stop at 9:20 am'));
    await t.pumpAndSettle();
    expect(find.text('test message for not_reportable'), findsOneWidget);
    expect(find.text('When did weather stop play?'), findsNothing);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$marcusId').length, 2);
  });

  testPhone("an answer the app can't read is said, and the sheet closes", (
    t,
  ) async {
    final app = await openWeatherSheet(
      t,
      reportReply: (_) => jsonReply(200, <String, Object?>{}),
    );
    await t.tap(find.text('9:20 am'));
    await t.pumpAndSettle();
    await t.tap(find.text('Weather stop at 9:20 am'));
    await t.pumpAndSettle();
    expect(find.text(unreadableAnswer), findsOneWidget);
    expect(find.text('When did weather stop play?'), findsNothing);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$marcusId').length, 2);
  });

  testPhone('a refused load says why, with no "Try again", and reads the '
      'lesson again', (t) async {
    final app = await openWeatherSheet(
      t,
      optionsReply: (_) => errorReply(409, 'not_reportable'),
    );
    expect(find.text('test message for not_reportable'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Go back'), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$marcusId').length, 2);
  });

  testPhone('a failed load says so, and "Try again" asks once more', (t) async {
    var calls = 0;
    final app = await openWeatherSheet(
      t,
      optionsReply: (_) {
        calls++;
        return calls == 1
            ? errorReply(500, 'server_error')
            : jsonReply(200, example('coach_weather_options'));
      },
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('9:20 am'), findsNothing);
    // No quiet retry behind the coach's back.
    expect(calls, 1);
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('9:20 am'), findsOneWidget);
    expect(
      app
          .requestsTo('GET', '/api/v1/coach/lessons/$marcusId/weather_options')
          .length,
      2,
    );
  });

  testPhone('a weather waiver posts the minutes from the lesson screen', (
    t,
  ) async {
    final app = await pumpLesson(
      t,
      change: (j) {
        marcus(j);
        j['actions'] = ['message', 'waive'];
        j['weather'] = {
          'stopped_at': '2026-12-12T09:20:00+08:00',
          'played_minutes': 30,
          'unplayed_minutes': 30,
          'line':
              'Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 '
              'min of credit back.',
          'waived_minutes': null,
          'waived_at': null,
          'waived_line': null,
          'waiver': weatherWaiver(),
        };
      },
      waiverReply: (o) {
        final minutes = (o.data as Map)['minutes'] as int;
        final body = example('coach_lesson');
        marcus(body);
        body['actions'] = ['message', 'waive'];
        body['weather'] = {
          'stopped_at': '2026-12-12T09:20:00+08:00',
          'played_minutes': 30,
          'unplayed_minutes': 30,
          'line':
              'Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 '
              'min of credit back.',
          'waived_minutes': minutes,
          'waived_at': '2026-12-12T09:40:00+08:00',
          'waived_line':
              'Waived Sat 12 Dec: Marcus gets $minutes min of credit back.',
          'waiver': weatherWaiver(current: minutes),
        };
        return jsonReply(200, body);
      },
    );
    expect(find.text('Make an exception for Marcus'), findsOneWidget);
    expect(find.text('Give credit back'), findsNothing);
    await t.tap(find.byTooltip('Give back less'));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Give back 25 min'));
    await t.pumpAndSettle();
    final post = app
        .requestsTo('POST', '/api/v1/coach/lessons/$marcusId/waiver')
        .single;
    expect(post.data, {'minutes': 25});
    expect(
      find.text('Waived Sat 12 Dec: Marcus gets 25 min of credit back.'),
      findsOneWidget,
    );
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Make an exception for Marcus'), findsNothing);
  });
}
