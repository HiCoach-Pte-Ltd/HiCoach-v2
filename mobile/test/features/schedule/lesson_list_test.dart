import 'dart:async' show Completer;

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/schedule/schedule_controller.dart'
    show lessonListProvider;
import 'package:material_ui/material_ui.dart' show TextButton;

import 'schedule_support.dart';

/// A one-hour lesson on [day] December 2026 at [hour] (Singapore time).
Map<String, dynamic> _card(String id, int day, int hour, String status) => {
  'id': id,
  'starts_at':
      '2026-12-${day.toString().padLeft(2, '0')}T'
      '${hour.toString().padLeft(2, '0')}:00:00+08:00',
  'ends_at':
      '2026-12-${day.toString().padLeft(2, '0')}T'
      '${(hour + 1).toString().padLeft(2, '0')}:00:00+08:00',
  'learner_name': 'Learner $id',
  'payer_name': null,
  'location_name': 'Court $id',
  'private_note': null,
  'status': status,
  'late_cancellation': false,
  'series': null,
  'reschedule': null,
};

Map<String, dynamic> _page(List<Map<String, dynamic>> l, int? next) => {
  'lessons': l,
  'next_page': next,
};

void main() {
  testPhone('Completed loads its list and the next page', (t) async {
    final app = scheduleApp(
      lessonPages: {
        'completed:1': _page([
          _card('a', 10, 10, 'completed'),
          _card('b', 10, 8, 'completed'),
        ], 2),
        'completed:2': _page([_card('c', 3, 8, 'completed')], null),
      },
    );
    await openSchedule(t, app);
    await t.tap(find.text('Completed'));
    await t.pumpAndSettle();
    expect(find.text('Learner a'), findsOneWidget);
    expect(find.text('Learner b'), findsOneWidget);
    expect(find.text('Completed'), findsWidgets);
    // Grouped by day.
    expect(find.text('Fri 10 Dec'), findsNothing);
    expect(find.text('Thu 10 Dec'), findsOneWidget);
    expect(find.text('Learner c'), findsNothing);
    final first = app.requestsTo('GET', '/api/v1/coach/lessons').single;
    expect(first.queryParameters, {'list': 'completed', 'page': '1'});

    await t.tap(find.text('Show more lessons'));
    await t.pumpAndSettle();
    expect(find.text('Learner c'), findsOneWidget);
    expect(find.text('Learner a'), findsOneWidget);
    expect(find.text('Show more lessons'), findsNothing);
    final pages = app
        .requestsTo('GET', '/api/v1/coach/lessons')
        .map((r) => r.queryParameters['page']);
    expect(pages, ['1', '2']);
  });

  testPhone('a day of an earlier year says its year', (t) async {
    final old = _card('old', 13, 10, 'completed')
      ..['starts_at'] = '2025-12-13T10:00:00+08:00'
      ..['ends_at'] = '2025-12-13T11:00:00+08:00';
    final app = scheduleApp(
      lessonPages: {
        'completed:1': _page([_card('a', 10, 10, 'completed'), old], null),
      },
    );
    await openSchedule(t, app);
    await t.tap(find.text('Completed'));
    await t.pumpAndSettle();
    expect(find.text('Thu 10 Dec'), findsOneWidget);
    expect(find.text('Sat 13 Dec 2025'), findsOneWidget);
  });

  testPhone('Cancelled shows cancelled and declined lessons', (t) async {
    final app = scheduleApp(
      lessonPages: {
        'cancelled:1': _page([
          _card('x', 9, 10, 'cancelled'),
          _card('y', 8, 10, 'declined'),
        ], null),
      },
    );
    await openSchedule(t, app);
    await t.tap(find.text('Cancelled'));
    await t.pumpAndSettle();
    expect(find.text('Cancelled'), findsWidgets);
    expect(find.text('Declined'), findsOneWidget);
    expect(find.text('Show more lessons'), findsNothing);
  });

  testPhone('classes are listed among the lessons by time and open', (t) async {
    final app = scheduleApp(
      lessonPages: {
        'cancelled:1': {
          ..._page([
            _card('x', 9, 10, 'declined'),
            _card('y', 8, 10, 'declined'),
          ], null),
          'group_classes': [
            classCard(
              start: '2026-12-08T18:00:00+08:00',
              end: '2026-12-08T19:00:00+08:00',
              ended: 'cancelled',
            ),
          ],
        },
      },
    );
    await openSchedule(t, app);
    await t.tap(find.text('Cancelled'));
    await t.pumpAndSettle();
    double top(String text) => t.getTopLeft(find.text(text)).dy;
    expect(top('Learner x'), lessThan(top("Beginners' clinic")));
    expect(top("Beginners' clinic"), lessThan(top('Learner y')));
    expect(find.text('Group class · 2 of 4 joined'), findsOneWidget);
    // The filter and the class's chip.
    expect(find.text('Cancelled'), findsNWidgets(2));

    await t.tap(find.text("Beginners' clinic"));
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', '/api/v1/coach/group_classes/c1'), isNotEmpty);
  });

  testPhone('an empty list says so', (t) async {
    final app = scheduleApp(lessonPages: {'completed:1': _page([], null)});
    await openSchedule(t, app);
    await t.tap(find.text('Completed'));
    await t.pumpAndSettle();
    expect(find.text('Lessons you teach show here'), findsOneWidget);
    expect(find.text('Each one keeps its notes and payment.'), findsOneWidget);
    expect(find.text('No completed lessons yet'), findsNothing);
    await t.tap(find.widgetWithText(TextButton, 'Send a lesson link'));
    await t.pumpAndSettle();
    expect(find.text('Send lesson link'), findsOneWidget); // New lesson
  });

  testPhone('no cancellations is good news with no action', (t) async {
    final app = scheduleApp(lessonPages: {'cancelled:1': _page([], null)});
    await openSchedule(t, app);
    await t.tap(find.text('Cancelled'));
    await t.pumpAndSettle();
    expect(find.text('No cancellations.'), findsOneWidget);
    expect(find.text('No cancelled lessons'), findsNothing);
    expect(find.byType(TextButton), findsNothing);
  });

  testPhone('a failed next page keeps the lessons and offers Try again', (
    t,
  ) async {
    final app = scheduleApp(
      lessonPages: {
        'completed:1': _page([_card('a', 10, 10, 'completed')], 2),
      },
    );
    await openSchedule(t, app);
    await t.tap(find.text('Completed'));
    await t.pumpAndSettle();
    await t.tap(find.text('Show more lessons'));
    await t.pumpAndSettle();
    expect(find.text('Learner a'), findsOneWidget);
    expect(find.text("Couldn't load more lessons."), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testPhone('Cancelled pulled down is read again', (t) async {
    final pages = {
      'cancelled:1': _page([_card('a', 10, 10, 'cancelled')], null),
    };
    await openSchedule(t, scheduleApp(lessonPages: pages));
    await t.tap(find.text('Cancelled'));
    await t.pumpAndSettle();
    pages['cancelled:1'] = _page([_card('b', 9, 10, 'cancelled')], null);
    await t.fling(find.text('Learner a'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(find.text('Learner b'), findsOneWidget);
    expect(find.text('Learner a'), findsNothing);
  });

  testPhone('a next page that comes late is not put under older lessons', (
    t,
  ) async {
    final pages = {
      'completed:1': _page([_card('a', 10, 10, 'completed')], 2),
      'completed:2': _page([_card('b', 9, 10, 'completed')], null),
    };
    final app = scheduleApp(lessonPages: pages);
    await openSchedule(t, app);
    await t.tap(find.text('Completed'));
    await t.pumpAndSettle();
    final slow = Completer<void>();
    app.adapter.hold = slow.future;
    await t.tap(find.text('Show more lessons'));
    await t.pump();
    // The list is read again meanwhile, and is not what it was.
    app.adapter.hold = null;
    pages['completed:1'] = _page([_card('new', 11, 10, 'completed')], 2);
    app.container.invalidate(lessonListProvider);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Learner new'), findsOneWidget);
    slow.complete();
    await t.pumpAndSettle();
    expect(find.text('Learner new'), findsOneWidget);
    expect(find.text('Learner a'), findsNothing);
    // And the next page can be asked for again.
    await t.tap(find.text('Show more lessons'));
    await t.pumpAndSettle();
    expect(find.text('Learner b'), findsOneWidget);
  });

  testPhone('read again, the list keeps as many lessons as were shown', (
    t,
  ) async {
    final app = scheduleApp(
      lessonPages: {
        'completed:1': _page([_card('a', 10, 10, 'completed')], 2),
        'completed:2': _page([_card('b', 9, 10, 'completed')], 3),
        'completed:3': _page([_card('c', 8, 10, 'completed')], null),
      },
    );
    await openSchedule(t, app);
    await t.tap(find.text('Completed'));
    await t.pumpAndSettle();
    await t.tap(find.text('Show more lessons'));
    await t.pumpAndSettle();
    app.container.invalidate(lessonListProvider);
    await t.pumpAndSettle();
    expect(find.text('Learner a'), findsOneWidget);
    expect(find.text('Learner b'), findsOneWidget);
    expect(find.text('Learner c'), findsNothing);
    expect(find.text('Show more lessons'), findsOneWidget);
  });

  testPhone('going back to Upcoming does not ask for the lessons list', (
    t,
  ) async {
    final app = scheduleApp(lessonPages: {'completed:1': _page([], null)});
    await openSchedule(t, app);
    await t.tap(find.text('Completed'));
    await t.pumpAndSettle();
    await t.tap(find.text('Upcoming'));
    await t.pumpAndSettle();
    expect(find.text('Marcus Tan'), findsOneWidget);
    expect(
      app
          .requestsTo('GET', '/api/v1/coach/lessons')
          .where((r) => r.queryParameters['list'] == 'upcoming'),
      isEmpty,
    );
  });
}
