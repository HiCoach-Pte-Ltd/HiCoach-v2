import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_api.dart';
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
          'The series stays on Saturdays.',
          'Sat 12 Dec, 11:00 am stands until Lisa answers.',
          "If Lisa declines or doesn't answer in time, the lesson goes ahead "
              'as booked. If Lisa accepts, the reserved credit moves with it.',
        ]
      : ['This lesson only.', 'The series stays on Saturdays.'],
};

void waiting(Map<String, dynamic> j, {String by = 'coach'}) {
  final r = rescheduleJson('waiting', by: by);
  j['reschedule'] = r;
  (j['lesson'] as Map)['reschedule'] = {
    'new_starts_at': r['new_starts_at'],
    'new_ends_at': r['new_ends_at'],
  };
}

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
    expect(find.text('TIMES YOU OFFERED'), findsOneWidget);
    expect(find.textContaining('Sun 13 Dec, 9:00 am'), findsWidgets);
    expect(find.textContaining('Wed 16 Dec, 7:00 am'), findsWidgets);
  });

  testPhone("Chloe's lesson, as the Lesson-details board", (t) async {
    await pumpLesson(t);
    for (final s in [
      "Chloe's backhand",
      'Sat 12 Dec, 11:00 am to 12:00 pm',
      'Chloe (Lisa Moh)',
      'Lisa books the court',
      "1 h of credit reserved from Lisa's package",
      'Only you see this',
      'Reschedule',
      'Message',
      'Report weather',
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
      'Lesson',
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

  testPhone('only the actions the API allows are shown', (t) async {
    await pumpLesson(t, change: (j) => j['actions'] = ['message', 'cancel']);
    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Reschedule'), findsNothing);
    expect(find.text('Report weather'), findsNothing);
  });

  testPhone('no action bar when the API allows none', (t) async {
    await pumpLesson(t, change: (j) => j['actions'] = <String>[]);
    expect(find.text('Message'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
  });

  // Message opens the placeholder until its journey is built. Reschedule is
  // Task 17, Cancel and Give credit back 19, Report weather 20.
  for (final label in ['Message']) {
    testPhone('$label opens the coming-later screen, and back returns', (
      t,
    ) async {
      await pumpLesson(t);
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(find.textContaining('coming in a later update'), findsOneWidget);
      expect(find.text("Chloe's backhand"), findsNothing);
      await t.binding.handlePopRoute();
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
    expect(find.text('Reschedule requested'), findsOneWidget);
    expect(find.text('NEW TIME YOU ASKED FOR'), findsOneWidget);
    expect(find.text('Sun 13 Dec, 9:00 am to 10:00 am'), findsOneWidget);
    expect(find.text('Booked time'), findsOneWidget);
    expect(find.text('Sat 12 Dec, 11:00 am to 12:00 pm'), findsOneWidget);
    for (final line in rescheduleJson('waiting')['lines'] as List) {
      expect(find.textContaining(line as String), findsOneWidget);
    }
    expect(find.text('Reschedule'), findsNothing);
    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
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
    expect(find.text('Sun 13 Dec, 9:00 am to 10:00 am'), findsOneWidget);
    expect(find.text('Moved from Sat 12 Dec, 11:00 am'), findsOneWidget);
    expect(find.text('WHAT CHANGED'), findsOneWidget);
    expect(find.text('This lesson only.'), findsOneWidget);
    expect(find.text('The series stays on Saturdays.'), findsOneWidget);
    expect(find.text('Reschedule requested'), findsNothing);
    expect(find.text('Confirmed'), findsOneWidget);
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
    expect(find.text('WHAT CHANGED'), findsOneWidget);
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
    expect(find.text('NEW TIME LISA ASKED FOR'), findsOneWidget);
  });

  testPhone('a late cancellation, as the Late-cancel-waive board', (t) async {
    await pumpLesson(t, example: 'coach_lesson_cancelled_late');
    expect(find.text('Tennis lesson'), findsOneWidget);
    expect(find.text('Cancelled late'), findsOneWidget);
    expect(find.text('James Wong'), findsOneWidget);
    expect(find.text('Sat 12 Dec, 4:00 pm to 5:00 pm'), findsOneWidget);
    expect(find.text('James cancelled at 8:30 am today'), findsOneWidget);
    expect(
      find.text('Inside your 24-hour cancellation window'),
      findsOneWidget,
    );
    expect(find.text("S\$80 charged to James's card"), findsOneWidget);
    // The API allows only waive: the picker is on the screen, not a button.
    expect(find.text('Give credit back'), findsNothing);
    expect(find.text('Make an exception for James'), findsOneWidget);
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

  testPhone('a lesson without a place, notes or payment leaves them out', (
    t,
  ) async {
    await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      change: (j) => j['payment'] = null,
    );
    expect(find.text('NOTES'), findsNothing);
    expect(find.text('Place'), findsNothing);
    expect(find.text('Price and payment'), findsNothing);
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
    expect(find.text('TODAY · SAT 12 DEC'), findsOneWidget);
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

  testPhone('a lesson that is not found shows the error and goes back', (
    t,
  ) async {
    await pumpLesson(t, lessonReply: (o) => errorReply(404, 'not_found'));
    expect(find.text("Couldn't load this lesson."), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't load this lesson."), findsNothing);
  });
}
