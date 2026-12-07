import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/holiday/holiday_change.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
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

/// A coach with [holidays] on Schedule; the change preview, DELETE and PATCH
/// answer as given.
TestApp changeApp({
  List<Map<String, String>> holidays = const [christmas],
  ResponseBody Function(RequestOptions)? previewReply,
  ResponseBody Function(RequestOptions)? deleteReply,
  ResponseBody Function(RequestOptions)? patchReply,
}) {
  final schedule = scheduleWith(holidays);
  return TestApp(
    token: 'tok',
    now: saturdayMorning,
    reply: (o) {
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

  testPhone('tap the holiday on Schedule: change its dates or remove it', (
    t,
  ) async {
    await openHoliday(t, changeApp());
    expect(find.text('Your holiday'), findsOneWidget);
    expect(find.text('Thu 24 – Sun 27 Dec'), findsOneWidget);
    expect(find.text('Change dates'), findsOneWidget);
    expect(removeButton(), findsOneWidget);
  });

  testPhone('remove: the review, then DELETE, then done and back', (t) async {
    final app = changeApp();
    await openHoliday(t, app);
    await t.tap(removeButton());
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
    expect(
      find.text(
        '2 lessons are back on: Sarah, Thu 24 Dec and Chloe, Sat 26 Dec.',
      ),
      findsOneWidget,
    );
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
    expect(find.text('Sarah Chen and Lisa Moh have been told'), findsOneWidget);

    await t.tap(find.text('Back to schedule'));
    await t.pumpAndSettle();
    expect(find.text('Holiday removed'), findsNothing);
    expect(find.text('Your holiday'), findsNothing);
    expect(
      app.requestsTo('GET', '/api/v1/coach/schedule').length,
      greaterThan(loads),
      reason: 'Schedule reads again after the change',
    );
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
    expect(patched.data, {'starts_on': '2026-12-24', 'ends_on': '2026-12-31'});
    expect(find.text('Holiday dates changed'), findsOneWidget);
    expect(find.text('Sarah Chen has been told'), findsOneWidget);
  });

  testPhone('a holiday that has started keeps its first day', (t) async {
    final app = changeApp(
      holidays: [
        {'id': 'h-started', 'starts_on': '2026-12-11', 'ends_on': '2026-12-15'},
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
    await t.tap(removeButton());
    await t.pumpAndSettle();
    await t.ensureVisible(removeButton());
    await t.tap(removeButton());
    await t.pumpAndSettle();
    expect(find.text('test message for holiday_over'), findsOneWidget);
    expect(find.text('Remove this holiday?'), findsOneWidget);
  });

  testPhone('a holiday without an id is not tappable', (t) async {
    final app = changeApp(
      holidays: [
        {'starts_on': '2026-12-24', 'ends_on': '2026-12-27'},
      ],
    );
    await openHoliday(t, app);
    expect(find.text('Your holiday'), findsNothing);
  });
}
