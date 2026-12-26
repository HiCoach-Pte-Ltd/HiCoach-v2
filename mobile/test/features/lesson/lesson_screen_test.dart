import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart'
    show BoxDecoration, DecoratedBox, Size, Text, TextDecoration, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/widgets/lesson_action_bar.dart';
import 'package:material_ui/material_ui.dart' show BottomSheet;

import '../../support/fake_api.dart';
import '../../support/word_split.dart';
import '../students/students_screen_test.dart' show loadAppFonts;
import 'lesson_support.dart';

/// A coach request on Chloe's lesson, for the Reschedule-sent and
/// Reschedule-accepted boards.
Map<String, dynamic> rescheduleJson(String status, {String by = 'coach'}) => {
  'id': 'r1',
  'requested_by': by,
  'new_starts_at': '2026-12-13T09:00:00+08:00',
  'new_ends_at': '2026-12-13T10:00:00+08:00',
  'scope': 'this_lesson',
  'until_on': null,
  'skipped_dates': <String>[],
  'status': status,
  'answered_at': status == 'waiting' ? null : '2026-12-12T08:40:00+08:00',
  'lines': status == 'waiting'
      ? [
          'This lesson only.',
          'The weekly lesson stays on Saturdays.',
          'Sat 12 Dec, 11:00 am stands until Lisa answers.',
          "If Lisa declines or doesn't answer in time, the lesson goes ahead "
              'as booked. If Lisa accepts, the reserved credit moves with it.',
        ]
      : ['This lesson only.', 'The weekly lesson stays on Saturdays.'],
};

void waiting(Map<String, dynamic> j, {String by = 'coach'}) {
  final r = rescheduleJson('waiting', by: by);
  j['reschedule'] = r;
  (j['lesson'] as Map)['reschedule'] = {
    'new_starts_at': r['new_starts_at'],
    'new_ends_at': r['new_ends_at'],
    'requested_by': by,
  };
}

/// The fill of the box that shows the new time.
Object? proposalFill(WidgetTester t) =>
    (t
                .widget<DecoratedBox>(
                  find.byKey(const ValueKey('reschedule-proposal')),
                )
                .decoration
            as BoxDecoration)
        .color;

/// The id of the lesson in docs/api/examples/coach_lesson.json.
const _chloeLesson = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';

void main() {
  testPhone('a waiting request with several times lists them all', (t) async {
    await pumpLesson(
      t,
      change: (j) {
        waiting(j);
        (j['reschedule'] as Map)['times'] = [
          {
            'starts_at': '2026-12-13T09:00:00+08:00',
            'ends_at': '2026-12-13T10:00:00+08:00',
            'label': 'Sun 13 Dec, 9:00 am',
          },
          {
            'starts_at': '2026-12-16T07:00:00+08:00',
            'ends_at': '2026-12-16T08:00:00+08:00',
            'label': 'Wed 16 Dec, 7:00 am',
          },
        ];
      },
    );
    expect(find.text('Times you offered'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^Times offered: .*, waiting for Lisa')),
      findsOneWidget,
    );
    expect(find.textContaining('Sun 13 Dec, 9:00 to 10:00 am'), findsWidgets);
    expect(find.textContaining('Wed 16 Dec, 7:00 to 8:00 am'), findsWidgets);
  });

  testPhone('a lesson link for a new student says "The student", not "New"', (
    t,
  ) async {
    await pumpLesson(
      t,
      change: (j) => (j['lesson'] as Map<String, dynamic>)
        ..['learner_name'] = 'New student'
        ..['payer_name'] = null,
    );
    expect(find.text('The student books the court'), findsOneWidget);
    expect(find.text('The student sees this'), findsOneWidget);
    expect(find.text('Note for the student'), findsOneWidget);
    expect(find.textContaining('New books'), findsNothing);
  });

  testPhone("last year's lesson says its year", (t) async {
    await pumpLesson(t, now: DateTime.utc(2027, 1, 1, 1));
    expect(find.text('Sat 12 Dec 2026, 11:00 am to 12:00 pm'), findsOneWidget);
  });

  testPhone('with no place agreed yet, the page says so and who books the '
      'court', (t) async {
    await pumpLesson(
      t,
      change: (j) {
        (j['lesson'] as Map)['location_name'] = null;
        j['court_booker'] = 'coach';
      },
    );
    expect(find.text('Not agreed yet'), findsOneWidget);
    expect(find.textContaining('You book the court'), findsOneWidget);
    expect(find.text('Open in Google Maps'), findsNothing);
    // The row is the way to set it.
    await t.tap(find.text('Not agreed yet'));
    await t.pumpAndSettle();
    expect(find.text('Change which lessons?'), findsOneWidget);
  });

  testPhone("Chloe's lesson, as the Lesson-details board", (t) async {
    await pumpLesson(t);
    for (final s in [
      "Chloe's backhand",
      'Sat 12 Dec, 11:00 am to 12:00 pm',
      'Chloe (Lisa Moh)',
      '9 this year',
      'Lisa books the court',
      "1 h of Lisa's credit reserved",
      'Only you see this',
      'Reschedule',
      'Message',
      'Weather cancellation',
      'Cancel',
      'Condo court, East Coast',
      "Unit #12-04, tell the guard it's the tennis coach",
      'Note for Lisa',
      'Lisa sees this',
      'Two-handed backhand today. Bring water.',
      "Lisa's note",
      'From Lisa',
      'Chloe has school team trials in January.',
      'Confirmed',
      'Every Sat',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  testPhone('no custom title shows "Tennis lesson"', (t) async {
    await pumpLesson(
      t,
      change: (j) {
        j['title'] = 'Tennis lesson';
        (j['notes'] as Map)['for_student'] = null;
      },
    );
    expect(find.text('Tennis lesson'), findsOneWidget);
    expect(find.text("Chloe's backhand"), findsNothing);
    expect(find.text('Note for Lisa'), findsNothing);
  });

  testPhone("notes from the previous lesson say so, with that lesson's day", (
    t,
  ) async {
    await pumpLesson(
      t,
      change: (j) {
        (j['notes'] as Map)['private_from'] = 'Sat 5 Dec';
        (j['notes'] as Map)['for_student_from'] = 'Sat 5 Dec';
      },
    );
    for (final s in [
      'Your previous note',
      'Sat 5 Dec · Only you see this',
      'Previous note for Lisa',
      'Sat 5 Dec · Lisa sees this',
      'Two-handed backhand today. Bring water.',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(find.text('Your private note'), findsNothing);
    expect(find.text('Note for Lisa'), findsNothing);
  });

  testPhone("a previous note the student's page leaves out says so", (t) async {
    await pumpLesson(
      t,
      change: (j) {
        (j['notes'] as Map)['for_student_from'] = 'Sat 5 Dec';
        (j['notes'] as Map)['for_student_hidden'] = true;
      },
    );
    expect(find.text("Sat 5 Dec · Lisa doesn't see this"), findsOneWidget);
    expect(find.text('Sat 5 Dec · Lisa sees this'), findsNothing);
  });

  testPhone("a child's lesson: the note typed in Edit details is for the "
      'parent, who sees it', (t) async {
    await pumpLesson(t);
    await t.ensureVisible(find.text('Edit details'));
    await t.tap(find.text('Edit details'));
    await t.pumpAndSettle();
    await t.tap(find.text('This lesson only'));
    await t.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Note for Lisa'),
      ),
      findsOneWidget,
    );
  });

  testPhone('only the actions the API allows are shown', (t) async {
    await pumpLesson(t, change: (j) => j['actions'] = ['message', 'cancel']);
    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Reschedule'), findsNothing);
    expect(find.text('Weather cancellation'), findsNothing);
  });

  testPhone('the weather button says what it does before and during', (
    t,
  ) async {
    // Chloe's lesson starts at 11:00 am; the clock is 8:45 am.
    await pumpLesson(t);
    expect(find.text('Weather cancellation'), findsOneWidget);
    expect(find.text('Weather stop'), findsNothing);
  });

  testPhone('once the lesson is under way the button says Weather stop', (
    t,
  ) async {
    await pumpLesson(t, now: DateTime.utc(2026, 12, 12, 3, 20));
    expect(find.text('Weather stop'), findsOneWidget);
    expect(find.text('Weather cancellation'), findsNothing);
  });

  testPhone('no action bar when the API allows none', (t) async {
    await pumpLesson(t, change: (j) => j['actions'] = <String>[]);
    expect(find.text('Message'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
  });

  // Message asks for the chat with whoever pays for the lesson. Here the API
  // has none to give, so the reason shows and Back returns to the lesson
  // (the chat itself is in test/features/chat).
  for (final label in ['Message']) {
    testPhone('$label asks for the chat of the lesson, and back returns', (
      t,
    ) async {
      final app = await pumpLesson(t);
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      final asked = app.requestsTo('POST', '/api/v1/coach/conversations');
      expect(asked.single.data, {
        'lesson_id': 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885',
      });
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(find.text("Chloe's backhand"), findsNothing);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text("Chloe's backhand"), findsOneWidget);
    });
  }

  testPhone('a coach request waiting shows "Request sent to Lisa"', (t) async {
    await pumpLesson(
      t,
      change: (j) {
        waiting(j);
        j['actions'] = ['message', 'cancel'];
      },
    );
    expect(find.text('Request sent to Lisa'), findsOneWidget);
    // The coach's own request waits for Lisa: nothing to answer here.
    expect(find.text('Accept new time'), findsNothing);
    expect(find.text('Reschedule requested'), findsOneWidget);
    expect(find.text('New time you asked for'), findsOneWidget);
    expect(find.text('Sun 13 Dec, 9:00 to 10:00 am'), findsOneWidget);
    expect(find.text('Booked time'), findsOneWidget);
    // The booked time shows twice: struck through above the new time, and
    // in its own row, because the lesson is still booked for it.
    expect(find.text('Sat 12 Dec, 11:00 am to 12:00 pm'), findsNWidgets(2));
    final struck = t.widget<Text>(
      find.byKey(const ValueKey('reschedule-booked')),
    );
    expect(struck.data, 'Sat 12 Dec, 11:00 am to 12:00 pm');
    expect(struck.style?.decoration, TextDecoration.lineThrough);
    // Waiting for Lisa, so nothing here is amber.
    expect(proposalFill(t), HiCoachColors.brand.emerald50);
    for (final line in rescheduleJson('waiting')['lines'] as List) {
      expect(find.textContaining(line as String), findsOneWidget);
    }
    expect(find.text('Reschedule'), findsNothing);
    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testPhone('skipping a lesson that costs a penalty point says so first', (
    t,
  ) async {
    await pumpLesson(t);
    await t.tap(find.text('Skip a week'));
    await t.pumpAndSettle();
    const line =
        'You get 1 penalty point for Sat 12 Dec, because the lesson is less '
        'than 24 hours away.';
    expect(find.text(line), findsNothing);
    await t.tap(find.text('Sat 19 Dec'));
    await t.pump();
    expect(find.text(line), findsNothing);
    await t.tap(find.text('Sat 12 Dec'));
    await t.pump();
    expect(find.text(line), findsOneWidget);
  });

  testPhone('a lesson in place of a skipped one says which', (t) async {
    const line = "Instead of Chloe's Sat 26 Dec lesson, which was skipped.";
    await pumpLesson(t, change: (j) => j['make_up_line'] = line);
    expect(find.text(line), findsOneWidget);
  });

  testPhone('a server from before the line was sent still opens the lesson', (
    t,
  ) async {
    await pumpLesson(t, change: (j) => j.remove('make_up_line'));
    expect(find.text('When'), findsOneWidget);
    expect(find.textContaining('Instead of'), findsNothing);
  });

  testPhone('accepted: Lisa accepted, and the lesson moved from its old time', (
    t,
  ) async {
    await pumpLesson(
      t,
      change: (j) {
        j['reschedule'] = rescheduleJson('accepted');
        j['original_starts_at'] = '2026-12-12T11:00:00+08:00';
        (j['lesson'] as Map)['starts_at'] = '2026-12-13T09:00:00+08:00';
        (j['lesson'] as Map)['ends_at'] = '2026-12-13T10:00:00+08:00';
      },
    );
    expect(
      find.text("Lisa accepted. Chloe's lesson has moved."),
      findsOneWidget,
    );
    expect(find.text('Sun 13 Dec, 9:00 to 10:00 am'), findsOneWidget);
    expect(find.text('Moved from Sat 12 Dec, 11:00 am'), findsOneWidget);
    expect(find.text('What changed'), findsOneWidget);
    expect(find.text('This lesson only.'), findsOneWidget);
    expect(find.text('The weekly lesson stays on Saturdays.'), findsOneWidget);
    expect(find.text('Reschedule requested'), findsNothing);
    expect(find.text('Confirmed'), findsOneWidget);
  });

  testPhone('a moved lesson that was cancelled since says only that', (
    t,
  ) async {
    await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      change: (j) => j['reschedule'] = rescheduleJson('accepted'),
    );
    expect(find.text('James cancelled at 8:30 am today'), findsOneWidget);
    expect(find.textContaining('has moved'), findsNothing);
    expect(find.text('What changed'), findsNothing);
  });

  testPhone('a request nobody answered in time expired, and says no cancel', (
    t,
  ) async {
    await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      change: (j) {
        (j['lesson'] as Map)
          ..['expired'] = true
          ..['late_cancellation'] = false;
        (j['cancellation'] as Map)
          ..['reason'] = 'no_answer_from_coach'
          ..['cancelled_by'] = null
          ..['cancelled_by_name'] = null;
      },
    );
    expect(find.text('Expired at 8:30 am today'), findsOneWidget);
    expect(find.text('Expired'), findsNWidgets(2));
    expect(find.text('Cancelled'), findsNothing);
  });

  testPhone("the child's other parent is named: who cancelled, who accepted", (
    t,
  ) async {
    await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      change: (j) => (j['cancellation'] as Map)['cancelled_by_name'] = 'Tom',
    );
    expect(find.text('Tom cancelled at 8:30 am today'), findsOneWidget);

    await pumpLesson(
      t,
      change: (j) =>
          j['reschedule'] = rescheduleJson('accepted')
            ..['answered_by_name'] = 'Tom',
    );
    expect(
      find.text("Tom accepted. Chloe's lesson has moved."),
      findsOneWidget,
    );
  });

  testPhone('the other parent asked for a new time: they are named, and told', (
    t,
  ) async {
    await pumpLesson(
      t,
      change: (j) {
        waiting(j, by: 'student');
        (j['reschedule'] as Map)
          ..['lines'] = ['This lesson only.']
          ..['requested_by_name'] = 'Tom';
      },
    );
    expect(find.text('New time Tom asked for'), findsOneWidget);
    expect(find.textContaining('If you decline, Tom is told'), findsOneWidget);
  });

  testPhone('the accepted banner is gone once the lesson has started', (
    t,
  ) async {
    await pumpLesson(
      t,
      change: (j) {
        j['reschedule'] = rescheduleJson('accepted');
        (j['lesson'] as Map)['starts_at'] = '2026-12-12T07:00:00+08:00';
        (j['lesson'] as Map)['ends_at'] = '2026-12-12T08:00:00+08:00';
      },
    );
    expect(find.textContaining('accepted.'), findsNothing);
    expect(find.text('What changed'), findsOneWidget);
  });

  testPhone('a student request waiting is not "Request sent"', (t) async {
    await pumpLesson(
      t,
      change: (j) {
        waiting(j, by: 'student');
        (j['reschedule'] as Map)['lines'] = ['This lesson only.'];
      },
    );
    expect(find.text('Request sent to Lisa'), findsNothing);
    expect(find.text('New time Lisa asked for'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^New time .*, waiting for your answer')),
      findsOneWidget,
    );
    // The coach has to answer: the box is amber, and the booked time is
    // struck through above the time Lisa asked for.
    expect(proposalFill(t), HiCoachColors.brand.amberSoft);
    expect(
      t
          .widget<Text>(find.byKey(const ValueKey('reschedule-booked')))
          .style
          ?.decoration,
      TextDecoration.lineThrough,
    );
  });

  group('answering a booking request on the lesson', () {
    Map<String, dynamic> booking({List<Object?>? times}) {
      final request =
          (example('coach_requests')['requests'] as List).firstWhere(
            (r) => (r as Map)['kind'] == 'booking',
          ) as Map<String, dynamic>;
      return {
        ...request,
        'id': _chloeLesson,
        'lesson': {
          ...request['lesson'] as Map<String, dynamic>,
          'id': _chloeLesson,
        },
        'times': times,
        'same_time': null,
        'also_requested_by': <String>[],
        'student_note': 'First lesson, please.',
      };
    }

    Map<String, dynamic> list(List<Object?> requests) => {
      ...example('coach_requests'),
      'requests': requests,
    };

    void asked(Map<String, dynamic> j) {
      (j['lesson'] as Map)['status'] = 'waiting_for_coach';
      j['actions'] = <String>[];
    }

    testPhone('Accept confirms it, and the page reads the lesson again', (
      t,
    ) async {
      var answered = false;
      final app = await pumpLesson(
        t,
        lessonReply: (_) {
          final body = example('coach_lesson');
          if (!answered) asked(body);
          return jsonReply(200, body);
        },
        requestsReply: (_) => jsonReply(200, list([booking()])),
        bookingReply: (_) {
          answered = true;
          return jsonReply(200, {
            ...list([]),
            'requests_waiting': 0,
            'declined_names': <String>[],
          });
        },
      );
      expect(find.text('Requested'), findsOneWidget);
      expect(find.text('First lesson, please.'), findsOneWidget);
      await t.tap(find.text('Accept'));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('POST', '/api/v1/coach/bookings/$_chloeLesson/accept'),
        hasLength(1),
      );
      expect(find.text('Lesson confirmed.'), findsOneWidget);
      expect(find.text('Requested'), findsNothing);
      expect(find.text('Accept'), findsNothing);
      expect(find.text('Reschedule'), findsOneWidget);
    });

    testPhone("says the student's note once: on the request while it waits, "
        'under Notes when the request is not shown', (t) async {
      void noted(Map<String, dynamic> j) {
        asked(j);
        (j['notes'] as Map)['from_student'] = 'First lesson, please.';
      }

      await pumpLesson(
        t,
        change: noted,
        requestsReply: (_) => jsonReply(200, list([booking()])),
      );
      expect(find.text('First lesson, please.'), findsOneWidget);

      await pumpLesson(
        t,
        change: noted,
        requestsReply: (_) => errorReply(500, 'server_error'),
      );
      expect(find.text('First lesson, please.'), findsOneWidget);
    });

    testPhone('Decline sends it', (t) async {
      final app = await pumpLesson(
        t,
        change: asked,
        requestsReply: (_) => jsonReply(200, list([booking()])),
        bookingReply: (_) => jsonReply(200, {
          ...list([]),
          'requests_waiting': 0,
          'declined_names': <String>[],
        }),
      );
      await t.tap(find.text('Decline'));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('POST', '/api/v1/coach/bookings/$_chloeLesson/decline'),
        hasLength(1),
      );
    });

    // Seen in a browser, 23 Dec 2026: the pop-up's list was read before the
    // booking came, so its lesson opened with nothing to answer it with.
    testPhone('a booking newer than the list the app holds can be answered '
        'as soon as its lesson opens', (t) async {
      var come = false;
      final app = await pumpLesson(
        t,
        lessonReply: (_) {
          final body = example('coach_lesson');
          if (come) asked(body);
          return jsonReply(200, body);
        },
        requestsReply: (_) => jsonReply(200, list([if (come) booking()])),
      );
      await holdRequests(t, app);
      expect(find.text('Accept'), findsNothing);

      come = true;
      app.container.read(routerProvider).go(Routes.home);
      await t.pumpAndSettle();
      app.container.read(routerProvider).push(Routes.lesson(_chloeLesson));
      await t.pumpAndSettle();
      expect(find.text('Requested'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);
    });

    testPhone("a list that can't be read has Try again", (t) async {
      var fail = true;
      await pumpLesson(
        t,
        change: asked,
        requestsReply: (_) => fail
            ? errorReply(500, 'server_error')
            : jsonReply(200, list([booking()])),
      );
      expect(find.text('Accept'), findsNothing);
      fail = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Accept'), findsOneWidget);
    });

    testPhone('a booked lesson has no answer buttons', (t) async {
      await pumpLesson(
        t,
        requestsReply: (_) => jsonReply(200, list([booking()])),
      );
      expect(find.text('Accept'), findsNothing);
    });
  });

  group("answering the student's reschedule request on the lesson", () {
    /// What the API answers: the Requests screen as it now stands.
    ResponseBody answered(RequestOptions o) => jsonReply(200, {
      ...example('coach_requests'),
      'requests_waiting': 2,
      'declined_names': <String>[],
    });

    void studentAsked(Map<String, dynamic> j) {
      waiting(j, by: 'student');
      (j['reschedule'] as Map)['lines'] = ['This lesson only.'];
    }

    Future<void> tapText(WidgetTester t, String text) async {
      await t.ensureVisible(find.text(text).last);
      await t.pumpAndSettle();
      await t.tap(find.text(text).last);
      await t.pumpAndSettle();
    }

    testWidgets('at 200% text Accept goes above Decline, both whole', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 3000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.runAsync(loadAppFonts);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      await pumpLesson(t, change: studentAsked);
      final accept = t.getRect(find.text('Accept new time'));
      final decline = t.getRect(find.text('Decline'));
      expect(accept.bottom, lessThan(decline.top));
      expect(splitWords(t), isEmpty);
    });

    testPhone('at normal size Decline sits beside Accept', (t) async {
      await pumpLesson(t, change: studentAsked);
      expect(
        t.getCenter(find.text('Decline')).dy,
        t.getCenter(find.text('Accept new time')).dy,
      );
    });

    testPhone('Accept moves the lesson and reloads it', (t) async {
      final app = await pumpLesson(
        t,
        change: studentAsked,
        answerReply: answered,
      );
      final loads = app
          .requestsTo('GET', '/api/v1/coach/lessons/$_chloeLesson')
          .length;
      await tapText(t, 'Accept new time');
      final sent = app.requestsTo(
        'POST',
        '/api/v1/coach/reschedule_requests/r1/accept',
      );
      expect(sent, hasLength(1));
      expect(sent.single.data, isNull);
      expect(find.text('Lesson moved.'), findsOneWidget);
      expect(
        app.requestsTo('GET', '/api/v1/coach/lessons/$_chloeLesson').length,
        greaterThan(loads),
      );
    });

    testPhone('two taps on Accept, or one on Decline after it, send one '
        'answer', (t) async {
      final app = await pumpLesson(
        t,
        change: studentAsked,
        answerReply: answered,
      );
      await t.ensureVisible(find.text('Decline'));
      await t.pumpAndSettle();
      final gate = Completer<void>();
      app.adapter.hold = gate.future;
      await t.tap(find.text('Accept new time'));
      await t.pump();
      await t.tap(find.text('Sending…'));
      await t.tap(find.text('Decline'));
      await t.pump();
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(app.adapter.requests.where((r) => r.method == 'POST').length, 1);
    });

    testPhone('Accept says who else was told the time is taken', (t) async {
      await pumpLesson(
        t,
        change: studentAsked,
        answerReply: (_) => jsonReply(200, {
          ...example('coach_requests'),
          'requests_waiting': 2,
          'declined_names': ['Priya Lim'],
        }),
      );
      await tapText(t, 'Accept new time');
      expect(
        find.text('Lesson moved. Priya Lim was told the time is taken.'),
        findsOneWidget,
      );
    });

    testPhone('"Lesson moved." waits until the page has the new time', (
      t,
    ) async {
      late final TestApp app;
      final read = Completer<void>();
      app = await pumpLesson(
        t,
        change: studentAsked,
        answerReply: (o) {
          app.adapter.hold = read.future;
          return answered(o);
        },
      );
      await t.ensureVisible(find.text('Accept new time'));
      await t.tap(find.text('Accept new time'));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Lesson moved.'), findsNothing);
      read.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(find.text('Lesson moved.'), findsOneWidget);
    });

    testPhone('Decline tells the student the lesson stays', (t) async {
      final app = await pumpLesson(
        t,
        change: studentAsked,
        answerReply: answered,
      );
      expect(
        find.text(
          'If you decline, Lisa is told and the lesson stays as booked.',
        ),
        findsOneWidget,
      );
      await tapText(t, 'Decline');
      expect(
        app.requestsTo('POST', '/api/v1/coach/reschedule_requests/r1/decline'),
        hasLength(1),
      );
      expect(
        find.text('Declined. Lisa is told the lesson stays as booked.'),
        findsOneWidget,
      );
    });

    testPhone('several times: Accept waits for a pick, then sends it', (
      t,
    ) async {
      final app = await pumpLesson(
        t,
        change: (j) {
          studentAsked(j);
          (j['reschedule'] as Map)['times'] = [
            {
              'starts_at': '2026-12-13T09:00:00+08:00',
              'ends_at': '2026-12-13T10:00:00+08:00',
              'label': 'Sun 13 Dec, 9:00 am',
            },
            {
              'starts_at': '2026-12-16T07:00:00+08:00',
              'ends_at': '2026-12-16T08:00:00+08:00',
              'label': 'Wed 16 Dec, 7:00 am',
            },
          ];
        },
        answerReply: answered,
      );
      expect(find.text('Pick the time that suits you.'), findsOneWidget);
      // Lisa's times, not Daniel's own, also for a screen reader.
      expect(find.text('Times Lisa offered'), findsOneWidget);
      expect(find.bySemanticsLabel('Times Lisa offered'), findsOneWidget);
      await tapText(t, 'Accept new time');
      expect(
        app.requestsTo('POST', '/api/v1/coach/reschedule_requests/r1/accept'),
        isEmpty,
      );
      await tapText(t, 'Wed 16 Dec, 7:00 am');
      await tapText(t, 'Accept new time');
      final sent = app
          .requestsTo('POST', '/api/v1/coach/reschedule_requests/r1/accept')
          .single;
      expect(sent.data, {'starts_at': '2026-12-16T07:00:00+08:00'});
    });

    testPhone('a refusal shows the API sentence', (t) async {
      await pumpLesson(
        t,
        change: studentAsked,
        answerReply: (o) => errorReply(409, 'too_late'),
      );
      await tapText(t, 'Accept new time');
      expect(find.text('test message for too_late'), findsOneWidget);
    });
  });

  testPhone('a late cancellation, as the Late-cancel-waive board', (t) async {
    await pumpLesson(t, example: 'coach_lesson_cancelled_late');
    expect(find.text('Tennis lesson'), findsOneWidget);
    expect(find.text('Cancelled late'), findsOneWidget);
    expect(find.text('James Wong'), findsOneWidget);
    expect(find.text('Sat 12 Dec, 4:00 to 5:00 pm'), findsOneWidget);
    expect(find.text('James cancelled at 8:30 am today'), findsOneWidget);
    expect(
      find.text('Inside your 24-hour cancellation window'),
      findsOneWidget,
    );
    expect(find.text("S\$80 charged to James's card"), findsOneWidget);
    // The API allows only waive: the picker is on the screen, not a button.
    expect(find.text('Give credit back'), findsNothing);
    expect(find.text('Make an exception for James'), findsOneWidget);
    // No buttons at all then, and no empty room where they would be.
    expect(find.byType(HcLessonActionBar), findsNothing);
  });

  testPhone('weather and a waiver show the lines the API sends', (t) async {
    await pumpLesson(
      t,
      change: (j) {
        j['weather'] = {
          'stopped_at': '2026-12-12T09:20:00+08:00',
          'played_minutes': 30,
          'unplayed_minutes': 30,
          'line':
              'Weather stopped play at 9:20 am: 30 min played. Chloe gets 30 '
              'min of credit back.',
          'waived_minutes': 15,
          'waived_at': '2026-12-12T09:40:00+08:00',
          'waived_line': 'Waived Sat 12 Dec: Chloe gets 45 min of credit back.',
          'waiver': null,
        };
        j['actions'] = ['message'];
      },
    );
    expect(
      find.textContaining('Weather stopped play at 9:20 am'),
      findsOneWidget,
    );
    expect(find.textContaining('Waived Sat 12 Dec'), findsOneWidget);
  });

  testPhone('the payment row says what is happening on the card', (t) async {
    await pumpLesson(
      t,
      change: (j) => j['payment'] = {
        'credit_minutes': 0,
        'card_cents': 8000,
        'line': "S\$80 on Lisa's card",
        'note': 'The card is held from Wed 16 Dec, 6 days before the lesson.',
      },
    );
    expect(find.text("S\$80 on Lisa's card"), findsOneWidget);
    expect(
      find.text('The card is held from Wed 16 Dec, 6 days before the lesson.'),
      findsOneWidget,
    );
  });

  testPhone('the payment row says the credit the payer has left', (t) async {
    await pumpLesson(
      t,
      change: (j) => (j['payment'] as Map)['credit_left'] =
          'Lisa has 2 h of tennis credit left, expires 30 Nov 2027',
    );
    expect(
      find.text('Lisa has 2 h of tennis credit left, expires 30 Nov 2027'),
      findsOneWidget,
    );
  });

  testPhone('the card note and the credit left share the line under it', (
    t,
  ) async {
    await pumpLesson(
      t,
      change: (j) => j['payment'] = {
        'credit_minutes': 30,
        'card_cents': 4000,
        'line': "30 min of credit reserved, S\$40 held on Lisa's card",
        'note': 'It is charged when the lesson ends.',
        'credit_left': 'Lisa has 1 h of tennis credit left, expires 1 Oct',
      },
    );
    expect(
      find.text(
        'It is charged when the lesson ends.\n'
        'Lisa has 1 h of tennis credit left, expires 1 Oct',
      ),
      findsOneWidget,
    );
  });

  testPhone('a payment from a backend without the note still shows', (t) async {
    await pumpLesson(
      t,
      change: (j) => (j['payment'] as Map)
        ..remove('note')
        ..remove('credit_left'),
    );
    expect(find.text("1 h of Lisa's credit reserved"), findsOneWidget);
  });

  testPhone('a lesson with a distance charge shows it in its own row', (
    t,
  ) async {
    await pumpLesson(
      t,
      change: (j) => j['surcharge'] = {
        'cents': 3000,
        'line': r'S$30 · 5 km or more from where your trips start',
        'note': "It isn't charged if the lesson is cancelled.",
      },
    );
    expect(find.text('Distance charge'), findsOneWidget);
    expect(
      find.text(r'S$30 · 5 km or more from where your trips start'),
      findsOneWidget,
    );
    expect(
      find.text("It isn't charged if the lesson is cancelled."),
      findsOneWidget,
    );
  });

  testPhone('a card that did not move from the old app asks for a reminder', (
    t,
  ) async {
    await pumpLesson(
      t,
      change: (j) => (j['lesson'] as Map)['card_missing'] = true,
    );
    expect(find.text('Card missing'), findsOneWidget);
    expect(
      find.text(
        'Remind Lisa Moh to add a card. Without one the lesson is cancelled.',
      ),
      findsOneWidget,
    );
  });

  testPhone('under a missing card it says what the backend says happens', (
    t,
  ) async {
    const line =
        'Remind Lisa Moh to add a card. The lesson goes ahead, '
        "and you're paid once the money arrives.";
    await pumpLesson(
      t,
      change: (j) {
        (j['lesson'] as Map)['card_missing'] = true;
        j['card_missing_line'] = line;
      },
    );
    expect(find.text(line), findsOneWidget);
    expect(find.textContaining('the lesson is cancelled.'), findsNothing);
  });

  testPhone('a lesson with its card shows no card missing row', (t) async {
    await pumpLesson(t);
    expect(find.text('Card missing'), findsNothing);
  });

  testPhone('a lesson without a place, notes or payment leaves them out', (
    t,
  ) async {
    await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      change: (j) => j['payment'] = null,
    );
    expect(find.text('Notes'), findsNothing);
    expect(find.text('Place'), findsNothing);
    expect(find.text('Price and payment'), findsNothing);
    expect(find.text('Distance charge'), findsNothing);
  });

  testPhone('tapping a lesson card on Schedule opens its details', (t) async {
    final app = lessonApp(example('coach_lesson'));
    await app.pump(t);
    await t.tap(find.text('Schedule'));
    await t.pumpAndSettle();
    await t.tap(find.text('Day'));
    await t.pumpAndSettle();
    await t.tap(find.text('Chloe (Lisa Moh)'));
    await t.pumpAndSettle();
    expect(find.text("Chloe's backhand"), findsOneWidget);
    expect(
      app
          .requestsTo(
            'GET',
            '/api/v1/coach/lessons/e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885',
          )
          .length,
      1,
    );
    // Back keeps the Day view the coach was on.
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Today · Sat 12 Dec'), findsOneWidget);
  });

  testPhone('tapping a lesson on Home opens its details', (t) async {
    final app = lessonApp(example('coach_lesson'));
    await app.pump(t);
    await t.tap(find.text('Chloe (Lisa Moh)'));
    await t.pumpAndSettle();
    expect(find.text("Chloe's backhand"), findsOneWidget);
  });

  testPhone('tapping a week row opens its details', (t) async {
    final app = lessonApp(example('coach_lesson'));
    await app.pump(t);
    await t.tap(find.text('Schedule'));
    await t.pumpAndSettle();
    await t.tap(find.text('Chloe (Lisa Moh)').first);
    await t.pumpAndSettle();
    expect(find.text("Chloe's backhand"), findsOneWidget);
  });

  testPhone('a booking request opens its lesson; a series request does not', (
    t,
  ) async {
    final list = example('coach_requests')['requests'] as List;
    Map<String, dynamic> first(String kind) =>
        (list.firstWhere((r) => (r as Map)['kind'] == kind)
                as Map<String, dynamic>)['lesson']
            as Map<String, dynamic>;
    final series = first('series');
    final booking = first('booking');
    final app = lessonApp(example('coach_lesson'));
    await app.pump(t);
    await t.tap(find.text('Schedule'));
    await t.pumpAndSettle();
    await t.tap(find.text('Requests').first);
    await t.pumpAndSettle();
    await t.tap(find.text(series['learner_name'] as String).first);
    await t.pumpAndSettle();
    expect(
      app.adapter.requests.where((r) => r.path.contains('/coach/lessons/')),
      isEmpty,
    );
    await t.tap(find.text(booking['learner_name'] as String).first);
    await t.pumpAndSettle();
    expect(
      app.requestsTo('GET', '/api/v1/coach/lessons/${booking['id']}').toList(),
      hasLength(1),
    );
  });

  testPhone('load error: "Couldn\'t load this lesson." and Try again', (
    t,
  ) async {
    var fail = true;
    final app = await pumpLesson(
      t,
      lessonReply: (o) => fail
          ? errorReply(500, 'server_error')
          : jsonReply(200, example('coach_lesson')),
    );
    expect(find.text("Couldn't load this lesson."), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    final before = app.adapter.requests.length;
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text("Chloe's backhand"), findsOneWidget);
    expect(app.adapter.requests.length, greaterThan(before));
  });

  testPhone('a lesson that is not found leads to the schedule', (t) async {
    await pumpLesson(t, lessonReply: (o) => errorReply(404, 'not_found'));
    expect(find.text('test message for not_found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await t.tap(find.text('Go to your schedule'));
    await t.pumpAndSettle();
    expect(find.text('test message for not_found'), findsNothing);
    expect(find.text('Schedule'), findsWidgets);
  });
}
