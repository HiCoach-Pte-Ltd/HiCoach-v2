import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/lesson/cancel_sheet.dart';
import 'package:hi_coach/features/lesson/cancellation_preview.dart';
import 'package:hi_coach/features/lesson/lesson_details.dart';
import 'package:hi_coach/features/lesson/series_scope_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/find_words.dart';
import '../../support/slow_answer.dart';
import 'lesson_support.dart';

const priyaId = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';

/// Priya Lim's Sun 13 Dec lesson (the Cancel-reason-sheet board): the example
/// lesson made a one-off at Kallang.
void priya(Map<String, dynamic> j) {
  j['title'] = 'Tennis lesson';
  j['series'] = null;
  j['payment'] = null;
  j['actions'] = ['reschedule', 'message', 'report_weather', 'cancel'];
  // Close enough to its start for Weather to be offered.
  j['cancel'] = {
    'withdraw': false,
    'reasons': {
      'this_lesson': ['weather', 'student_asked', 'other'],
    },
  };
  (j['lesson'] as Map<String, dynamic>)
    ..['learner_name'] = 'Priya Lim'
    ..['payer_name'] = null
    ..['location_name'] = 'Kallang Tennis Centre'
    ..['starts_at'] = '2026-12-13T08:00:00+08:00'
    ..['ends_at'] = '2026-12-13T09:00:00+08:00'
    ..['series'] = null;
}

/// What the API answers once the lesson is cancelled by the coach.
ResponseBody cancelledReply(RequestOptions _) {
  final body = example('coach_lesson_cancelled_late');
  priya(body);
  body['actions'] = <String>[];
  body['cancel'] = null;
  (body['lesson'] as Map<String, dynamic>)
    ..['status'] = 'cancelled'
    ..['late_cancellation'] = false;
  body['cancellation'] = {
    'reason': 'coach',
    'note': null,
    'detail': 'unwell',
    'detail_label': 'Sick',
    'cancelled_at': '2026-12-12T08:45:00+08:00',
    'cancelled_by': 'coach',
    'reason_line': "Your reason: Sick. Priya isn't charged.",
    'inside_window': false,
    'window_hours': 24,
    'charged_line': null,
    'waived_minutes': null,
    'waived_at': null,
    'waived_line': null,
    'waiver': null,
  };
  return jsonReply(200, body);
}

/// The preview as the API words it for one reason.
ResponseBody previewByReason(RequestOptions o) {
  final body = example('coach_cancellation_preview');
  final reason = o.queryParameters['reason'];
  body['reason'] = reason;
  body['note_needed'] = false;
  if (o.queryParameters['scope'] == 'all_later') {
    body['starts_at'] = '2026-12-12T11:00:00+08:00';
    body['shown'] = '1797044400-9-0-0-0-0-1';
  }
  if (reason == 'weather') {
    body['outcome'] = [
      'Priya is charged S\$80 and gets 1 h of credit back with you.',
      'You get no penalty point.',
    ];
  }
  return jsonReply(200, body);
}

Future<TestApp> openCancelSheet(
  WidgetTester t, {
  ResponseBody Function(RequestOptions)? previewReply,
  ResponseBody Function(RequestOptions)? cancelReply,
  ResponseBody Function(RequestOptions)? lessonReply,
  void Function(Map<String, dynamic>)? change,
}) async {
  final app = await pumpLesson(
    t,
    change: (j) {
      priya(j);
      change?.call(j);
    },
    previewReply: previewReply ?? previewByReason,
    cancelReply: cancelReply ?? cancelledReply,
    lessonReply: lessonReply,
  );
  await t.tap(find.text('Cancel'));
  await t.pumpAndSettle();
  return app;
}

/// Picks "Sick" as why the coach can't make it.
Future<void> typeReason(WidgetTester t) async {
  await t.tap(find.text('Sick'));
  await t.pump();
}

OutlinedButton cancelButton(WidgetTester t, [String label = 'Cancel lesson']) =>
    t.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, label));

void main() {
  test('the cancellation preview example parses', () {
    parseExample(
      'coach_cancellation_preview',
      readExample('coach_cancellation_preview'),
    );
    final p = CancellationPreview.fromJson(
      example('coach_cancellation_preview'),
    );
    expect(p.reason, 'other');
    expect(p.noteNeeded, isFalse);
    expect(p.lessonsCount, 1);
    expect(p.outcome, hasLength(3));
  });

  testPhone('the Cancel-reason-sheet board for Priya', (t) async {
    final app = await openCancelSheet(t);
    for (final s in [
      'Why are you cancelling?',
      'Priya Lim · Sun 13 Dec, 8:00 am',
      'Weather',
      'The student asked to cancel',
      "I'm not able to make it",
      'Why? (optional)',
      'Sick',
      'Family emergency',
      'No longer able to make it',
      'Your student and HiCoach see this.',
      'What happens',
      "Priya isn't charged. The S\$80 hold on the card is released.",
      'You get 1 penalty point, because the lesson is less than 24 hours away.',
      "The lesson leaves your Google Calendar and Priya's.",
      'Cancel lesson',
      'Keep the lesson',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    // I'm not able to make it is chosen (semibold, never colour alone).
    FontWeight? weight(String label) =>
        t.widget<Text>(find.text(label)).style?.fontWeight;
    expect(weight("I'm not able to make it"), FontWeight.w600);
    expect(weight('Weather'), FontWeight.w400);
    final q = app
        .requestsTo(
          'GET',
          '/api/v1/coach/lessons/$priyaId/cancellation_preview',
        )
        .single
        .queryParameters;
    expect(q, {'reason': 'other', 'scope': 'this_lesson'});
  });

  testPhone('while it loads what happens, the sheet says so', (t) async {
    final app = await pumpLesson(
      t,
      change: priya,
      previewReply: previewByReason,
    );
    final answer = slow(app);
    await t.tap(find.text('Cancel'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('What happens'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    answer();
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading'), findsNothing);
  });

  testPhone("changing the reason fetches that reason's lines", (t) async {
    final app = await openCancelSheet(t);
    await t.tap(find.text('Weather').last);
    await t.pumpAndSettle();
    expect(
      find.text('Priya is charged S\$80 and gets 1 h of credit back with you.'),
      findsOneWidget,
    );
    expect(find.textContaining('penalty point, because'), findsNothing);
    final reasons = [
      for (final r in app.requestsTo(
        'GET',
        '/api/v1/coach/lessons/$priyaId/cancellation_preview',
      ))
        r.queryParameters['reason'],
    ];
    expect(reasons, ['other', 'weather']);
    await t.tap(find.text('The student asked to cancel'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/$priyaId/cancellation_preview',
          )
          .last
          .queryParameters['reason'],
      'student_asked',
    );
  });

  testPhone('why is optional; it changes with the reason and is posted', (
    t,
  ) async {
    final app = await openCancelSheet(t);
    expect(find.byType(TextField), findsNothing);
    expect(cancelButton(t).onPressed, isNotNull);
    expect(
      t.getSize(find.byKey(const ValueKey('cancel-detail-unwell'))).height,
      greaterThanOrEqualTo(44),
    );
    // A why can be picked, and tapped again to unpick it.
    await t.tap(find.text('Sick'));
    await t.pump();
    expect(
      t.widget<Text>(find.text('Sick')).style?.fontWeight,
      FontWeight.w600,
    );
    await t.tap(find.text('Sick'));
    await t.pump();
    expect(
      t.widget<Text>(find.text('Sick')).style?.fontWeight,
      FontWeight.w400,
    );
    // The student asked has the student's whys.
    await t.tap(find.text('The student asked to cancel'));
    await t.pumpAndSettle();
    expect(find.text('Sick'), findsNothing);
    await t.tap(find.text('Feeling unwell'));
    await t.pump();
    final requestsRead = await holdRequests(t, app);
    final before = requestsRead();
    await t.tap(find.text('Cancel lesson'));
    await t.pumpAndSettle();
    // A request to move this lesson is gone.
    expect(requestsRead(), before + 1);
    expect(
      app
          .requestsTo('POST', '/api/v1/coach/lessons/$priyaId/cancellation')
          .single
          .data,
      {
        'reason': 'student_asked',
        'scope': 'this_lesson',
        'detail': 'unwell',
        'shown': '1797120000-1-0-0-0-0-1-0-0',
      },
    );
  });

  testPhone(
    'what it does changed: the sheet stays, says so, and one more press '
    'cancels',
    (t) async {
      var changed = false;
      final app = await openCancelSheet(
        t,
        previewReply: (_) => jsonReply(200, {
          'reason': 'other',
          'scope': 'this_lesson',
          'starts_at': changed
              ? '2026-12-17T15:00:00+08:00'
              : '2026-12-13T08:00:00+08:00',
          'lessons_count': 1,
          'note_needed': false,
          'outcome': [changed ? 'The new outcome.' : 'The old outcome.'],
          'shown': changed ? 'new' : 'old',
        }),
        cancelReply: (o) {
          if (changed) return cancelledReply(o);
          changed = true;
          return errorReply(409, 'shown_changed');
        },
      );
      expect(find.text('The old outcome.'), findsOneWidget);
      await t.tap(find.text('Cancel lesson'));
      await t.pumpAndSettle();
      expect(find.text('test message for shown_changed'), findsOneWidget);
      expect(find.text('The new outcome.'), findsOneWidget);
      expect(find.words('Priya Lim · Thu 17 Dec, 3:00 pm'), findsOneWidget);
      await t.ensureVisible(find.text('Cancel lesson'));
      await t.tap(find.text('Cancel lesson'));
      await t.pumpAndSettle();
      expect(find.text('Why are you cancelling?'), findsNothing);
      expect(
        [
          for (final r in app.requestsTo(
            'POST',
            '/api/v1/coach/lessons/$priyaId/cancellation',
          ))
            (r.data as Map)['shown'],
        ],
        ['old', 'new'],
      );
    },
  );

  testPhone('weather has no why', (t) async {
    await openCancelSheet(t);
    await t.tap(find.text('Weather').last);
    await t.pumpAndSettle();
    expect(find.text('Why? (optional)'), findsNothing);
  });

  testPhone('only the reasons the API offers are shown', (t) async {
    await openCancelSheet(
      t,
      change: (j) => j['cancel'] = {
        'withdraw': false,
        'reasons': {
          'this_lesson': ['student_asked', 'other'],
        },
      },
    );
    expect(find.text('Weather'), findsNothing);
    expect(find.text('The student asked to cancel'), findsOneWidget);
    expect(find.text("I'm not able to make it"), findsOneWidget);
  });

  testPhone('a lesson link not accepted is taken back with no reason', (
    t,
  ) async {
    final app = await openCancelSheet(
      t,
      change: (j) {
        j['cancel'] = {
          'withdraw': true,
          'reasons': {'this_lesson': <String>[]},
        };
      },
      previewReply: (o) => jsonReply(200, {
        'reason': null,
        'scope': 'this_lesson',
        'lessons_count': 1,
        'note_needed': false,
        'outcome': ["Priya isn't charged. Nothing is taken from the card."],
      }),
    );
    for (final s in [
      'Cancel this lesson link?',
      "Priya hasn't accepted this lesson yet, so you can take it back.",
      "Priya isn't charged. Nothing is taken from the card.",
      'Cancel lesson link',
      'Keep the link',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    for (final s in ['Why are you cancelling?', 'Weather', 'Other']) {
      expect(find.text(s), findsNothing, reason: s);
    }
    expect(find.byType(TextField), findsNothing);
    expect(
      app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/$priyaId/cancellation_preview',
          )
          .single
          .queryParameters,
      {'scope': 'this_lesson'},
    );
    await t.tap(find.text('Cancel lesson link'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('POST', '/api/v1/coach/lessons/$priyaId/cancellation')
          .single
          .data,
      {'scope': 'this_lesson'},
    );
  });

  testPhone("a link for a child waits for the parent, who accepts it", (
    t,
  ) async {
    await openCancelSheet(
      t,
      change: (j) {
        (j['lesson'] as Map<String, dynamic>)
          ..['learner_name'] = 'Chloe'
          ..['payer_name'] = 'Lisa Moh';
        j['cancel'] = {
          'withdraw': true,
          'reasons': {'this_lesson': <String>[]},
        };
      },
    );
    expect(
      find.text(
        "Lisa hasn't accepted this lesson yet, so you can take it back.",
      ),
      findsOneWidget,
    );
  });

  testPhone('a link for a new student says "The student", not "New"', (
    t,
  ) async {
    await openCancelSheet(
      t,
      change: (j) {
        (j['lesson'] as Map<String, dynamic>)['learner_name'] = 'New student';
        j['cancel'] = {
          'withdraw': true,
          'reasons': {'this_lesson': <String>[]},
        };
      },
    );
    expect(
      find.text(
        "The student hasn't accepted this lesson yet, so you can take it back.",
      ),
      findsOneWidget,
    );
    expect(find.textContaining('New hasn'), findsNothing);
  });

  testPhone('Cancel lesson posts and the lesson shows Cancelled', (t) async {
    final app = await openCancelSheet(t);
    await typeReason(t);
    await t.tap(find.text('Cancel lesson'));
    await t.pumpAndSettle();
    final post = app
        .requestsTo('POST', '/api/v1/coach/lessons/$priyaId/cancellation')
        .single;
    expect(post.data, {
      'reason': 'other',
      'scope': 'this_lesson',
      'detail': 'unwell',
      'shown': '1797120000-1-0-0-0-0-1-0-0',
    });
    expect(find.text('Why are you cancelling?'), findsNothing);
    expect(find.text('Cancelled'), findsWidgets);
    expect(find.text('You cancelled at 8:45 am today'), findsOneWidget);
    expect(
      find.text("Your reason: Sick. Priya isn't charged."),
      findsOneWidget,
    );
    // Back on Home, it is read again.
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', '/api/v1/coach/home').length, greaterThan(1));
  });

  testPhone('Keep the lesson closes the sheet and posts nothing', (t) async {
    final app = await openCancelSheet(t);
    await t.tap(find.text('Keep the lesson'));
    await t.pumpAndSettle();
    expect(find.text('Why are you cancelling?'), findsNothing);
    expect(
      app.requestsTo('POST', '/api/v1/coach/lessons/$priyaId/cancellation'),
      isEmpty,
    );
  });

  testPhone('Cancel lesson is disabled while sending', (t) async {
    final gate = Completer<void>();
    final app = await openCancelSheet(t);
    await typeReason(t);
    app.adapter.hold = gate.future;
    await t.tap(find.text('Cancel lesson'));
    await t.pump();
    final button = find.widgetWithText(OutlinedButton, 'Cancel lesson');
    expect(t.widget<OutlinedButton>(button).onPressed, isNull);
    await t.tap(button, warnIfMissed: false);
    await t.pump();
    gate.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('POST', '/api/v1/coach/lessons/$priyaId/cancellation')
          .length,
      1,
    );
  });

  testPhone('a refusal shows the API message and reads the lesson again', (
    t,
  ) async {
    final app = await openCancelSheet(
      t,
      cancelReply: (_) => errorReply(409, 'not_cancellable'),
    );
    final readAgain = await holdPages(t, app);
    await typeReason(t);
    await t.tap(find.text('Cancel lesson'));
    await t.pumpAndSettle();
    expect(find.text('test message for not_cancellable'), findsOneWidget);
    // Cancelled already, say: it leaves Home and Schedule too.
    expect(readAgain(), containsAll(['home', 'schedule']));
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$priyaId').length, 2);
  });

  testPhone('a lesson of a series asks which lessons, then cancels all later', (
    t,
  ) async {
    final app = await pumpLesson(
      t,
      previewReply: previewByReason,
      cancelReply: cancelledReply,
    );
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(find.text('Cancel which lessons?'), findsOneWidget);
    expect(find.text('From this lesson until…'), findsNothing);
    await t.tap(find.text('This and all future lessons'));
    await t.pumpAndSettle();
    expect(find.text('Why are you cancelling?'), findsOneWidget);
    // Weather cancels one lesson, never a series.
    expect(find.text('Weather'), findsNothing);
    expect(
      app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/$priyaId/cancellation_preview',
          )
          .single
          .queryParameters['scope'],
      'all_later',
    );
    // The question and its buttons are about the weekly lesson, not one day.
    expect(find.textContaining('Chloe · from Sat 12 Dec'), findsOneWidget);
    expect(find.text('Keep the weekly lesson'), findsOneWidget);
    expect(find.text('Cancel lesson'), findsNothing);
    await typeReason(t);
    await t.tap(find.text('Cancel weekly lesson'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('POST', '/api/v1/coach/lessons/$priyaId/cancellation')
          .single
          .data,
      {
        'reason': 'other',
        'scope': 'all_later',
        'detail': 'unwell',
        'shown': '1797044400-9-0-0-0-0-1',
      },
    );
  });

  testPhone('a reason can be preselected, for Cancel for weather', (t) async {
    final app = await pumpLesson(
      t,
      change: priya,
      previewReply: previewByReason,
    );
    final context = t.element(find.text('Priya Lim').first);
    final details = LessonDetails.fromJson(
      (() {
        final j = example('coach_lesson');
        priya(j);
        return j;
      })(),
    );
    unawaited(
      showCancelSheet(
        context,
        details,
        SeriesScope.thisLesson,
        reason: 'weather',
      ),
    );
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/$priyaId/cancellation_preview',
          )
          .single
          .queryParameters['reason'],
      'weather',
    );
    expect(find.textContaining('Priya is charged'), findsOneWidget);
  });

  testPhone('a preview that failed shows Try again, which asks again', (
    t,
  ) async {
    var calls = 0;
    final app = await openCancelSheet(
      t,
      previewReply: (o) {
        calls++;
        return calls == 1 ? offline(o) : previewByReason(o);
      },
    );
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(
      t
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Cancel lesson'),
          )
          .onPressed,
      isNull,
    );
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Try again'), findsNothing);
    expect(
      find.text("Priya isn't charged. The S\$80 hold on the card is released."),
      findsOneWidget,
    );
    expect(
      app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/$priyaId/cancellation_preview',
          )
          .length,
      2,
    );
  });

  testPhone('no connection shows the app\'s own message and Try again', (
    t,
  ) async {
    await openCancelSheet(t, previewReply: offline);
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
  });

  testPhone('a refused preview shows the API message, with no Try again', (
    t,
  ) async {
    await openCancelSheet(
      t,
      previewReply: (_) => errorReply(409, 'not_cancellable'),
    );
    expect(find.text('test message for not_cancellable'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Keep the lesson'), findsNothing);
    await t.tap(find.text('Back to the lesson'));
    await t.pumpAndSettle();
    expect(find.text('Why are you cancelling?'), findsNothing);
  });
}
