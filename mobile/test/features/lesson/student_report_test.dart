import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/api/api_error.dart' show unreadableAnswer;
import 'package:hi_coach/features/lesson/lesson_controller.dart';
import 'package:material_ui/material_ui.dart' show ValueKey;

import '../../support/fake_api.dart';
import '../schedule/schedule_support.dart' show scheduleApp;
import 'lesson_support.dart';

// Lisa reports weather on Chloe's lesson, or that Daniel didn't show up, and
// Daniel answers: in the alarm, on the Requests tab, and on the lesson itself.

const line =
    'Lisa reported that weather stopped play at 11:20 am: 30 min played. If '
    'you agree, Lisa gets 30 min of credit back.';
const answerBy = "Answer by 1:00 pm. If you don't, it is accepted.";

const noShowLine =
    "Lisa reported at 11:12 am that you didn't show up. If you agree, the "
    "lesson is cancelled and Lisa isn't charged. You get no penalty point.";
const noShowAnswerBy =
    "Answer by midnight. If you don't, the lesson is cancelled and you aren't "
    'paid.';

final alarm = find.byKey(const ValueKey('requests-alarm'));
final section = find.byKey(const ValueKey('student-report'));

Map<String, dynamic> lesson({bool waiting = true, bool noShow = false}) {
  final body = example('coach_lesson');
  if (waiting && noShow) {
    body['no_show'] = {
      'reported_at': '2026-12-12T11:12:00+08:00',
      'reported_by': 'Lisa Moh',
      'answer_by': '2026-12-13T00:00:00+08:00',
      'line': noShowLine,
      'answer_by_line': noShowAnswerBy,
    };
  } else if (waiting) {
    body['student_weather'] = {
      'stopped_at': '2026-12-12T11:20:00+08:00',
      'reported_by': 'Lisa Moh',
      'answer_by': '2026-12-12T13:00:00+08:00',
      'line': line,
      'answer_by_line': answerBy,
    };
  }
  return body;
}

String get lessonId => (example('coach_lesson')['lesson'] as Map)['id'];
String get lessonPath => '/api/v1/coach/lessons/$lessonId';

/// A coach with Lisa's report waiting, next to [others] other requests.
/// [answer] answers the two buttons. [noShow]: the report says Daniel didn't
/// show up, instead of weather.
TestApp weatherApp({
  bool noShow = false,
  bool alarm = false,
  int others = 0,
  ResponseBody Function(String verb)? answer,
}) {
  var waiting = true;
  return TestApp(
    token: 'tok',
    alarm: alarm,
    now: saturdayMorning,
    reply: (o) {
      if (o.method == 'POST' &&
          o.path.startsWith('$lessonPath/${noShow ? 'no_show' : 'weather'}_')) {
        // Refused, it was answered already.
        waiting = false;
        final custom = answer?.call(o.path.split('/').last);
        if (custom != null) return custom;
        return jsonReply(200, lesson(waiting: false));
      }
      return switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': userJson()}),
        '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
        '/api/v1/coach/schedule' => jsonReply(200, example('coach_schedule')),
        '/api/v1/coach/requests' => () {
          final body = example('coach_requests');
          body['requests'] = (body['requests'] as List).take(others).toList();
          body[noShow ? 'no_show_reports' : 'weather_reports'] = [
            if (waiting)
              {
                'id': 'report-1',
                'lesson': example('coach_lesson')['lesson'],
                'learner_photo_url': null,
                'line': noShow ? noShowLine : line,
                'answer_by': '2026-12-12T13:00:00+08:00',
                'answer_by_line': noShow ? noShowAnswerBy : answerBy,
              },
          ];
          return jsonReply(200, body);
        }(),
        final p when p == lessonPath => jsonReply(
          200,
          lesson(waiting: waiting, noShow: noShow),
        ),
        _ => errorReply(404, 'not_found'),
      };
    },
  );
}

const lostHoldLine =
    "Lisa's card can't be held for this lesson any more (S\$80). If you teach "
    "it, the card is tried again at the end, and you're paid once the money "
    "arrives. If you call it off, Lisa isn't charged and you get no penalty "
    'point.';
const lostHoldAnswerBy =
    "Answer by Sat 12 Dec, 11:00 am. If you don't, the lesson stays on.";

/// A coach whose lesson lost its card hold, waiting for his choice. [answer]
/// answers the two buttons; with [stays] the choice still waits after it.
TestApp lostHoldApp({
  bool alarm = false,
  ResponseBody Function()? answer,
  bool stays = false,
}) {
  var waiting = true;
  final entry = {
    'answer_by': '2026-12-12T11:00:00+08:00',
    'line': lostHoldLine,
    'answer_by_line': lostHoldAnswerBy,
  };
  return TestApp(
    token: 'tok',
    alarm: alarm,
    now: saturdayMorning,
    reply: (o) {
      if (o.method == 'POST' && o.path.startsWith('$lessonPath/lost_hold/')) {
        waiting = stays;
        return answer?.call() ?? jsonReply(200, lesson(waiting: false));
      }
      final count = waiting ? 1 : 0;
      return switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': userJson()}),
        '/api/v1/coach/home' => jsonReply(
          200,
          example('coach_home')..['requests_waiting'] = count,
        ),
        '/api/v1/coach/schedule' => jsonReply(
          200,
          example('coach_schedule')..['requests_waiting'] = count,
        ),
        '/api/v1/coach/requests' => jsonReply(
          200,
          example('coach_requests')
            ..['requests'] = <dynamic>[]
            ..['lost_holds'] = [
              if (waiting)
                {
                  'id': 'hold-1',
                  'lesson': example('coach_lesson')['lesson'],
                  'learner_photo_url': null,
                  ...entry,
                },
            ],
        ),
        final p when p == lessonPath => jsonReply(
          200,
          lesson(waiting: false)..['lost_hold'] = waiting ? entry : null,
        ),
        _ => errorReply(404, 'not_found'),
      };
    },
  );
}

void main() {
  testPhone('a weather report brings the alarm up, first, with Agree and '
      'Say no', (t) async {
    await weatherApp(alarm: true, others: 2).pump(t);
    Finder inAlarm(Finder f) => find.descendant(of: alarm, matching: f);
    expect(
      inAlarm(find.text('3 requests are waiting for your answer')),
      findsOneWidget,
    );
    expect(inAlarm(find.text(line)), findsOneWidget);
    expect(inAlarm(find.text(answerBy)), findsOneWidget);
    expect(inAlarm(find.text('Say no')), findsOneWidget);
    expect(
      t.getTopLeft(inAlarm(find.text(line))).dy,
      lessThan(t.getTopLeft(inAlarm(find.text('James Wu'))).dy),
    );
  });

  testPhone('agreeing in the alarm sends it once and closes the alarm', (
    t,
  ) async {
    final app = weatherApp(alarm: true);
    await app.pump(t);
    await t.tap(find.text('Agree'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '$lessonPath/weather_report/agree'),
      hasLength(1),
    );
    expect(alarm, findsNothing);
    expect(
      find.text('Weather recorded. Lisa Moh is told.'),
      findsAtLeastNWidgets(1),
    );
  });

  testPhone('saying no on the Requests tab leaves the other requests', (
    t,
  ) async {
    final app = weatherApp(others: 1);
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.scheduleRequests);
    await t.pumpAndSettle();
    await t.tap(find.text('Say no'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '$lessonPath/weather_report/decline'),
      hasLength(1),
    );
    expect(find.text(line), findsNothing);
    expect(find.text('James Wu'), findsOneWidget);
    expect(
      find.text('Lisa Moh is told you said no. The lesson stays as it is.'),
      findsOneWidget,
    );
  });

  testPhone('agreeing before the start says the lesson is cancelled', (
    t,
  ) async {
    final app = weatherApp(
      alarm: true,
      answer: (_) => jsonReply(200, example('coach_lesson_cancelled_late')),
    );
    await app.pump(t);
    await t.tap(find.text('Agree'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Lesson cancelled for the weather.'),
      findsAtLeastNWidgets(1),
    );
  });

  testPhone('a report answered already shows what the API says', (t) async {
    final app = weatherApp(
      alarm: true,
      answer: (_) => errorReply(409, 'not_waiting'),
    );
    await app.pump(t);
    await t.tap(find.text('Agree'));
    await t.pumpAndSettle();
    expect(find.text('test message for not_waiting'), findsAtLeastNWidgets(1));
    // It no longer waits, so it goes.
    expect(alarm, findsNothing);
  });

  testPhone("the lesson shows Lisa's report and takes the answer", (t) async {
    final app = weatherApp();
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.lesson(lessonId));
    await t.pumpAndSettle();
    expect(section, findsOneWidget);
    expect(find.text(line), findsOneWidget);
    expect(find.text(answerBy), findsOneWidget);
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(find.text('Agree'));
    await t.pump();
    // A second tap, or the other answer, sends nothing more.
    await t.tap(find.text('Sending…'));
    await t.tap(find.text('Say no'));
    await t.pump();
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '$lessonPath/weather_report/agree'),
      hasLength(1),
    );
    expect(
      app.requestsTo('POST', '$lessonPath/weather_report/decline'),
      isEmpty,
    );
    expect(section, findsNothing);
    expect(find.text('Weather recorded. Lisa Moh is told.'), findsOneWidget);
  });

  testPhone('a no-show report brings the alarm up, and "I was there" keeps '
      'the lesson', (t) async {
    final app = weatherApp(alarm: true, noShow: true);
    await app.pump(t);
    expect(find.text(noShowLine), findsOneWidget);
    expect(find.text(noShowAnswerBy), findsOneWidget);
    await t.tap(find.text('I was there'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '$lessonPath/no_show_report/decline'),
      hasLength(1),
    );
    expect(alarm, findsNothing);
    expect(
      find.text('Lisa Moh is told you were there. The lesson stays as it is.'),
      findsAtLeastNWidgets(1),
    );
  });

  testPhone('agreeing to a no-show on the lesson says nobody is charged, and '
      'the lesson says why it was cancelled', (t) async {
    final cancelled = example('coach_lesson_cancelled_late');
    (cancelled['cancellation'] as Map)
      ..['reason'] = 'coach_no_show'
      ..['cancelled_by'] = 'student'
      ..['reason_line'] = null
      ..['charged_line'] = null;
    var answered = false;
    final app = lessonApp(
      const {},
      lessonReply: (_) =>
          jsonReply(200, answered ? cancelled : lesson(noShow: true)),
      noShowReply: (_) {
        answered = true;
        return jsonReply(200, cancelled);
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.lesson(lessonId));
    await t.pumpAndSettle();
    expect(find.text('No-show report'), findsOneWidget);
    expect(find.text(noShowLine), findsOneWidget);
    await t.tap(find.text('Agree'));
    await t.pumpAndSettle();
    expect(section, findsNothing);
    expect(find.textContaining("is told, and isn't charged."), findsOneWidget);
    expect(
      find.textContaining("reported that you didn't show up"),
      findsOneWidget,
    );
    expect(find.text('You get no penalty point'), findsOneWidget);
  });

  testPhone('a lost card hold brings the alarm up, and "Teach it" keeps the '
      'lesson', (t) async {
    final app = lostHoldApp(alarm: true);
    await app.pump(t);
    expect(find.text(lostHoldLine), findsOneWidget);
    expect(find.text(lostHoldAnswerBy), findsOneWidget);
    await t.tap(find.text('Teach it'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$lessonPath/lost_hold/agree'), hasLength(1));
    expect(alarm, findsNothing);
    expect(
      find.text(
        "The lesson stays on. Lisa Moh's card is tried again when it ends.",
      ),
      findsAtLeastNWidgets(1),
    );
  });

  testPhone('"Call it off" on the lesson cancels it', (t) async {
    final app = lostHoldApp();
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.lesson(lessonId));
    await t.pumpAndSettle();
    expect(find.text('Payment not held'), findsOneWidget);
    expect(find.text(lostHoldLine), findsOneWidget);
    await t.tap(find.text('Call it off'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '$lessonPath/lost_hold/decline'),
      hasLength(1),
    );
    expect(
      find.text(
        "Lesson called off. Lisa Moh is told, and isn't charged. You get no "
        'penalty point.',
      ),
      findsOneWidget,
    );
    expect(section, findsNothing);
    expect(find.textContaining('Lesson called off.'), findsOneWidget);
  });

  group('a lost hold', () {
    /// Opens [page] with the lesson loaded too, and answers how often the
    /// lesson has been read again since.
    Future<int Function()> open(
      WidgetTester t,
      TestApp app,
      String page,
    ) async {
      await app.pump(t);
      app.container
        ..listen(lessonDetailsProvider(lessonId), (_, _) {})
        ..read(routerProvider).go(page);
      await t.pumpAndSettle();
      int reads() => app.requestsTo('GET', lessonPath).length;
      final before = reads();
      return () => reads() - before;
    }

    for (final (what, answer, said) in [
      (
        'refused',
        () => errorReply(409, 'not_waiting'),
        'test message for not_waiting',
      ),
      (
        "whose answer can't be read",
        () => jsonReply(200, <String, dynamic>{}),
        unreadableAnswer,
      ),
    ]) {
      for (final page in [Routes.lesson(lessonId), Routes.scheduleRequests]) {
        testPhone('"Teach it" $what on $page says so, reads again and can be '
            'pressed again', (t) async {
          final app = lostHoldApp(answer: answer, stays: true);
          final lessonReads = await open(t, app, page);
          final readAgain = await holdPages(t, app);
          await t.tap(find.text('Teach it'));
          await t.pumpAndSettle();
          expect(find.text(said), findsOneWidget);
          expect(readAgain(), contains('requests'));
          if (page != Routes.scheduleRequests || said != unreadableAnswer) {
            expect(readAgain(), containsAll(['home', 'schedule']));
            expect(lessonReads(), 1);
          }
          await t.tap(find.text('Teach it'));
          await t.pumpAndSettle();
          expect(
            app.requestsTo('POST', '$lessonPath/lost_hold/agree'),
            hasLength(2),
          );
        });
      }
    }

    testPhone('answered on Requests: Home, Schedule and the lesson are read '
        'again', (t) async {
      final app = lostHoldApp();
      final lessonReads = await open(t, app, Routes.scheduleRequests);
      final readAgain = await holdPages(t, app);
      await t.tap(find.text('Call it off'));
      await t.pumpAndSettle();
      expect(readAgain(), containsAll(['home', 'schedule']));
      expect(lessonReads(), 1);
    });

    testPhone('on Requests only one answer goes, and a screen reader never '
        'hears that the student sent it', (t) async {
      final app = lostHoldApp();
      await open(t, app, Routes.scheduleRequests);
      expect(
        find.bySemanticsLabel(RegExp('^Payment not held, Chloe')),
        findsOneWidget,
      );
      final gate = Completer<void>();
      app.adapter.hold = gate.future;
      await t.tap(find.text('Teach it'));
      await t.pump();
      await t.tap(find.text('Sending…'));
      await t.tap(find.text('Call it off'));
      await t.pump();
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(
        app.adapter.requests.where((o) => o.path.contains('/lost_hold/')),
        hasLength(1),
      );
    });
  });

  testPhone('a lesson with no report waiting has no section', (t) async {
    final app = lessonApp(example('coach_lesson'));
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.lesson(lessonId));
    await t.pumpAndSettle();
    expect(find.text('Weather cancellation'), findsOneWidget);
    expect(section, findsNothing);
  });

  testPhone('a backend from before reports still lists requests', (t) async {
    final app = scheduleApp(
      requests: example('coach_requests')
        ..remove('weather_reports')
        ..remove('no_show_reports')
        ..remove('lost_holds'),
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.scheduleRequests);
    await t.pumpAndSettle();
    expect(find.text('James Wu'), findsOneWidget);
  });
}
