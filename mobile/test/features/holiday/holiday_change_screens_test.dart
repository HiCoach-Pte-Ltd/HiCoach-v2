import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:hi_coach/features/holiday/coach_holidays.dart';
import 'package:hi_coach/features/holiday/holiday_change.dart';
import 'package:hi_coach/features/holiday/holidays_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../students/students_screen_test.dart' show loadAppFonts;
import 'holiday_support.dart';

const christmasId = '76b2cdbb-b495-5a61-bc29-eaf4fff48e12';
const christmasPath = '/api/v1/coach/holidays/$christmasId';
const christmas = {
  'id': christmasId,
  'starts_on': '2026-12-24',
  'ends_on': '2026-12-27',
};

/// The change preview of removing the Christmas holiday, as the example.
Map<String, dynamic> removePreview() => example('coach_holiday_change_preview');

/// Removed: the preview with its `done`.
Map<String, dynamic> removedBody() => removePreview()
  ..['done'] = {
    'title': 'Holiday removed',
    'lines': [
      '2 lessons are back on: Sarah, Thu 24 Dec and Chloe, Sat 26 Dec.',
    ],
    'told': 'Sarah Chen and Lisa Moh have been told',
  };

/// Thu 24 - Thu 31 Dec: Sarah's Thu 31 Dec lesson is newly cancelled.
Map<String, dynamic> longerPreview() => removePreview()
  ..['after'] = {'starts_on': '2026-12-24', 'ends_on': '2026-12-31'}
  ..['back'] = []
  ..['back_line'] = null
  ..['cancelled'] = [
    {
      'lesson': {
        'id': '5b0c6f2e-7a41-5d0e-9c1f-3a1d0b7e2f99',
        'starts_at': '2026-12-31T18:00:00+08:00',
        'ends_at': '2026-12-31T19:00:00+08:00',
        'learner_name': 'Sarah Chen',
        'payer_name': null,
        'location_name': 'Condo court, Bukit Timah',
        'private_note': null,
        'status': 'confirmed',
        'late_cancellation': false,
        'series': {'weekday': 4},
        'reschedule': null,
      },
      'within_24_hours': false,
      'outcome': ["Sarah isn't charged. Nothing is taken from the card."],
    },
  ]
  ..['students'] = [
    {'name': 'Sarah Chen', 'line': 'Cancelled Thu 31 Dec.'},
  ]
  ..['what_happens'] = [
    'Your hours are blocked Mon 28 – Thu 31 Dec, so no one can book them.',
  ];

const pickleballId = '5c3e8f10-2a4b-4c6d-9e8f-0a1b2c3d4e20';

/// A lesson that stays cancelled, as the change preview lists it.
Map<String, dynamic> stayingLesson(
  String learner,
  String? payerId,
  String startsAt,
  String endsAt,
) => {
  'id': 'lesson-$learner',
  'starts_at': startsAt,
  'ends_at': endsAt,
  'learner_name': learner,
  'payer_name': null,
  'location_name': 'Condo court, Bukit Timah',
  'private_note': null,
  'status': 'cancelled',
  'late_cancellation': false,
  'series': null,
  'reschedule': null,
  'learner_id': '${learner.toLowerCase().replaceAll(' ', '-')}-id',
  'payer_id': payerId,
  'sport_id': pickleballId,
};

/// Removed, with Marcus's lesson (Sat 19 Dec, 90 min) and Chloe's (this
/// morning, already begun) staying cancelled, and one with nobody to send to.
Map<String, dynamic> removedWithStaying() => removedBody()
  ..['staying'] = [
    stayingLesson(
      'Chloe',
      'lisa-id',
      '2026-12-12T08:00:00+08:00',
      '2026-12-12T09:00:00+08:00',
    ),
    stayingLesson(
      'Marcus Tan',
      'marcus-id',
      '2026-12-19T09:00:00+08:00',
      '2026-12-19T10:30:00+08:00',
    ),
    stayingLesson(
      'Guest',
      null,
      '2026-12-20T09:00:00+08:00',
      '2026-12-20T10:00:00+08:00',
    ),
  ]
  ..['staying_line'] = '3 lessons stay cancelled.';

/// What New lesson reads once it is opened from the done screen.
ResponseBody? linkFlowReply(RequestOptions o) => switch (o.path) {
  '/api/v1/coach/sports' => jsonReply(200, example('coach_sports')),
  '/api/v1/coach/students' => jsonReply(200, {
    'students': [
      for (final (learner, payer, name, child) in [
        ('chloe-id', 'lisa-id', 'Lisa Moh', true),
        ('marcus-tan-id', 'marcus-id', 'Marcus Tan', false),
      ])
        {
          'learner_id': learner,
          'payer_id': payer,
          'name': name,
          'learner_name': child ? 'Chloe' : name,
          'line': child ? 'Parent of Chloe' : null,
          'for_child': child,
        },
    ],
  }),
  '/api/v1/coach/lesson_links/check' => jsonReply(200, {
    'refusal': null,
    'warnings': <String>[],
    'price': r'S$80',
    'price_line': 'No distance charge.',
    'hourly_rate_cents': 8000,
    'usual_hourly_rate_cents': 8000,
  }),
  _ => null,
};

/// "Your holidays" with the Christmas holiday, as the example.
List<Object?> christmasList() =>
    example('coach_holidays')['holidays']! as List<Object?>;

/// A list entry for "Your holidays".
Map<String, Object?> listed(
  String id,
  String startsOn,
  String endsOn,
  String dates, {
  int days = 5,
  bool onNow = false,
  String when = 'Starts in 7 weeks',
  String back = "You're back Sat 6 Feb.",
}) => {
  'id': id,
  'starts_on': startsOn,
  'ends_on': endsOn,
  'dates': dates,
  'days': days,
  'on_now': onNow,
  'when': when,
  'back': back,
  'first_day_stays': onNow,
};

/// A coach with [holidays] on Schedule and [list] under "Your holidays"; the
/// change preview, DELETE and PATCH answer as given.
TestApp changeApp({
  List<Map<String, String>> holidays = const [christmas],
  List<Object?>? list,
  ResponseBody Function(RequestOptions)? previewReply,
  ResponseBody Function(RequestOptions)? deleteReply,
  ResponseBody Function(RequestOptions)? patchReply,
  ResponseBody? Function(RequestOptions)? other,
}) {
  final schedule = scheduleWith(holidays);
  return TestApp(
    token: 'tok',
    now: saturdayMorning,
    reply: (o) {
      final own = other?.call(o);
      if (own != null) return own;
      if (o.path.startsWith('/api/v1/coach/holidays/') &&
          o.path.endsWith('/change_preview')) {
        return previewReply != null
            ? previewReply(o)
            : jsonReply(200, removePreview());
      }
      return switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson()}),
        ('GET', '/api/v1/coach/home') => jsonReply(200, example('coach_home')),
        ('GET', '/api/v1/coach/schedule') => jsonReply(200, schedule),
        ('GET', '/api/v1/coach/holidays') => jsonReply(200, {
          'holidays': list ?? christmasList(),
        }),
        ('GET', '/api/v1/coach/students') => jsonReply(200, {'students': []}),
        ('GET', '/api/v1/coach/student_holidays') => jsonReply(200, {
          'holidays': [],
        }),
        ('GET', '/api/v1/coach/requests') => jsonReply(
          200,
          example('coach_requests'),
        ),
        ('DELETE', _) =>
          deleteReply != null ? deleteReply(o) : jsonReply(200, removedBody()),
        ('PATCH', _) =>
          patchReply != null
              ? patchReply(o)
              : jsonReply(
                  200,
                  longerPreview()
                    ..['done'] = {
                      'title': 'Holiday dates changed',
                      'lines': ['Sarah Chen on Thu 31 Dec.'],
                      'told': 'Sarah Chen has been told',
                    },
                ),
        _ => errorReply(404, 'not_found'),
      };
    },
  );
}

/// Opens Schedule and taps the holiday [label].
Future<void> openHoliday(
  WidgetTester t,
  TestApp app, [
  String label = 'Holiday · Thu 24 – Sun 27 Dec',
]) async {
  await openSchedule(t, app);
  await t.ensureVisible(find.text(label));
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

Finder removeButton() => find.widgetWithText(OutlinedButton, 'Remove holiday');

/// "Remove" on the Christmas holiday's card in "Your holidays".
Finder removeOnList([String id = christmasId]) =>
    find.byKey(ValueKey('holiday-remove-$id'));

/// Time for a page to come or go; one that waits for an answer never settles.
Future<void> _aWhile(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('the change preview example parses; a week not made yet has no id', () {
    parseExample(
      'coach_holiday_change_preview',
      readExample('coach_holiday_change_preview'),
    );
    final c = HolidayChange.fromJson(removePreview());
    expect(c.afterStartsOn, isNull);
    expect(c.back.map((l) => l.learnerName), ['Sarah Chen', 'Chloe']);
    expect(c.back.first.id, '');
    expect(c.staying, isEmpty);
    expect(c.done, isNull);
    final done = HolidayChange.fromJson(removedBody()).done!;
    expect(done.title, 'Holiday removed');
    expect(
      () => HolidayChange.fromJson(removePreview()..remove('back')),
      throwsFormatException,
    );
  });

  test('the list example parses', () {
    final list = CoachHoliday.listFromJson(example('coach_holidays'));
    expect(list.single.dates, 'Thu 24 – Sun 27 Dec');
    expect(list.single.when, 'Starts in 12 days');
    expect(list.single.days, 4);
  });

  testPhone('tap the holiday on Schedule: "Your holidays", that one outlined', (
    t,
  ) async {
    final app = changeApp(
      list: [
        ...christmasList(),
        listed('h-feb', '2027-02-01', '2027-02-05', 'Mon 1 – Fri 5 Feb'),
      ],
    );
    await openHoliday(t, app);
    expect(find.byType(HolidaysScreen), findsOneWidget);
    expect(find.text('Thu 24 – Sun 27 Dec'), findsOneWidget);
    expect(find.text("4 days · You're back Mon 28 Dec."), findsOneWidget);
    expect(find.text('Starts in 12 days'), findsOneWidget);
    expect(find.text('Mon 1 – Fri 5 Feb'), findsOneWidget);
    expect(find.text('Change dates'), findsNWidgets(2));
    expect(removeOnList(), findsOneWidget);
    expect(removeOnList('h-feb'), findsOneWidget);
    // The one tapped is outlined in emerald; the other isn't.
    BoxBorder? border(String id) =>
        (t.widget<Container>(find.byKey(ValueKey('holiday-$id'))).decoration!
                as BoxDecoration)
            .border;
    expect((border(christmasId)! as Border).top.width, 2);
    expect((border('h-feb')! as Border).top.width, 1);

    await t.ensureVisible(find.text('Add another holiday'));
    await t.tap(find.text('Add another holiday'));
    await t.pumpAndSettle();
    expect(find.text('Tap your first day away, then your last.'), findsOne);
  });

  testPhone('with no holiday, "Your holidays" offers to add one', (t) async {
    final app = changeApp(holidays: const [], list: const []);
    await openSchedule(t, app);
    await t.tap(find.text('Week'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Your holidays'));
    await t.tap(find.text('Your holidays'));
    await t.pumpAndSettle();
    expect(
      find.widgetWithText(HcEmptyStateCard, 'No holidays set'),
      findsOneWidget,
    );
    await t.tap(find.text('Add a holiday'));
    await t.pumpAndSettle();
    expect(find.text('Tap your first day away, then your last.'), findsOne);
  });

  // Seen on 23 Dec 2026: "Students away" alone on a second line at 390.
  for (final width in [320.0, 360.0, 390.0, 430.0]) {
    testPhone("Schedule's holiday links are on one line, or one to a line, at "
        '${width.toInt()}', (t) async {
      await t.runAsync(loadAppFonts);
      t.view.physicalSize = Size(width, 844);
      await openSchedule(t, changeApp(holidays: const [], list: const []));
      await t.tap(find.text('Week'));
      await t.pumpAndSettle();
      final tops = {
        for (final link in ['Set a holiday', 'Your holidays', 'Students away'])
          t.getTopLeft(find.text(link)).dy,
      };
      expect(tops, hasLength(width < 390 ? 3 : 1));
    });
  }

  testPhone("Schedule's Week view opens Students away", (t) async {
    final app = changeApp(holidays: const [], list: const []);
    await openSchedule(t, app);
    await t.tap(find.text('Week'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Students away'));
    await t.tap(find.text('Students away'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('GET', '/api/v1/coach/students_away')
          .single
          .queryParameters,
      isEmpty,
    );
    // This test's server doesn't know the page, so it can be tried again.
    expect(find.text("Couldn't load who is away."), findsOneWidget);
  });

  testPhone('a holiday on now says so', (t) async {
    final app = changeApp(
      holidays: [
        {'id': 'h-now', 'starts_on': '2026-12-11', 'ends_on': '2026-12-15'},
      ],
      list: [
        listed(
          'h-now',
          '2026-12-11',
          '2026-12-15',
          'Fri 11 – Tue 15 Dec',
          onNow: true,
          when: 'On now',
          back: "You're back Wed 16 Dec.",
        ),
      ],
    );
    await openHoliday(t, app, 'Holiday · Fri 11 – Tue 15 Dec');
    expect(find.text('On now'), findsOneWidget);
    expect(find.text("5 days · You're back Wed 16 Dec."), findsOneWidget);
  });

  testPhone('"Who is away?" shows your holidays under Me', (t) async {
    final app = changeApp(
      list: [
        ...christmasList(),
        listed('h-feb', '2027-02-01', '2027-02-05', 'Mon 1 – Fri 5 Feb'),
      ],
    );
    await openSchedule(t, app);
    await t.tap(find.text('Week'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Set a holiday'));
    await t.tap(find.text('Set a holiday'));
    await t.pumpAndSettle();
    expect(find.text('2 set · next Thu 24 – Sun 27 Dec'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('who-your-holidays')));
    await t.pumpAndSettle();
    expect(find.byType(HolidaysScreen), findsOneWidget);
  });

  testPhone('remove: the review, then DELETE, then done and back', (t) async {
    final app = changeApp();
    await openHoliday(t, app);
    await t.tap(removeOnList());
    await t.pumpAndSettle();

    expect(
      app.requestsTo('GET', '$christmasPath/change_preview'),
      hasLength(1),
    );
    expect(
      app
          .requestsTo('GET', '$christmasPath/change_preview')
          .single
          .queryParameters,
      isEmpty,
    );
    expect(find.text('Remove this holiday?'), findsOneWidget);
    // The rows under "Back on" say which, so no sentence does as well.
    expect(find.text('Back on'), findsOneWidget);
    expect(find.textContaining('are back on'), findsNothing);
    expect(find.text('Sarah Chen'), findsWidgets);
    expect(find.text('Thu 24 Dec, 6:00 pm'), findsOneWidget);
    expect(find.text('Lisa Moh, for Chloe'), findsOneWidget);
    expect(find.text('Back on Sat 26 Dec.'), findsOneWidget);
    expect(
      find.text(
        'Penalty points and declined requests from this holiday stay as '
        'they are.',
      ),
      findsOneWidget,
    );
    expect(app.requestsTo('DELETE', christmasPath), isEmpty);
    final loads = app.requestsTo('GET', '/api/v1/coach/schedule').length;

    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', christmasPath), hasLength(1));
    expect(find.text('Holiday removed'), findsOneWidget);
    // The old dates struck through, and no new ones.
    final was = t.widget<Text>(find.byKey(const ValueKey('holiday-was')));
    expect(was.data, 'Thu 24 – Sun 27 Dec');
    expect(was.style!.decoration, TextDecoration.lineThrough);
    expect(find.byKey(const ValueKey('holiday-now')), findsNothing);
    // Each lesson back on, by name and time.
    expect(find.text('Back on'), findsOneWidget);
    expect(find.text('Thu 24 Dec, 6:00 pm'), findsOneWidget);
    expect(find.text('Chloe'), findsOneWidget);
    expect(find.text('Sarah Chen and Lisa Moh have been told'), findsOneWidget);

    await t.tap(find.text('Back to schedule'));
    await t.pumpAndSettle();
    expect(find.text('Holiday removed'), findsNothing);
    expect(find.byType(HolidaysScreen), findsNothing);
    expect(
      app.requestsTo('GET', '/api/v1/coach/schedule').length,
      greaterThan(loads),
      reason: 'Schedule reads again after the change',
    );
  });

  testPhone('removed: classes that stay cancelled are said beside the lessons', (
    t,
  ) async {
    const classes =
        '2 classes stay cancelled: Weekly rally on Wed 23 Dec and Wed 30 Dec. '
        'To run them, make them again.';
    final body = removedBody();
    (body['what_happens'] as List).add(classes);
    ((body['done'] as Map)['lines'] as List).add(classes);
    final app = changeApp(deleteReply: (_) => jsonReply(200, body));
    await openHoliday(t, app);
    await t.tap(removeOnList());
    await t.pumpAndSettle();
    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();

    expect(find.text('Holiday removed'), findsOneWidget);
    expect(find.text('Back on'), findsOneWidget);
    expect(find.text(classes), findsOneWidget);
    // The lessons have their own rows, so no sentence says them again.
    expect(find.textContaining('are back on'), findsNothing);
  });

  group('"Send a lesson link" on the done screen', () {
    Future<TestApp> removeWithStaying(WidgetTester t) async {
      final app = changeApp(
        other: linkFlowReply,
        deleteReply: (_) => jsonReply(200, removedWithStaying()),
      );
      await openHoliday(t, app);
      await t.tap(removeOnList());
      await t.pumpAndSettle();
      await t.ensureVisible(removeButton());
      await t.tap(removeButton());
      await t.pumpAndSettle();
      return app;
    }

    Finder link(String first) =>
        find.widgetWithText(OutlinedButton, 'Send $first a lesson link');

    testPhone('the review before it lists them, one to a row', (t) async {
      final app = changeApp(
        previewReply: (_) => jsonReply(200, removedWithStaying()),
      );
      await openHoliday(t, app);
      await t.tap(removeOnList());
      await t.pumpAndSettle();
      expect(find.text('Stays cancelled'), findsOneWidget);
      expect(find.text('Marcus Tan'), findsOneWidget);
      expect(find.text('Sat 19 Dec, 9:00 am'), findsOneWidget);
      expect(find.textContaining('lessons stay cancelled'), findsNothing);
    });

    testPhone('is under each lesson that stays cancelled, and nowhere else', (
      t,
    ) async {
      await removeWithStaying(t);
      expect(find.text('Stays cancelled'), findsOneWidget);
      expect(link('Marcus'), findsOneWidget);
      expect(link('Chloe'), findsOneWidget);
      expect(
        find.textContaining('a lesson link'),
        findsNWidgets(2),
        reason: 'not under "Back on", and not for a lesson with no payer',
      );
      expect(
        find.bySemanticsLabel(
          'Send Marcus a lesson link for Sat 19 Dec, 9:00 am',
        ),
        findsOneWidget,
      );
    });

    testPhone('a screen reader can press it, and it opens New lesson', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await removeWithStaying(t);
      final button = find.bySemanticsLabel(
        'Send Marcus a lesson link for Sat 19 Dec, 9:00 am',
      );
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      expect(
        t.getSemantics(button),
        matchesSemantics(
          label: 'Send Marcus a lesson link for Sat 19 Dec, 9:00 am',
          isButton: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      t.semantics.tap(
        find.semantics.byLabel(
          'Send Marcus a lesson link for Sat 19 Dec, 9:00 am',
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Change'), findsOneWidget, reason: 'New lesson opened');
      semantics.dispose();
    });

    testPhone('at twice the text size it fits and stays a full tap target', (
      t,
    ) async {
      await removeWithStaying(t);
      // Only once on the done screen: Home and Schedule on the way have their
      // own overflow at this size.
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await t.ensureVisible(link('Marcus'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'nothing overflows');
      final size = t.getSize(link('Marcus'));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, lessThanOrEqualTo(390 - 2 * 16));
    });

    testPhone('opens New lesson for that student, sport, length and time', (
      t,
    ) async {
      final app = await removeWithStaying(t);
      await t.ensureVisible(link('Marcus'));
      await t.tap(link('Marcus'));
      await t.pumpAndSettle();

      expect(find.text('Change'), findsOneWidget, reason: 'student chosen');
      expect(find.text('Marcus Tan'), findsWidgets);
      final check = app.requestsTo('GET', '/api/v1/coach/lesson_links/check');
      final asked = check.last.queryParameters;
      expect(asked['starts_at'], '2026-12-19T09:00:00+08:00');
      expect(asked['duration_minutes'], '90');
      expect(asked['sport_id'], pickleballId);
      expect(find.text('Sat 19 Dec'), findsWidgets);
    });

    testPhone('a lesson already begun keeps the student, not the time', (
      t,
    ) async {
      final app = await removeWithStaying(t);
      await t.ensureVisible(link('Chloe'));
      await t.tap(link('Chloe'));
      await t.pumpAndSettle();

      expect(find.text('Change'), findsOneWidget, reason: 'student chosen');
      expect(find.text('Lisa Moh'), findsWidgets);
      final asked = app
          .requestsTo('GET', '/api/v1/coach/lesson_links/check')
          .last
          .queryParameters;
      expect(asked['starts_at'], isNot(startsWith('2026-12-12T08:00')));
      expect(asked['duration_minutes'], '60');
      expect(asked['sport_id'], pickleballId);
    });
  });

  testPhone('change dates: pick new days, review, PATCH', (t) async {
    final app = changeApp(previewReply: (_) => jsonReply(200, longerPreview()));
    await openHoliday(t, app);
    await t.tap(find.text('Change dates'));
    await t.pumpAndSettle();
    expect(find.text('Tap your first day away, then your last.'), findsOne);
    final continueButton = find.widgetWithText(FilledButton, 'Continue');
    expect(t.widget<FilledButton>(continueButton).onPressed, isNull);

    // The holiday's own days are picked to start with: tap a new first day,
    // then a last.
    await t.tap(find.bySemanticsLabel(RegExp('^Thu 24 Dec')));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(continueButton).onPressed, isNull);
    await t.tap(find.bySemanticsLabel(RegExp('^Thu 31 Dec')));
    await t.pumpAndSettle();
    expect(find.text('Thu 24 – Thu 31 Dec'), findsOneWidget);
    await t.tap(continueButton);
    await t.pumpAndSettle();

    final asked = app.requestsTo('GET', '$christmasPath/change_preview').single;
    expect(asked.queryParameters, {
      'starts_on': '2026-12-24',
      'ends_on': '2026-12-31',
    });
    expect(find.text('Change your holiday?'), findsOneWidget);
    expect(find.text('Thu 24 – Sun 27 Dec → Thu 24 – Thu 31 Dec'), findsOne);
    expect(find.text('Sarah Chen · Thu 31 Dec, 6:00 pm'), findsOneWidget);
    expect(find.text('Cancelled Thu 31 Dec.'), findsOneWidget);

    await t.tap(find.text('Save new dates'));
    await t.pumpAndSettle();
    final patched = app.requestsTo('PATCH', christmasPath).single;
    expect(patched.data, {
      'starts_on': '2026-12-24',
      'ends_on': '2026-12-31',
      'seen_starts_on': '2026-12-24',
      'seen_ends_on': '2026-12-27',
      'shown': removePreview()['shown'],
    });
    expect(find.text('Holiday dates changed'), findsOneWidget);
    expect(
      t.widget<Text>(find.byKey(const ValueKey('holiday-was'))).data,
      'Thu 24 – Sun 27 Dec',
    );
    expect(
      t.widget<Text>(find.byKey(const ValueKey('holiday-now'))).data,
      'Thu 24 – Thu 31 Dec',
    );
    expect(find.text('Cancelled by the new dates'), findsOneWidget);
    expect(find.text('Thu 31 Dec, 6:00 pm'), findsOneWidget);
    expect(find.text('Sarah Chen has been told'), findsOneWidget);

    await t.tap(find.text('See your holidays'));
    await t.pumpAndSettle();
    expect(find.byType(HolidaysScreen), findsOneWidget);
    expect(find.text('Holiday dates changed'), findsNothing);
  });

  testPhone('before new dates are saved, the review says what each lesson and '
      'class they cancel costs, and the requests they decline', (t) async {
    const warning = 'This holiday is 3 months long. Is that right?';
    const declined = '1 waiting request is declined: Priya Lim, Tue 29 Dec.';
    const outcome =
        'Cancelled. Its 2 students are told, and nobody is charged.';
    final body = longerPreview()
      ..['warning'] = warning
      ..['requests'] = {'count': 1, 'line': declined}
      ..['classes'] = [
        {
          'id': 'k1',
          'title': "Beginners' clinic",
          'starts_at': '2026-12-30T08:00:00+08:00',
          'ends_at': '2026-12-30T09:30:00+08:00',
          'location_name': 'Kallang Tennis Centre',
          'capacity': 4,
          'joined': 2,
          'joined_line': '2 of 4 joined',
          'weekly': true,
          'outcome': outcome,
        },
      ];
    final app = changeApp(previewReply: (_) => jsonReply(200, body));
    await openHoliday(t, app);
    await t.tap(find.text('Change dates'));
    await t.pumpAndSettle();
    for (final day in ['Thu 24 Dec', 'Thu 31 Dec']) {
      await t.tap(find.bySemanticsLabel(RegExp('^$day')));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Save new dates'), findsOneWidget);
    for (final words in [
      warning,
      'Sarah Chen · Thu 31 Dec, 6:00 pm',
      "Sarah isn't charged. Nothing is taken from the card.",
      "Beginners' clinic · Wed 30 Dec",
      outcome,
      declined,
    ]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(app.requestsTo('PATCH', christmasPath), isEmpty);
  });

  group('a second holiday while the first is on its way', () {
    final february = listed(
      'h-feb',
      '2027-02-01',
      '2027-02-05',
      'Mon 1 – Fri 5 Feb',
    );
    const februaryPath = '/api/v1/coach/holidays/h-feb';
    TestApp twoHolidays() => changeApp(
      list: [...christmasList(), february],
      other: (o) => switch ((o.method, o.path)) {
        ('GET', '$februaryPath/change_preview') => jsonReply(
          200,
          removePreview()
            ..['holiday'] = {
              ...christmas,
              'id': 'h-feb',
              'starts_on': '2027-02-01',
              'ends_on': '2027-02-05',
            },
        ),
        ('DELETE', februaryPath) => jsonReply(
          200,
          removedBody()
            ..['done'] = {
              'title': 'February removed',
              'lines': <String>[],
              'told': null,
            },
        ),
        _ => null,
      },
    );

    Future<void> press(WidgetTester t, Finder button) async {
      await t.ensureVisible(button);
      await t.pump();
      await t.tap(button);
      await _aWhile(t);
    }

    testPhone("the first one's review isn't shown for the second", (t) async {
      final app = twoHolidays();
      await openHoliday(t, app);
      final first = Completer<void>(), second = Completer<void>();
      app.adapter.hold = first.future;
      await press(t, removeOnList());
      await t.binding.handlePopRoute();
      await _aWhile(t);
      app.adapter.hold = second.future;
      await press(t, removeOnList('h-feb'));
      first.complete();
      await _aWhile(t);
      expect(find.text('Thu 24 – Sun 27 Dec'), findsNothing);
      second.complete();
      await t.pumpAndSettle();
      expect(find.text('Mon 1 – Fri 5 Feb'), findsOneWidget);
    });

    testPhone('each is removed, and each has its own answer', (t) async {
      final app = twoHolidays();
      await openHoliday(t, app);
      await t.tap(removeOnList());
      await t.pumpAndSettle();
      final first = Completer<void>(), second = Completer<void>();
      app.adapter.hold = first.future;
      await press(t, removeButton());
      app.adapter.hold = null;
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await press(t, removeOnList('h-feb'));
      await t.pumpAndSettle();
      app.adapter.hold = second.future;
      await press(t, removeButton());
      expect(app.requestsTo('DELETE', februaryPath), hasLength(1));
      app.adapter.hold = null;
      first.complete();
      await _aWhile(t);
      // Told over the second one's page, which waits for its own answer.
      expect(find.text('Holiday removed'), findsOneWidget);
      expect(find.text('Remove this holiday?'), findsOneWidget);
      second.complete();
      await t.pumpAndSettle();
      expect(find.text('February removed'), findsOneWidget);
    });
  });

  testPhone("the browser's Back from new dates that are saved goes to "
      'Schedule', (t) async {
    final app = changeApp(previewReply: (_) => jsonReply(200, longerPreview()));
    await openHoliday(t, app);
    await t.tap(find.text('Change dates'));
    await t.pumpAndSettle();
    for (final day in ['Thu 24 Dec', 'Thu 31 Dec']) {
      await t.tap(find.bySemanticsLabel(RegExp('^$day')));
      await t.pumpAndSettle();
    }
    await t.tap(find.widgetWithText(FilledButton, 'Continue'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save new dates'));
    await t.pumpAndSettle();
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(find.text('Set a holiday'), findsOneWidget);
    expect(app.requestsTo('PATCH', christmasPath), hasLength(1));
  });

  testPhone('a holiday that has started keeps its first day', (t) async {
    final app = changeApp(
      holidays: [
        {'id': 'h-started', 'starts_on': '2026-12-11', 'ends_on': '2026-12-15'},
      ],
      list: [
        listed(
          'h-started',
          '2026-12-11',
          '2026-12-15',
          'Fri 11 – Tue 15 Dec',
          onNow: true,
          when: 'On now',
        ),
      ],
      previewReply: (_) => jsonReply(200, longerPreview()),
    );
    await openHoliday(t, app, 'Holiday · Fri 11 – Tue 15 Dec');
    await t.tap(find.text('Change dates'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Your holiday has started, so its first day stays. Tap your new '
        'last day.',
      ),
      findsOneWidget,
    );
    await t.tap(find.bySemanticsLabel(RegExp('^Mon 14 Dec')));
    await t.pumpAndSettle();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('GET', '/api/v1/coach/holidays/h-started/change_preview')
          .single
          .queryParameters,
      {'starts_on': '2026-12-11', 'ends_on': '2026-12-14'},
    );
  });

  testPhone('a refusal shows its message and stays on the review', (t) async {
    final app = changeApp(deleteReply: (_) => errorReply(409, 'holiday_over'));
    await openHoliday(t, app);
    await t.tap(removeOnList());
    await t.pumpAndSettle();
    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(find.text('test message for holiday_over'), findsOneWidget);
    expect(find.text('Remove this holiday?'), findsOneWidget);
  });

  testPhone('changed on another phone since: the review is read again with '
      'the dates now, and the next press goes by them', (t) async {
    var changed = false;
    final app = changeApp(
      previewReply: (_) => jsonReply(200, {
        ...removePreview(),
        if (changed)
          'holiday': {
            ...removePreview()['holiday'] as Map<String, dynamic>,
            'ends_on': '2026-12-28',
          },
      }),
      deleteReply: (_) {
        if (changed) return jsonReply(200, removedBody());
        changed = true;
        return errorReply(409, 'holiday_changed');
      },
    );
    await openHoliday(t, app);
    await t.tap(removeOnList());
    await t.pumpAndSettle();
    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(find.text('test message for holiday_changed'), findsOneWidget);
    expect(find.text('Thu 24 – Mon 28 Dec'), findsOneWidget);

    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', christmasPath).map((o) => o.data), [
      {
        'seen_starts_on': '2026-12-24',
        'seen_ends_on': '2026-12-27',
        'shown': removePreview()['shown'],
      },
      {
        'seen_starts_on': '2026-12-24',
        'seen_ends_on': '2026-12-28',
        'shown': removePreview()['shown'],
      },
    ]);
    expect(find.text('Holiday removed'), findsOneWidget);
  });

  testPhone('removing would do something else by now: the review says what, '
      'and one more press sends that', (t) async {
    var changed = false;
    final app = changeApp(
      previewReply: (_) => jsonReply(200, {
        ...removePreview(),
        'shown': changed ? 'now' : 'old',
      }),
      deleteReply: (_) {
        if (changed) return jsonReply(200, removedBody());
        changed = true;
        return errorReply(409, 'shown_changed');
      },
    );
    await openHoliday(t, app);
    await t.tap(removeOnList());
    await t.pumpAndSettle();
    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(find.text('test message for shown_changed'), findsOneWidget);

    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(
      [
        for (final sent in app.requestsTo('DELETE', christmasPath))
          (sent.data as Map)['shown'],
      ],
      ['old', 'now'],
    );
    expect(find.text('Holiday removed'), findsOneWidget);
  });

  testPhone('removed with the answer lost: pressing again says it is removed', (
    t,
  ) async {
    var removed = false;
    final app = changeApp(
      deleteReply: (o) {
        if (removed) return errorReply(404, 'not_found');
        removed = true;
        return noAnswer(o);
      },
    );
    await openHoliday(t, app);
    await t.tap(removeOnList());
    await t.pumpAndSettle();
    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(find.textContaining('This may have gone through'), findsOneWidget);
    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', christmasPath), hasLength(2));
    expect(find.text('Holiday removed'), findsOneWidget);
    expect(find.text('Thu 24 – Sun 27 Dec'), findsOneWidget);
    expect(find.text('test message for not_found'), findsNothing);
  });

  // The page reloaded in the browser: which holiday, and what was being done
  // with it, are gone.
  for (final address in [
    Routes.holidayChangeDates(christmasId),
    Routes.holidayChangeReview(christmasId),
  ]) {
    testPhone('$address opened by its address leads to "Your holidays"', (
      t,
    ) async {
      final app = changeApp();
      await openSchedule(t, app);
      app.container.read(routerProvider).go(address);
      await t.pumpAndSettle();
      await t.tap(find.text('See your holidays'));
      await t.pumpAndSettle();
      expect(find.byType(HolidaysScreen), findsOneWidget);
      expect(removeOnList(), findsOneWidget);
    });
  }

  testPhone("a review that couldn't be read can be asked for again", (t) async {
    var down = true;
    final app = changeApp(
      previewReply: (_) => down
          ? errorReply(503, 'unavailable')
          : jsonReply(200, removePreview()),
    );
    await openHoliday(t, app);
    await t.tap(removeOnList());
    await t.pumpAndSettle();
    expect(find.text('Remove this holiday?'), findsNothing);
    down = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Remove this holiday?'), findsOneWidget);
  });

  testPhone('a holiday without an id is not tappable', (t) async {
    final app = changeApp(
      holidays: [
        {'starts_on': '2026-12-24', 'ends_on': '2026-12-27'},
      ],
    );
    await openHoliday(t, app);
    expect(find.byType(HolidaysScreen), findsNothing);
  });
}
