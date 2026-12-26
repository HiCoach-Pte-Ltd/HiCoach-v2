import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/older_read.dart';
import '../../support/parse_example.dart';
import '../../support/student_screens.dart';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// Opens [route] with [path] answering [before] and [change] answering
/// [answer].
Future<TestApp> _open(
  WidgetTester t,
  String route, {
  required (String, String) change,
  required Map<String, dynamic> answer,
  (String, Map<String, dynamic>)? before,
}) async {
  t.view.physicalSize = const Size(390, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final app = studentAppWith((RequestOptions o) {
    if ((o.method, o.path) == change) return jsonReply(200, answer);
    if (before case (final path, final json) when o.path == path) {
      return jsonReply(200, json);
    }
    return null;
  });
  await openStudent(t, app, route);
  return app;
}

/// Two taps: the button, then the same answer in the sheet that asks.
Future<void> _confirm(WidgetTester t, String button) async {
  await t.tap(find.text(button).last);
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.tap(find.text(button).last);
}

/// Somebody opens the app again, or pulls the page down, on a slow signal, and
/// changes something before that is answered. The older answer must not undo
/// the change on the screen. (The coach's screens: ../older_read_test.dart.)
void main() {
  testWidgets('a request taken back does not wait again', (t) async {
    const path = '/api/v1/student/lessons/l1';
    final lesson = _example('lesson');
    const none = {'move': null, 'cancel': null, 'take_back': null};
    Map<String, dynamic> waiting(String? button) => {
      ...lesson,
      'buttons': {...lesson['buttons'] as Map, ...none, 'take_back': button},
    };
    final app = await _open(
      t,
      Routes.studentLesson('l1'),
      before: (path, waiting('Take back request')),
      change: ('POST', '$path/take_back'),
      answer: {'notice': 'Taken back.', 'lesson': waiting(null)},
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: waiting(null),
      press: () => t.tap(find.text('Take back request')),
      shows: () => expect(find.text('Take back request'), findsNothing),
    );
  });

  testWidgets('a lesson accepted is not asked about again', (t) async {
    const path = '/api/v1/student/lesson_links/K7QM4-XP2RD';
    final booked = {
      ..._example('lesson_link'),
      'question': null,
      'title': 'Your lesson is booked',
      'accept': null,
      'decline': null,
      'buttons': {'accept': null, 'decline': null, 'message': 'Message Daniel'},
    };
    final app = await _open(
      t,
      Routes.studentLink('K7QM4-XP2RD'),
      change: ('POST', '$path/accept'),
      answer: {'notice': 'Your lesson is booked.', 'lesson_link': booked},
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: booked,
      pull: find.text('Accept this lesson?'),
      press: () => t.tap(find.widgetWithText(FilledButton, 'Accept')),
      shows: () => expect(find.text('Accept this lesson?'), findsNothing),
    );
  });

  testWidgets('a child taken off the waiting list stays off', (t) async {
    final before = _example('group_class');
    final path = '/api/v1/student/group_classes/${before['id']}';
    final after = {...before, 'waits': <Object?>[]};
    final app = await _open(
      t,
      Routes.studentClass(before['id'] as String),
      change: ('POST', '$path/stop_waiting'),
      answer: {'notice': 'Ethan is off the list.', 'group_class': after},
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: after,
      press: () => t.tap(find.text('Take Ethan off the waiting list')),
      shows: () => expect(find.textContaining('ahead of Ethan'), findsNothing),
    );
  });

  testWidgets('a review deleted stays deleted', (t) async {
    const path = '/api/v1/student/coaches/daniel-reyes/review';
    final saved = _example('review_saved')['screen'] as Map<String, dynamic>;
    final app = await _open(
      t,
      Routes.studentReview('daniel-reyes'),
      before: (path, saved),
      change: ('DELETE', path),
      answer: {
        'notice': 'Your review is deleted.',
        'screen': _example('review'),
      },
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: _example('review'),
      pull: find.text('A few words, if you like'),
      press: () => _confirm(t, 'Delete review'),
      shows: () => expect(find.text('Delete review'), findsNothing),
    );
  });

  testWidgets('a child removed does not come back', (t) async {
    const path = '/api/v1/student/children';
    final before = _example('children');
    final ethan = (before['children'] as List)[1] as Map<String, dynamic>;
    final after = {
      ...before,
      'children': [(before['children'] as List).first],
    };
    final app = await _open(
      t,
      Routes.studentChildren,
      change: ('DELETE', '$path/${ethan['id']}'),
      answer: {'notice': 'Ethan is removed.', 'screen': after},
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: after,
      press: () => _confirm(t, 'Remove Ethan'),
      shows: () => expect(find.text('Remove Ethan'), findsNothing),
    );
  });

  testWidgets('a package that no longer renews stays so', (t) async {
    const path = '/api/v1/student/packages';
    final before = _example('packages');
    final coach = (before['coaches'] as List).first as Map<String, dynamic>;
    final package = (coach['packages'] as List).first as Map<String, dynamic>;
    final after = {
      ...before,
      'coaches': [
        {
          ...coach,
          'packages': [
            {
              ...package,
              'line': "Your 10 hours of tennis doesn't renew.",
              'button': 'Turn on',
              'auto_renew': false,
            },
          ],
        },
      ],
    };
    final app = await _open(
      t,
      Routes.studentPackages,
      change: ('POST', package['api_path'] as String),
      answer: {'notice': "It won't renew.", 'screen': after},
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: after,
      pull: find.text(package['line'] as String),
      press: () => t.tap(find.text('Turn off')),
      shows: () {
        expect(find.text('Turn off'), findsNothing);
        expect(find.text('Turn on'), findsOneWidget);
      },
    );
  });

  testWidgets('a calendar disconnected stays disconnected', (t) async {
    const path = '/api/v1/student/calendar';
    final answer = _example('calendar_disconnected');
    final button = find.byKey(const ValueKey('calendar-disconnect'));
    final app = await _open(
      t,
      Routes.studentCalendar,
      change: ('DELETE', path),
      answer: answer,
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: answer['screen'],
      press: () => _confirm(t, 'Disconnect'),
      shows: () => expect(button, findsNothing),
    );
  });

  testWidgets('a holiday removed does not come back', (t) async {
    const path = '/api/v1/student/holidays';
    final before = _example('holidays');
    final holiday = (before['holidays'] as List).first as Map<String, dynamic>;
    final after = {
      ...before,
      'holidays': <Object?>[],
      'none_line': 'None yet.',
    };
    final app = await _open(
      t,
      Routes.studentHolidays,
      before: (
        '$path/${holiday['id']}/change_preview',
        {
          ..._example('holiday_change_preview'),
          'button': 'Remove holiday',
          'removing': true,
          'starts_on': null,
          'ends_on': null,
        },
      ),
      change: ('DELETE', '$path/${holiday['id']}'),
      answer: {'notice': 'Removed.', 'screen': after},
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: after,
      press: () => _confirm(t, 'Remove holiday'),
      shows: () => expect(find.text(holiday['dates'] as String), findsNothing),
    );
  });

  testWidgets('money just paid is not asked for again', (t) async {
    const path = '/api/v1/student/card';
    final owes = _example('card');
    final settled = {
      ...owes,
      'owed': null,
      'last_failed': null,
      'shown_cents': 0,
    };
    final app = await _open(
      t,
      Routes.studentCard,
      change: ('POST', '$path/pay'),
      answer: {
        'notice': 'Paid. Thank you.',
        'approve': null,
        'screen': settled,
      },
    );
    await olderReadLands(
      t,
      app,
      path: path,
      after: settled,
      pull: find.text(r'S$80 to pay'),
      press: () => t.tap(find.text(r'Pay S$80 now')),
      shows: () {
        expect(find.text('Paid. Thank you.'), findsOneWidget);
        expect(find.text(r'S$80 to pay'), findsNothing);
      },
    );
  });

  testWidgets('a package just bought is not offered for sale again', (t) async {
    const path = '/api/v1/student/package_links/K7QM4-XP2RD';
    final bought = {
      ..._example('package_link'),
      'state': 'bought',
      'title': 'Your package is bought',
      'terms': null,
      'buy': null,
      'book_button': 'Book a lesson with Daniel',
    };
    final app = await _open(
      t,
      Routes.studentPackageLink('K7QM4-XP2RD'),
      change: ('POST', '$path/buy'),
      answer: {'notice': 'Bought.', 'package_link': bought},
    );
    final pay = find.widgetWithText(FilledButton, r'Pay S$955');
    await olderReadLands(
      t,
      app,
      path: path,
      after: bought,
      pull: find.text('Use it by'),
      press: () => t.tap(pay),
      shows: () {
        expect(pay, findsNothing);
        expect(find.text('Your package is bought'), findsOneWidget);
      },
    );
  });
}
