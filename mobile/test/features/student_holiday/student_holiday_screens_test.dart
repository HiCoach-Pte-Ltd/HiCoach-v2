import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:hi_coach/features/student_holiday/student_holiday_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/slow_answer.dart' show goTo;
import '../students/students_screen_test.dart' show loadAppFonts;
import '../holiday/holiday_support.dart';
import '../lesson/lesson_support.dart' show holdPages, pumpLesson;
import '../../support/small_large.dart';

// A coach's holiday for one student (spec, "A coach's holiday for one
// student", Joshua, 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa tells Daniel
// that her daughter Chloe is away.

const chloe = {
  'learner_id': 'L1',
  'payer_id': 'P1',
  'name': 'Lisa Moh',
  'learner_name': 'Chloe',
  'line': 'Parent of Chloe',
  'for_child': true,
  'learner_age': null,
};

const setHoliday = {
  'id': 'H1',
  'learner_id': 'L1',
  'learner_name': 'Chloe',
  'starts_on': '2026-12-19',
  'ends_on': '2027-01-09',
  'dates': 'Sat 19 Dec – Sat 9 Jan',
  'first_day_stays': false,
};

Map<String, dynamic> preview() => {
  'learner_id': 'L1',
  'learner_name': 'Chloe',
  'shown': 'as set',
  'starts_on': '2026-12-19',
  'ends_on': '2026-12-20',
  'title': "Chloe's holiday, Sat 19 – Sun 20 Dec",
  'intro':
      "Chloe's lessons with you in these dates are cancelled, and no weekly "
      "lessons are made in them. Lessons with other coaches don't change.",
  'warning': null,
  'lines': [
    {
      'title': 'Sat 19 Dec, 11:00 am',
      'detail':
          "Cancelled. It's inside your cancellation window, so Lisa is "
          'charged.',
      'charged': true,
    },
  ],
  'nothing_line': null,
  'resume_lines': ["Chloe's weekly lesson starts again on Sat 26 Dec."],
  'waive': {
    'label': 'Waive the late charges',
    'detail':
        'Lisa is still charged and gets each lesson back as credit with you.',
  },
  'told_line': 'Lisa is told.',
  'button': 'Set holiday',
};

Map<String, dynamic> removePreview() => {
  'id': 'H1',
  'title': "Remove Chloe's holiday?",
  'intro_lines': ['Sat 19 Dec – Sat 9 Jan.'],
  'warning': null,
  'lines': [
    {'title': 'Sat 19 Dec, 11:00 am', 'detail': 'Back on.', 'charged': false},
  ],
  'rejoin_lines': <String>[],
  'nothing_line': null,
  'resume_lines': <String>[],
  'waive': null,
  'told_line': 'Lisa is told.',
  'shown': 'as removed',
  'button': 'Remove holiday',
  'keep_label': 'Keep the holiday as it is',
  'starts_on': null,
  'ends_on': null,
};

TestApp studentHolidayApp({
  List<Map<String, Object?>> holidays = const [],
  ResponseBody Function(RequestOptions)? previewReply,
  bool Function(RequestOptions)? fails,
  ResponseBody? Function(RequestOptions)? other,
}) => TestApp(
  token: 'tok',
  now: saturdayMorning,
  reply: (o) =>
      other?.call(o) ??
      switch ((o.method, o.path)) {
        _ when fails?.call(o) ?? false => errorReply(500, 'server_error'),
        ('GET', '/api/v1/coach/holidays') => jsonReply(200, {'holidays': []}),
        ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson()}),
        ('GET', '/api/v1/coach/home') => jsonReply(200, example('coach_home')),
        ('GET', '/api/v1/coach/schedule') => jsonReply(200, scheduleWith()),
        ('GET', '/api/v1/coach/requests') => jsonReply(
          200,
          example('coach_requests'),
        ),
        ('GET', '/api/v1/coach/students') => jsonReply(200, {
          'students': [chloe],
        }),
        ('GET', '/api/v1/coach/student_holidays') => jsonReply(200, {
          'holidays': holidays,
        }),
        ('GET', '/api/v1/coach/student_holidays/preview') =>
          previewReply != null ? previewReply(o) : jsonReply(200, preview()),
        ('POST', '/api/v1/coach/student_holidays') => jsonReply(201, {
          'holiday': setHoliday,
          'notice': "Chloe's holiday, Sat 19 – Sun 20 Dec, is set. Lisa has been told.",
        }),
        ('GET', '/api/v1/coach/student_holidays/H1/change_preview') =>
          jsonReply(200, {
            ...removePreview(),
            'seen_starts_on': '2026-12-19',
            'seen_ends_on': '2027-01-09',
          }),
        ('DELETE', '/api/v1/coach/student_holidays/H1') => jsonReply(200, {
          'holiday': null,
          'notice':
              'The holiday is removed. 1 lesson is back on. Lisa has been '
              'told.',
        }),
        _ => errorReply(404, 'not_found'),
      },
);

/// Schedule, Week view, "Set a holiday": who is away.
Future<TestApp> openWho(WidgetTester t, TestApp app) async {
  await openSchedule(t, app);
  await t.tap(find.text('Week'));
  await t.pumpAndSettle();
  await t.ensureVisible(find.text('Set a holiday'));
  await t.tap(find.text('Set a holiday'));
  await t.pumpAndSettle();
  return app;
}

void main() {
  testPhone('a coach with no students yet is told when they show', (t) async {
    await openWho(
      t,
      studentHolidayApp(
        other: (o) => o.path == '/api/v1/coach/students'
            ? jsonReply(200, {'students': <Object>[]})
            : null,
      ),
    );
    expect(
      find.widgetWithText(
        HcEmptyStateCard,
        'They show here once they book with you.',
      ),
      findsOneWidget,
    );
  });

  testPhone("students are listed by their own name, two with one name say when "
      'their last lesson was, and a list cut short says so', (t) async {
    Map<String, Object?> self(String id, String name, String? line) => {
      ...chloe,
      'learner_id': id,
      'payer_id': id,
      'name': name,
      'learner_name': name,
      'line': line,
      'for_child': false,
    };
    await openWho(
      t,
      studentHolidayApp(
        other: (o) => o.path == '/api/v1/coach/students'
            ? jsonReply(200, {
                'students': [
                  self('w1', 'Goh Jun Jie', 'Last lesson Tue 8 Dec'),
                  self('w2', 'Goh Jun Jie', 'No lessons yet'),
                  chloe,
                ],
                'more': true,
              })
            : null,
      ),
    );
    // Chloe is Lisa's, so the API lists Chloe after Goh Jun Jie.
    expect(
      t.getTopLeft(find.text('Chloe')).dy,
      lessThan(t.getTopLeft(find.text('Goh Jun Jie').first).dy),
    );
    expect(find.text('Booked by Lisa Moh'), findsOneWidget);
    expect(find.text('Last lesson Tue 8 Dec'), findsOneWidget);
    expect(find.text('No lessons yet'), findsOneWidget);
    expect(
      find.text('Showing 3 people. Search by name to find the rest.'),
      findsOneWidget,
    );
  });

  testPhone('lists that fail to load say so with Try again at once', (t) async {
    var down = true;
    final app = studentHolidayApp(
      fails: (o) =>
          down &&
          const {
            '/api/v1/coach/students',
            '/api/v1/coach/holidays',
            '/api/v1/coach/student_holidays',
          }.contains(o.path),
    );
    await openWho(t, app);
    // One for the coach's own holidays, one for the students, one for the
    // holidays already set.
    expect(find.text("Couldn't load your holidays."), findsOneWidget);
    expect(find.text('Try again'), findsNWidgets(3));
    // Asked once: tried again on its own, it showed a spinner for 40 seconds.
    expect(app.requestsTo('GET', '/api/v1/coach/students'), hasLength(1));
    app.container.read(routerProvider).push(Routes.holidays);
    await t.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/holidays'), hasLength(1));
    down = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Try again'), findsNothing);
  });

  testPhone("Try again brings the coach's own holidays back", (t) async {
    var down = true;
    final app = studentHolidayApp(
      fails: (o) => down && o.path == '/api/v1/coach/holidays',
    );
    await openWho(t, app);
    expect(find.text("Couldn't load your holidays."), findsOneWidget);
    down = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't load your holidays."), findsNothing);
    expect(app.requestsTo('GET', '/api/v1/coach/holidays'), hasLength(2));
  });

  testPhone('Daniel sets Chloe a holiday and waives the late charge', (
    t,
  ) async {
    final app = await openWho(t, studentHolidayApp());
    final readAgain = await holdPages(t, app);
    expect(find.text('Who is away?'), findsOneWidget);
    expect(find.text('Booked by Lisa Moh'), findsOneWidget);

    await t.tap(find.text('Chloe'));
    await t.pumpAndSettle();
    expect(find.text("Chloe's holiday"), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    await pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();

    final asked = app
        .requestsTo('GET', '/api/v1/coach/student_holidays/preview')
        .single;
    expect(asked.queryParameters, {
      'learner_id': 'L1',
      'starts_on': '2026-12-19',
      'ends_on': '2026-12-20',
    });
    for (final s in [
      "Chloe's holiday, Sat 19 – Sun 20 Dec",
      'Sat 19 Dec, 11:00 am',
      "Cancelled. It's inside your cancellation window, so Lisa is charged.",
      "Chloe's weekly lesson starts again on Sat 26 Dec.",
      'Waive the late charges',
      'Lisa is told.',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }

    await t.tap(find.text('Waive the late charges'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Set holiday'));
    await t.pumpAndSettle();
    final sent = app
        .requestsTo('POST', '/api/v1/coach/student_holidays')
        .single;
    expect(sent.data, {
      'learner_id': 'L1',
      'starts_on': '2026-12-19',
      'ends_on': '2026-12-20',
      'waive': true,
      'shown': 'as set',
    });
    // The cancelled lessons leave them.
    expect(readAgain(), containsAll(['home', 'schedule']));
    expect(find.text('Holiday set'), findsOneWidget);
    expect(
      find.text(
        "Chloe's holiday, Sat 19 – Sun 20 Dec, is set. Lisa has been told.",
      ),
      findsOneWidget,
    );

    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.text('Set a holiday'), findsOneWidget, reason: 'Week view');
    expect(find.text('Who is away?'), findsNothing);
  });

  testPhone("the browser's Back from a student's holiday that is set goes to "
      'Schedule', (t) async {
    final app = await openWho(t, studentHolidayApp());
    await t.tap(find.text('Chloe'));
    await t.pumpAndSettle();
    await pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    final told = browserHistory(t);
    await t.tap(find.widgetWithText(OutlinedButton, 'Set holiday'));
    await t.pumpAndSettle();
    expect(told.single.$2, isTrue, reason: "takes the form's place");
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(find.text('Set a holiday'), findsOneWidget, reason: 'Week view');
    expect(
      app.requestsTo('POST', '/api/v1/coach/student_holidays'),
      hasLength(1),
    );
  });

  testPhone('"Me" is the coach\'s own holiday', (t) async {
    await openWho(t, studentHolidayApp());
    await t.tap(find.text('Me'));
    await t.pumpAndSettle();
    expect(find.text('Tap your first day away, then your last.'), findsOne);
  });

  testPhone('a refused review says why', (t) async {
    await openWho(
      t,
      studentHolidayApp(
        previewReply: (_) => jsonReply(409, {
          'error': {
            'code': 'holiday_overlaps',
            'message': 'Chloe already has a holiday in those dates.',
          },
        }),
      ),
    );
    await t.tap(find.text('Chloe'));
    await t.pumpAndSettle();
    await pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(
      find.text('Chloe already has a holiday in those dates.'),
      findsOneWidget,
    );
    expect(find.text('Set holiday'), findsNothing);
  });

  testPhone("a slow answer about Chloe's holiday isn't shown for Ben's", (
    t,
  ) async {
    final app = await openWho(
      t,
      studentHolidayApp(
        holidays: [
          setHoliday,
          {
            ...setHoliday,
            'id': 'H2',
            'learner_id': 'L2',
            'learner_name': 'Ben',
          },
        ],
        other: (o) =>
            o.path == '/api/v1/coach/student_holidays/H2/change_preview'
            ? jsonReply(200, {
                ...removePreview(),
                'title': "Remove Ben's holiday?",
              })
            : null,
      ),
    );
    Future<void> tap(Finder what) async {
      await t.ensureVisible(what);
      await t.pump();
      await t.tap(what);
      // Not until all is still: the page waits for its answer.
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    final rows = find.text('Sat 19 Dec – Sat 9 Jan');
    final chloes = Completer<void>(), bens = Completer<void>();
    app.adapter.hold = chloes.future;
    await tap(rows.first);
    await tap(find.text('Remove holiday'));
    await tap(find.byTooltip('Back').last);
    app.adapter.hold = bens.future;
    await tap(rows.last);
    await tap(find.text('Remove holiday'));
    chloes.complete();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text("Remove Chloe's holiday?"), findsNothing);
    bens.complete();
    await t.pumpAndSettle();
    expect(find.text("Remove Ben's holiday?"), findsOneWidget);
  });

  testPhone('the same dates sent again with the late charges waived, while the '
      'first is on its way: both are sent', (t) async {
    const path = '/api/v1/coach/student_holidays';
    final app = await openWho(
      t,
      studentHolidayApp(
        other: (o) => (o.method, o.path) == ('POST', path)
            ? jsonReply(201, {'notice': 'Holiday set.'})
            : null,
      ),
    );
    final controller = app.container.read(studentHolidayProvider.notifier)
      ..start(learnerId: 'L1', learnerName: 'Chloe')
      ..pick(DateTime(2026, 12, 19))
      ..pick(DateTime(2027, 1, 9));
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    final first = controller.submit();
    final pressedTwice = controller.submit();
    controller.setWaive(true);
    final waived = controller.submit();
    await t.pump(const Duration(milliseconds: 100));
    gate.complete();
    await t.pumpAndSettle();
    await Future.wait([first, pressedTwice, waived]);
    expect(app.requestsTo('POST', path).map((r) => (r.data as Map)['waive']), [
      false,
      true,
    ]);
  });

  testPhone('two holidays sent one after the other: each is sent, and each has '
      'its own answer', (t) async {
    const path = '/api/v1/coach/student_holidays';
    final app = await openWho(
      t,
      studentHolidayApp(
        holidays: [
          setHoliday,
          {
            ...setHoliday,
            'id': 'H2',
            'learner_id': 'L2',
            'learner_name': 'Ben',
          },
        ],
        other: (o) => switch ((o.method, o.path)) {
          ('GET', '$path/H2/change_preview') => jsonReply(200, {
            ...removePreview(),
            'title': "Remove Ben's holiday?",
          }),
          ('DELETE', '$path/H1') => jsonReply(200, {
            'notice': "Chloe's holiday is removed.",
          }),
          ('DELETE', '$path/H2') => jsonReply(200, {
            'notice': "Ben's holiday is removed.",
          }),
          _ => null,
        },
      ),
    );
    final button = find.widgetWithText(FilledButton, 'Remove holiday');
    Future<void> openRemove(int which) async {
      final row = find.text('Sat 19 Dec – Sat 9 Jan').at(which);
      await t.ensureVisible(row);
      await t.pumpAndSettle();
      await t.tap(row);
      await t.pumpAndSettle();
      await t.tap(find.text('Remove holiday'));
      await t.pumpAndSettle();
    }

    await openRemove(0);
    final chloes = Completer<void>(), bens = Completer<void>();
    app.adapter.hold = chloes.future;
    await t.tap(button);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    app.adapter.hold = null;
    // A notice, say, takes the coach elsewhere, and they come back.
    await goTo(t, app, Routes.home);
    await goTo(t, app, Routes.holidayWho);
    await t.pumpAndSettle();
    await openRemove(1);
    app.adapter.hold = bens.future;
    await t.tap(button);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(app.requestsTo('DELETE', '$path/H2'), hasLength(1));
    app.adapter.hold = null;
    chloes.complete();
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    // Told over Ben's page, which waits for its own answer.
    expect(find.text("Chloe's holiday is removed."), findsOneWidget);
    expect(find.text("Remove Ben's holiday?"), findsOneWidget);
    expect(find.text('Holiday removed'), findsNothing);
    bens.complete();
    await t.pumpAndSettle();
    expect(find.text('Holiday removed'), findsOneWidget);
    expect(find.text("Ben's holiday is removed."), findsOneWidget);
  });

  for (final (who, signsIn, refused) in [
    ('nobody signed in', false, false),
    ('the next coach', true, false),
    ('the next coach, refused', true, true),
  ]) {
    testPhone('answered after signing out, it says nothing to $who', (t) async {
      const path = '/api/v1/coach/student_holidays/H1';
      final app = await openWho(
        t,
        studentHolidayApp(
          holidays: [setHoliday],
          other: (o) => switch ((o.method, o.path)) {
            ('POST', '/api/v1/sessions') => jsonReply(201, {
              'token': 'theirs',
              'user': {...userJson(), 'id': 'u2', 'name': 'Ben Ong'},
            }),
            ('DELETE', path) when refused => errorReply(409, 'shown_changed'),
            _ => null,
          },
        ),
      );
      final row = find.text('Sat 19 Dec – Sat 9 Jan');
      await t.ensureVisible(row);
      await t.tap(row);
      await t.pumpAndSettle();
      await t.tap(find.text('Remove holiday'));
      await t.pumpAndSettle();
      final gate = Completer<void>();
      app.adapter.hold = gate.future;
      await t.tap(find.widgetWithText(FilledButton, 'Remove holiday'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(app.requestsTo('DELETE', path), hasLength(1));
      app.adapter.hold = null;
      final session = app.container.read(sessionControllerProvider.notifier);
      unawaited(session.signOut());
      await t.pumpAndSettle();
      if (signsIn) {
        unawaited(session.signInWithEmail('ben@example.sg', 'a password'));
        await t.pumpAndSettle();
      }
      final router = app.container.read(routerProvider);
      final page = router.state.uri;
      gate.complete();
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Holiday set'), findsNothing);
      expect(router.state.uri, page);
    });
  }

  testPhone('a holiday Daniel set can be removed', (t) async {
    await t.runAsync(loadAppFonts);
    final app = await openWho(t, studentHolidayApp(holidays: [setHoliday]));
    expect(find.text('Holidays you set for students'), findsOneWidget);
    await t.ensureVisible(find.text('Sat 19 Dec – Sat 9 Jan'));
    await t.tap(find.text('Sat 19 Dec – Sat 9 Jan'));
    await t.pumpAndSettle();
    expect(find.text('Change dates'), findsOneWidget);
    // Taller than the phone, the sheet scrolls.
    await smallPhoneLargeText(t);
    await t.ensureVisible(find.text('Remove holiday'));
    await t.pumpAndSettle();
    await t.tap(find.text('Remove holiday'));
    await t.pumpAndSettle();

    expect(find.text("Remove Chloe's holiday?"), findsOneWidget);
    expect(find.text('Back on.'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Remove holiday'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('DELETE', '/api/v1/coach/student_holidays/H1').single.data,
      {
        'seen_starts_on': '2026-12-19',
        'seen_ends_on': '2027-01-09',
        'shown': 'as removed',
      },
    );
    expect(find.text('Holiday removed'), findsOneWidget);
  });

  testPhone('new dates for a holiday: the review says what comes back and what '
      'to join again, and the waiver and the dates seen are sent', (t) async {
    const rejoin =
        "Chloe's place in Beginners' clinic on Wed 6 Jan is not given back. "
        'Lisa can join again.';
    const warning = 'This holiday is 3 weeks long. Is that right?';
    final app = await openWho(
      t,
      studentHolidayApp(
        holidays: [setHoliday],
        other: (o) => switch (o.path) {
          '/api/v1/coach/student_holidays/H1/change_preview' => jsonReply(200, {
            ...removePreview(),
            'title': "New dates for Chloe's holiday?",
            'lines': preview()['lines'],
            'waive': preview()['waive'],
            'warning': warning,
            'rejoin_lines': [rejoin],
            'seen_starts_on': '2026-12-19',
            'seen_ends_on': '2027-01-09',
            'shown': 'as changed',
            'button': 'Save new dates',
          }),
          '/api/v1/coach/student_holidays/H1' when o.method == 'PATCH' =>
            jsonReply(200, {'notice': 'Saved. Lisa has been told.'}),
          _ => null,
        },
      ),
    );
    await t.ensureVisible(find.text('Sat 19 Dec – Sat 9 Jan'));
    await t.tap(find.text('Sat 19 Dec – Sat 9 Jan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Change dates'));
    await t.pumpAndSettle();
    await pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    for (final words in [
      'Sat 19 Dec – Sat 9 Jan.',
      warning,
      rejoin,
      'Lisa is still charged and gets each lesson back as credit with you.',
    ]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    await t.tap(find.text('Waive the late charges'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save new dates'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/student_holidays/H1').single.data,
      {
        'starts_on': '2026-12-19',
        'ends_on': '2026-12-20',
        'waive': true,
        'seen_starts_on': '2026-12-19',
        'seen_ends_on': '2027-01-09',
        'shown': 'as changed',
      },
    );
    expect(find.text('Saved. Lisa has been told.'), findsOneWidget);
  });

  testPhone('refused because it would do something else by now: the review '
      'says what, and the next press sends that', (t) async {
    const charged = 'Cancelled. Lisa is charged.';
    var changed = false;
    final app = await openWho(
      t,
      studentHolidayApp(
        previewReply: (_) => jsonReply(200, {
          ...preview(),
          if (changed) ...{
            'shown': 'as it is now',
            'lines': [
              {
                'title': 'Sun 20 Dec, 9:00 am',
                'detail': charged,
                'charged': true,
              },
            ],
          },
        }),
        other: (o) {
          if (o.method != 'POST' || changed) return null;
          changed = true;
          return errorReply(409, 'shown_changed');
        },
      ),
    );
    await t.tap(find.text('Chloe'));
    await t.pumpAndSettle();
    await pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Set holiday'));
    await t.pumpAndSettle();
    expect(find.text('test message for shown_changed'), findsOneWidget);
    expect(find.text(charged), findsOneWidget);
    // The message covers the button for a few seconds.
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Set holiday'));
    await t.pumpAndSettle();
    final sent = app.requestsTo('POST', '/api/v1/coach/student_holidays');
    expect((sent.last.data as Map)['shown'], 'as it is now');
    expect(find.text('Holiday set'), findsOneWidget);
  });

  testPhone('set with the answer lost: the review stays, and pressing again '
      'says it is set', (t) async {
    var set = false;
    final app = await openWho(
      t,
      studentHolidayApp(
        previewReply: (_) => set
            ? errorReply(409, 'holiday_overlaps')
            : jsonReply(200, preview()),
        other: (o) {
          if (o.method != 'POST' || set) return null;
          set = true;
          return noAnswer(o);
        },
      ),
    );
    await t.tap(find.text('Chloe'));
    await t.pumpAndSettle();
    await pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Set holiday'));
    await t.pumpAndSettle();
    expect(find.textContaining('This may have gone through'), findsOneWidget);
    // The message covers the button for a few seconds.
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Set holiday'));
    await t.pumpAndSettle();
    expect(find.text('Holiday set'), findsOneWidget);
    expect(
      app.requestsTo('POST', '/api/v1/coach/student_holidays'),
      hasLength(2),
    );
  });

  testPhone('removed with the answer lost: pressing again says it is removed', (
    t,
  ) async {
    var removed = false;
    final app = await openWho(
      t,
      studentHolidayApp(
        holidays: [setHoliday],
        other: (o) {
          if (removed && o.path.contains('/H1')) {
            return errorReply(404, 'not_found');
          }
          if (o.method != 'DELETE') return null;
          removed = true;
          return noAnswer(o);
        },
      ),
    );
    await t.ensureVisible(find.text('Sat 19 Dec – Sat 9 Jan'));
    await t.tap(find.text('Sat 19 Dec – Sat 9 Jan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Remove holiday'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Remove holiday'));
    await t.pumpAndSettle();
    // The message covers the button for a few seconds.
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Remove holiday'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('DELETE', '/api/v1/coach/student_holidays/H1'),
      hasLength(2),
    );
    expect(find.text('Holiday removed'), findsOneWidget);
    expect(find.text('The holiday is removed.'), findsOneWidget);
  });

  testPhone("a lesson's Holiday button opens the dates for its student", (
    t,
  ) async {
    await pumpLesson(t);
    await t.ensureVisible(find.text('Holiday'));
    await t.tap(find.text('Holiday'));
    await t.pumpAndSettle();
    expect(find.text("Chloe's holiday"), findsOneWidget);
  });

  testPhone('without the student from the backend, there is no Holiday', (
    t,
  ) async {
    await pumpLesson(t, change: (j) => j.remove('learner'));
    expect(find.text('Holiday'), findsNothing);
  });
}
