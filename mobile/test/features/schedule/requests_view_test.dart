import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:hi_coach/features/lesson/lesson_screen.dart';
import 'package:hi_coach/features/schedule/requests_view.dart';
import 'package:hi_coach/features/schedule/same_time_stack.dart';
import 'package:hi_coach/features/schedule/schedule_controller.dart';
import 'package:hi_coach/features/schedule/schedule_models.dart';

import '../../support/fake_api.dart';
import 'schedule_support.dart';

Finder semantic(String label) => find.bySemanticsLabel(label);

const james = '4e57bce6-9a07-5033-b826-857ac6b2bae0';
const sarahSeries = 'd82fd466-45a4-5316-8b08-96c2273c5fd9';
const priya = '65f4daea-ee97-5616-84a2-7b1364575a57';
const alexRequest = 'a19a212a-dd10-5b4b-9252-7be6ad361a2e';

/// What the API answers to an accept or decline: the example requests without
/// [answered], the count, and who was told the time is taken.
ResponseBody answered(
  Set<String> answered, {
  int waiting = 2,
  List<String> declinedNames = const [],
  List<String>? skippedDates,
  String? endsLine,
}) {
  final requests = example('coach_requests')['requests'] as List;
  return jsonReply(200, {
    'requests': [
      for (final r in requests)
        if (!answered.contains((r as Map)['id'])) r,
    ],
    'requests_waiting': waiting,
    'declined_names': declinedNames,
    'skipped_dates': ?skippedDates,
    'ends_line': ?endsLine,
  });
}

Future<void> openRequests(WidgetTester t, TestApp app) async {
  await openSchedule(t, app);
  await t.tap(find.text('Requests'));
  await t.pumpAndSettle();
}

/// The Accept (or Decline) button on the card of [name].
Finder buttonOn(String name, String label) => find.descendant(
  of: find.ancestor(
    of: find.text(name).first,
    matching: find.byWidgetPredicate(
      (w) => w is Container && w.decoration is BoxDecoration,
    ),
  ),
  matching: find.widgetWithText(OutlinedButton, label),
);

/// "Accept James" on the question asked before accepting one of several
/// requests for the same time.
Future<void> confirmAccept(WidgetTester t) async {
  await t.pumpAndSettle();
  await t.tap(find.byKey(const ValueKey('same-time-accept')));
  await t.pumpAndSettle();
}

/// "Decline" on the question asked before a request is declined.
Future<void> confirmDecline(WidgetTester t) async {
  await t.pumpAndSettle();
  await t.tap(find.byKey(const ValueKey('decline-confirm')));
}

/// The example requests with James's and Priya's same-time question off, as
/// after "Don't ask me again".
Map<String, dynamic> notAsking() {
  final body = example('coach_requests');
  for (final r in (body['requests'] as List).cast<Map>()) {
    if (r['same_time'] case final Map<String, dynamic> st) {
      st['confirm'] = false;
    }
  }
  return body;
}

void main() {
  testPhone('a request shows what the lesson earns', (t) async {
    await openRequests(t, scheduleApp());
    // James's and Alex's requests. Priya's is behind James's in their stack.
    expect(find.text('You earn S\$76.12'), findsNWidgets(2));
    // Sarah's weekly request.
    expect(
      find.text('You earn S\$76.12 per lesson paid by card'),
      findsOneWidget,
    );
  });

  testPhone('a request to move every week says so, and who asked', (t) async {
    final body = example('coach_requests');
    final alex = (body['requests'] as List).firstWhere(
      (r) => r['id'] == alexRequest,
    ) as Map<String, dynamic>;
    alex['change'] = {
      'scope': 'all_later',
      'until_on': null,
      'line': 'From Fri 15 Jan, every Fri at 4:30 pm. Skipped: Sat 30 Jan.',
    };
    alex['asked_by'] = 'Adam';
    alex['student_note'] = 'Football on Saturdays';
    await openRequests(t, scheduleApp(requests: body));
    expect(
      find.text('From Fri 15 Jan, every Fri at 4:30 pm. Skipped: Sat 30 Jan.'),
      findsOneWidget,
    );
    expect(find.text("Adam's note"), findsOneWidget);
  });

  testPhone('Accept is live and posts to the booking', (t) async {
    final handle = t.ensureSemantics();
    var scheduleLoads = 0;
    final app = scheduleApp(
      answerReply: (_) =>
          answered({james, priya}, declinedNames: ['Priya Lim']),
      // The API's own count, once the answer is in, is 2.
      scheduleReply: (_) {
        scheduleLoads++;
        final body = example('coach_schedule');
        if (scheduleLoads > 1) body['requests_waiting'] = 2;
        return jsonReply(200, body);
      },
    );
    await openRequests(t, app);
    // Home read the requests too, then Schedule read them once.
    final reads = app.requestsTo('GET', '/api/v1/coach/requests').length;
    expect(semantic('Schedule, 4 requests waiting'), findsOneWidget);
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await confirmAccept(t);
    final posts = app.adapter.requests.where((r) => r.method == 'POST');
    expect(posts.single.path, '/api/v1/coach/bookings/$james/accept');
    expect(
      find.text('Lesson confirmed. Priya Lim was told the time is taken.'),
      findsOneWidget,
    );
    expect(find.text('Priya Lim'), findsNothing);
    expect(find.text('James Wu'), findsNothing);
    expect(find.text('Sarah Koh'), findsOneWidget);
    expect(semantic('Schedule, 2 requests waiting'), findsOneWidget);
    expect(semantic('Requests, 2'), findsOneWidget);
    // The list came from the answer, not from another GET.
    expect(app.requestsTo('GET', '/api/v1/coach/requests'), hasLength(reads));
    // The Upcoming tab is read again so it shows the new lesson.
    expect(scheduleLoads, 2);
    handle.dispose();
  });

  testPhone('Accept with nobody declined says only that it is confirmed', (
    t,
  ) async {
    final app = scheduleApp(answerReply: (_) => answered({james}));
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await confirmAccept(t);
    expect(find.text('Lesson confirmed.'), findsOneWidget);
  });

  group('who was told the time is taken', () {
    for (final (names, sentence) in [
      (
        ['Priya Lim', 'Marcus Tan'],
        'Priya Lim and Marcus Tan were told the time is taken.',
      ),
      (
        ['Priya Lim', 'Marcus Tan', 'Lee Wei'],
        'Priya Lim, Marcus Tan and Lee Wei were told the time is taken.',
      ),
    ]) {
      testPhone(names.join(', '), (t) async {
        final app = scheduleApp(
          answerReply: (_) => answered({james}, declinedNames: names),
        );
        await openRequests(t, app);
        await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
        await confirmAccept(t);
        expect(find.text('Lesson confirmed. $sentence'), findsOneWidget);
      });
    }
  });

  group('"Accept every Wed" posts to the series', () {
    for (final (skipped, text) in [
      (
        ['2026-12-23'],
        'Every Wed confirmed. Wed 23 Dec is skipped: you already have a '
            'lesson then.',
      ),
      (
        ['2026-12-23', '2026-12-30'],
        'Every Wed confirmed. Wed 23 Dec and Wed 30 Dec are skipped: you '
            'already have lessons then.',
      ),
      (<String>[], 'Every Wed confirmed.'),
    ]) {
      testPhone('skipped $skipped', (t) async {
        final schedule = example('coach_schedule');
        final requests = example('coach_requests');
        final app = scheduleApp(
          schedule: schedule,
          requests: requests,
          answerReply: (_) {
            (requests['requests'] as List).removeWhere(
              (r) => (r as Map)['id'] == sarahSeries,
            );
            schedule['requests_waiting'] = 3;
            return answered({sarahSeries}, waiting: 3, skippedDates: skipped);
          },
        );
        await openRequests(t, app);
        await t.tap(find.widgetWithText(OutlinedButton, 'Accept every Wed'));
        await t.pumpAndSettle();
        final post = app.adapter.requests.singleWhere(
          (r) => r.method == 'POST',
        );
        expect(post.path, '/api/v1/coach/series/$sarahSeries/accept');
        expect(find.text(text), findsOneWidget);
        expect(find.text('Sarah Koh'), findsNothing);
      });
    }

    testPhone('and says who was told when others were declined', (t) async {
      final app = scheduleApp(
        answerReply: (_) => answered(
          {sarahSeries},
          declinedNames: ['Marcus Tan'],
          skippedDates: ['2026-12-23'],
        ),
      );
      await openRequests(t, app);
      await t.tap(find.widgetWithText(OutlinedButton, 'Accept every Wed'));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Every Wed confirmed. Wed 23 Dec is skipped: you already have a '
          'lesson then. Marcus Tan was told the time is taken.',
        ),
        findsOneWidget,
      );
    });
  });

  testPhone('a weekly lesson that stops for a weekly class says so', (t) async {
    const line =
        "Sarah's weekly lesson runs from Wed 16 Dec to Wed 3 Mar, 12 lessons. "
        'It stops there because your weekly class Evening clinic has this '
        'time from Wed 10 Mar.';
    final app = scheduleApp(
      answerReply: (_) =>
          answered({sarahSeries}, skippedDates: [], endsLine: line),
    );
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept every Wed'));
    await t.pumpAndSettle();
    expect(find.text('Every Wed confirmed. $line'), findsOneWidget);
  });

  testPhone('Decline posts to the booking and says who is told', (t) async {
    final app = scheduleApp(answerReply: (_) => answered({james}));
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
    await confirmDecline(t);
    await t.pumpAndSettle();
    final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
    expect(post.path, '/api/v1/coach/bookings/$james/decline');
    expect(
      find.text(
        "Declined. We'll inform James Wu and show your other open times.",
      ),
      findsOneWidget,
    );
  });

  testPhone('Decline names the parent when a parent pays', (t) async {
    final body = example('coach_requests');
    (((body['requests'] as List).first as Map<String, dynamic>)['lesson']
          as Map<String, dynamic>)
      ..['learner_name'] = 'Chloe'
      ..['payer_name'] = 'Lisa Moh';
    final app = scheduleApp(
      requests: body,
      answerReply: (_) => answered({james}),
    );
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
    await confirmDecline(t);
    await t.pumpAndSettle();
    expect(
      find.text(
        "Declined. We'll inform Lisa Moh and show your other open times.",
      ),
      findsOneWidget,
    );
  });

  testPhone("a request for a child shows the child's age and who pays", (
    t,
  ) async {
    final body = example('coach_requests');
    (((body['requests'] as List).first as Map<String, dynamic>)['lesson']
          as Map<String, dynamic>)
      ..['learner_name'] = 'Chloe'
      ..['learner_age'] = '9 this year'
      ..['payer_name'] = 'Lisa Moh';
    await openRequests(t, scheduleApp(requests: body));
    expect(find.text('Chloe, 9 this year'), findsOneWidget);
    expect(find.text('Paid by Lisa Moh'), findsOneWidget);
    // Nobody else in the example is a child.
    expect(find.textContaining('this year'), findsOneWidget);
    expect(find.text('Sarah Koh'), findsOneWidget);
  });

  testPhone("Decline on Alex Tan's reschedule posts to reschedule_requests", (
    t,
  ) async {
    final app = scheduleApp(answerReply: (_) => answered({alexRequest}));
    await openRequests(t, app);
    await t.tap(buttonOn('Alex Tan', 'Decline'));
    await t.pumpAndSettle();
    expect(find.text('Decline the new time?'), findsOneWidget);
    expect(
      find.text(
        "You can't undo this. Alex is told, and the lesson stays as booked.",
      ),
      findsOneWidget,
    );
    // Only this one request: nothing to turn off.
    expect(find.text("Don't ask me again"), findsNothing);
    await confirmDecline(t);
    await t.pumpAndSettle();
    final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
    expect(post.path, '/api/v1/coach/reschedule_requests/$alexRequest/decline');
    expect(
      find.text('Declined. Alex Tan is told the lesson stays as booked.'),
      findsOneWidget,
    );
  });

  testPhone('Accept on a reschedule says the lesson moved', (t) async {
    final app = scheduleApp(
      answerReply: (_) => answered({alexRequest}, declinedNames: ['Kim Lee']),
    );
    await openRequests(t, app);
    await t.tap(buttonOn('Alex Tan', 'Accept'));
    await t.pumpAndSettle();
    final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
    expect(post.path, '/api/v1/coach/reschedule_requests/$alexRequest/accept');
    expect(
      find.text('Lesson moved. Kim Lee was told the time is taken.'),
      findsOneWidget,
    );
  });

  testPhone('"Lesson moved." waits until the schedule has the new time', (
    t,
  ) async {
    late final TestApp app;
    final read = Completer<void>();
    app = scheduleApp(
      answerReply: (_) {
        // The answer comes at once, the schedule read after it doesn't.
        app.adapter.hold = read.future;
        return answered({alexRequest});
      },
    );
    await openRequests(t, app);
    await t.tap(buttonOn('Alex Tan', 'Accept'));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Alex Tan'), findsNothing);
    expect(find.text('Lesson moved.'), findsNothing);
    read.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(find.text('Lesson moved.'), findsOneWidget);
  });

  testPhone('"Lesson moved." is said all the same when the schedule is slow', (
    t,
  ) async {
    late final TestApp app;
    final read = Completer<void>();
    app = scheduleApp(
      answerReply: (_) {
        app.adapter.hold = read.future;
        return answered({alexRequest});
      },
    );
    await openRequests(t, app);
    await t.tap(buttonOn('Alex Tan', 'Accept'));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.text('Lesson moved.'), findsOneWidget);
    read.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
  });

  group('Alex Tan offers three times', () {
    Map<String, dynamic> offered() {
      final body = example('coach_requests');
      final alex = (body['requests'] as List).cast<Map>().singleWhere(
        (r) => r['id'] == alexRequest,
      );
      alex['times'] = [
        {
          'starts_at': '2026-12-13T07:00:00+08:00',
          'ends_at': '2026-12-13T08:00:00+08:00',
          'label': 'Sun 13 Dec, 7:00 am',
          'free': true,
          'line': null,
        },
        {
          'starts_at': '2026-12-13T08:00:00+08:00',
          'ends_at': '2026-12-13T09:00:00+08:00',
          'label': 'Sun 13 Dec, 8:00 am',
          'free': false,
          'line': 'No longer free',
        },
        {
          'starts_at': '2026-12-16T07:00:00+08:00',
          'ends_at': '2026-12-16T08:00:00+08:00',
          'label': 'Wed 16 Dec, 7:00 am',
          'free': true,
          'line': null,
        },
      ];
      return body;
    }

    VoidCallback? accept(WidgetTester t) =>
        t.widget<OutlinedButton>(buttonOn('Alex Tan', 'Accept')).onPressed;

    testPhone('the card lists them; Accept waits for a pick', (t) async {
      final app = scheduleApp(requests: offered());
      await openRequests(t, app);
      for (final s in [
        'Pick one of the times Alex offered · 1 h',
        'Sun 13 Dec, 7:00 am',
        'Sun 13 Dec, 8:00 am',
        'No longer free',
        'Wed 16 Dec, 7:00 am',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(accept(t), isNull);
    });

    testPhone("a parent's words and times are the parent's, not the child's", (
      t,
    ) async {
      final body = offered();
      final request = (body['requests'] as List).cast<Map>().singleWhere(
        (r) => r['id'] == alexRequest,
      );
      request['asked_by'] = 'Lisa';
      (request['lesson'] as Map)
        ..['learner_name'] = 'Chloe'
        ..['payer_name'] = 'Lisa Moh';
      await openRequests(t, scheduleApp(requests: body));
      expect(
        find.text('Pick one of the times Lisa offered · 1 h'),
        findsOneWidget,
      );
      expect(find.text("Lisa's note"), findsOneWidget);
      expect(find.text("Chloe's note"), findsNothing);
    });

    testPhone('a time no longer free cannot be picked', (t) async {
      final app = scheduleApp(requests: offered());
      await openRequests(t, app);
      await t.tap(find.text('Sun 13 Dec, 8:00 am'));
      await t.pumpAndSettle();
      expect(accept(t), isNull);
    });

    testPhone('Accept sends the time picked', (t) async {
      final app = scheduleApp(
        requests: offered(),
        answerReply: (_) => answered({alexRequest}),
      );
      await openRequests(t, app);
      await t.tap(find.text('Wed 16 Dec, 7:00 am'));
      await t.pumpAndSettle();
      expect(accept(t), isNotNull);
      await t.tap(buttonOn('Alex Tan', 'Accept'));
      await t.pumpAndSettle();
      final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(
        post.path,
        '/api/v1/coach/reschedule_requests/$alexRequest/accept',
      );
      expect(post.data, {'starts_at': '2026-12-16T07:00:00+08:00'});
    });

    testPhone('Decline needs no pick', (t) async {
      final app = scheduleApp(
        requests: offered(),
        answerReply: (_) => answered({alexRequest}),
      );
      await openRequests(t, app);
      await t.tap(buttonOn('Alex Tan', 'Decline'));
      await confirmDecline(t);
      await t.pumpAndSettle();
      final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(
        post.path,
        '/api/v1/coach/reschedule_requests/$alexRequest/decline',
      );
    });
  });

  group('James Wu asks for another time for a skipped week', () {
    Map<String, dynamic> offered() {
      final body = example('coach_requests');
      final james_ = (body['requests'] as List).cast<Map>().singleWhere(
        (r) => r['id'] == james,
      );
      james_['make_up_line'] =
          "Instead of James Wu's Sat 26 Dec lesson, which was skipped.";
      james_['times'] = [
        {
          'starts_at': '2026-12-28T09:00:00+08:00',
          'ends_at': '2026-12-28T10:00:00+08:00',
          'label': 'Mon 28 Dec, 9:00 am',
          'free': true,
          'line': null,
        },
        {
          'starts_at': '2026-12-29T09:00:00+08:00',
          'ends_at': '2026-12-29T10:00:00+08:00',
          'label': 'Tue 29 Dec, 9:00 am',
          'free': false,
          'line': 'No longer free',
        },
      ];
      return body;
    }

    VoidCallback? accept(WidgetTester t) =>
        t.widget<OutlinedButton>(buttonOn('James Wu', 'Accept')).onPressed;

    testPhone('the card says which week, lists the times and sends the pick', (
      t,
    ) async {
      final app = scheduleApp(
        requests: offered(),
        answerReply: (_) => answered({james}),
      );
      await openRequests(t, app);
      for (final s in [
        "Instead of James Wu's Sat 26 Dec lesson, which was skipped.",
        'Pick one of the times James offered · 1 h',
        'Mon 28 Dec, 9:00 am',
        'Tue 29 Dec, 9:00 am',
        'No longer free',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(accept(t), isNull);
      await t.tap(find.text('Mon 28 Dec, 9:00 am'));
      await t.pumpAndSettle();
      await t.tap(buttonOn('James Wu', 'Accept'));
      await confirmAccept(t);
      final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(post.path, '/api/v1/coach/bookings/$james/accept');
      expect(post.data, {'starts_at': '2026-12-28T09:00:00+08:00'});
    });
  });

  testPhone('a request says who books the court, and which sport', (t) async {
    final body = example('coach_requests');
    final request = (body['requests'] as List).cast<Map>().singleWhere(
      (r) => r['id'] == james,
    );
    request['sport_line'] = 'Pickleball';
    request['place_line'] = 'You book the court';
    await openRequests(t, scheduleApp(requests: body));
    expect(find.text('Pickleball'), findsOneWidget);
    expect(find.text('You book the court'), findsOneWidget);

    (request['lesson'] as Map)['location_name'] = null;
    request['place_line'] = 'No place agreed yet. You book the court';
    await openRequests(t, scheduleApp(requests: body));
    expect(
      find.text('No place agreed yet. You book the court'),
      findsOneWidget,
    );
  });

  // Spec, "A custom time, 11 Dec 2026".
  testPhone('a custom time outside the weekly hours says so on its card '
      'only', (t) async {
    final body = example('coach_requests');
    (body['requests'] as List).cast<Map>().singleWhere(
      (r) => r['id'] == james,
    )['outside_hours_line'] = 'Outside your weekly hours';
    await openRequests(t, scheduleApp(requests: body));
    expect(find.text('Outside your weekly hours'), findsOneWidget);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('James Wu').first,
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.decoration is BoxDecoration,
          ),
        ),
        matching: find.text('Outside your weekly hours'),
      ),
      findsOneWidget,
    );
  });

  testPhone('a booking for a group class says its size and the prices', (
    t,
  ) async {
    const lines = [
      'Group class of up to 4 students. Once you accept, James shares its '
          'link, and whoever opens it can join without asking you.',
      'Each student pays S\$80 with 1 in the class, S\$60 with 2, S\$50 with 3 '
          'or S\$55 with 4.',
      'You earn S\$76.12 with 1 student, and S\$208.08 with 4.',
    ];
    final body = example('coach_requests');
    final asked = (body['requests'] as List).cast<Map>().singleWhere(
      (r) => r['id'] == james,
    );
    asked['class_lines'] = lines;
    (asked['lesson'] as Map)['money'] = null;
    // Sarah's weekly request is for a class too.
    (body['requests'] as List).cast<Map>().singleWhere(
      (r) => r['kind'] == 'series',
    )['class_lines'] = [
      'Group class of up to 3 students.',
    ];
    final handle = t.ensureSemantics();
    await openRequests(
      t,
      scheduleApp(requests: body, answerReply: (_) => answered({james})),
    );
    for (final line in lines) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
    expect(
      find.bySemanticsLabel(RegExp('^Weekly class request from Sarah Koh')),
      findsOneWidget,
    );
    handle.dispose();

    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await confirmAccept(t);
    expect(find.text('Class confirmed.'), findsOneWidget);
  });

  testPhone('a held-time refusal shows the API message, then reloads', (
    t,
  ) async {
    final app = scheduleApp(
      answerReply: (_) => errorReply(409, 'held_by_series'),
    );
    await openRequests(t, app);
    final reads = app.requestsTo('GET', '/api/v1/coach/requests').length;
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await confirmAccept(t);
    expect(find.text('test message for held_by_series'), findsOneWidget);
    expect(
      app.requestsTo('GET', '/api/v1/coach/requests'),
      hasLength(reads + 1),
    );
    expect(find.text('James Wu'), findsOneWidget);
    // The buttons work again.
    for (final b in t.widgetList<OutlinedButton>(find.byType(OutlinedButton))) {
      expect(b.onPressed, isNotNull);
    }
  });

  testPhone('a count that changed elsewhere reads the list again', (t) async {
    final body = example('coach_requests');
    final all = List.of(body['requests'] as List);
    body['requests'] = <Object?>[];
    final schedule = example('coach_schedule')..['requests_waiting'] = 0;
    final app = scheduleApp(requests: body, schedule: schedule);
    await openRequests(t, app);
    expect(find.text('James Wu'), findsNothing);
    int reads() => app.requestsTo('GET', '/api/v1/coach/requests').length;
    final before = reads();

    // They arrive, and Schedule is the first to hear of them.
    body['requests'] = all;
    schedule['requests_waiting'] = all.length;
    app.container.invalidate(scheduleProvider);
    await t.pumpAndSettle();
    expect(find.text('James Wu'), findsWidgets);
    // Once, and not again while the two agree.
    expect(reads(), before + 1);
  });

  testPhone('a request the student took back leaves the list, both counts and '
      'the schedule', (t) async {
    final body = example('coach_requests');
    final schedule = example('coach_schedule');
    final app = scheduleApp(
      requests: body,
      schedule: schedule,
      answerReply: (_) {
        // James took it back before the coach answered.
        (body['requests'] as List).removeAt(0);
        schedule['requests_waiting'] = 3;
        return errorReply(409, 'not_waiting');
      },
    );
    await openRequests(t, app);
    expect(app.container.read(requestsWaitingProvider), 4);
    final schedules = app.requestsTo('GET', '/api/v1/coach/schedule').length;
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await confirmAccept(t);
    expect(find.text('test message for not_waiting'), findsOneWidget);
    expect(find.text('James Wu'), findsNothing);
    expect(app.container.read(requestsWaitingProvider), 3);
    expect(
      find.bySemanticsLabel(RegExp('Schedule, 3 requests waiting')),
      findsOneWidget,
    );
    expect(
      app.requestsTo('GET', '/api/v1/coach/schedule').length,
      greaterThan(schedules),
    );
  });

  testPhone('no connection shows the message and the buttons come back', (
    t,
  ) async {
    final app = scheduleApp(answerReply: offline);
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
    await confirmDecline(t);
    await t.pumpAndSettle();
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
  });

  testPhone('buttons are disabled while sending', (t) async {
    final reply = Completer<ResponseBody>();
    // Not asked first, so Accept sends at once.
    final app = scheduleApp(
      requests: notAsking(),
      answerReply: (_) => reply.future,
    );
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await t.pump(const Duration(milliseconds: 10));
    final buttons = find.byType(OutlinedButton);
    // James's, Sarah's and Alex's cards; Priya's is behind James's.
    expect(buttons, findsNWidgets(6));
    for (final b in t.widgetList<OutlinedButton>(buttons)) {
      expect(b.onPressed, isNull);
    }
    // Further taps send nothing and do not open the lesson.
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await t.pump();
    expect(app.adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    await t.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.byType(LessonScreen), findsNothing);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$james'), isEmpty);
    reply.complete(answered({james}));
    await t.pumpAndSettle();
    expect(find.text('Lesson confirmed.'), findsOneWidget);
    for (final b in t.widgetList<OutlinedButton>(find.byType(OutlinedButton))) {
      expect(b.onPressed, isNotNull);
    }
  });

  testPhone('the button tapped says Sending, and no other', (t) async {
    final reply = Completer<ResponseBody>();
    final app = scheduleApp(
      requests: notAsking(),
      answerReply: (_) => reply.future,
    );
    await openRequests(t, app);
    final accepts = find.widgetWithText(OutlinedButton, 'Accept');
    final before = t.widgetList(accepts).length;
    await t.tap(accepts.first);
    await t.pump(const Duration(milliseconds: 10));
    expect(find.widgetWithText(OutlinedButton, 'Sending…'), findsOneWidget);
    expect(accepts, findsNWidgets(before - 1));
    expect(find.widgetWithText(OutlinedButton, 'Decline'), findsNWidgets(3));
    // Tapping it again, or another, sends nothing more.
    await t.tap(find.text('Sending…'));
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').last);
    await t.pump();
    expect(app.adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    reply.complete(answered({james}));
    await t.pumpAndSettle();
    expect(find.text('Sending…'), findsNothing);
  });

  testPhone('Decline says Sending too', (t) async {
    final reply = Completer<ResponseBody>();
    final app = scheduleApp(answerReply: (_) => reply.future);
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
    await confirmDecline(t);
    // The question has gone from the screen.
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.widgetWithText(OutlinedButton, 'Sending…'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Decline'), findsNWidgets(2));
    reply.complete(answered({james}));
    await t.pumpAndSettle();
  });

  testPhone('nothing says Sending while the coach is still being asked', (
    t,
  ) async {
    await openRequests(t, scheduleApp());
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await t.pumpAndSettle();
    expect(find.text('Sending…'), findsNothing);
  });

  testPhone('tapping a button does not open the lesson', (t) async {
    final app = scheduleApp(answerReply: (_) => answered({james}));
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
    await t.pumpAndSettle();
    expect(find.byType(LessonScreen), findsNothing);
    expect(find.text('Requests'), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$james'), isEmpty);
  });

  testPhone('screen readers no longer hear "Coming soon"', (t) async {
    final handle = t.ensureSemantics();
    await openRequests(t, scheduleApp());
    expect(find.bySemanticsLabel(RegExp('Coming soon')), findsNothing);
    // Priya's card is behind James's: only the front card is read out.
    for (final who in ['James Wu', 'Alex Tan']) {
      expect(semantic('Accept, $who'), findsOneWidget);
      expect(semantic('Decline, $who'), findsOneWidget);
    }
    expect(semantic('Accept, Priya Lim'), findsNothing);
    expect(semantic('Accept every Wed, Sarah Koh'), findsOneWidget);
    expect(semantic('Decline, Sarah Koh'), findsOneWidget);
    expect(semantic('Show Priya Lim'), findsOneWidget);
    // A card that opens a lesson is a button; a series request opens nothing.
    final card = find.bySemanticsLabel(
      RegExp('^Booking request from James Wu'),
    );
    expect(t.getSemantics(card), isSemantics(isButton: true));
    expect(
      find.bySemanticsLabel(RegExp('^Weekly lesson request from Sarah Koh')),
      findsOneWidget,
    );
    handle.dispose();
  });

  group('students asking for the same time', () {
    Finder inStack(String text) => find.descendant(
      of: find.byType(SameTimeStack),
      matching: find.text(text),
    );

    testPhone('are one stack: James in front, Priya behind', (t) async {
      await openRequests(t, scheduleApp());
      expect(find.byType(SameTimeStack), findsOneWidget);
      expect(find.text('2 students asked for this time'), findsOneWidget);
      expect(find.text('1 of 2'), findsOneWidget);
      expect(inStack('James'), findsOneWidget);
      expect(inStack('Priya'), findsOneWidget);
      expect(inStack('James Wu'), findsOneWidget);
      expect(inStack('Priya Lim'), findsNothing);
      expect(inStack('New student'), findsOneWidget);
      expect(inStack('Earns the same as Priya'), findsOneWidget);
      // The stack says it; the old caption under the card does not repeat it.
      expect(find.textContaining('also asked for this time'), findsNothing);
    });

    testPhone("a name brings that student's card to the front", (t) async {
      await openRequests(t, scheduleApp());
      await t.tap(inStack('Priya'));
      await t.pumpAndSettle();
      expect(inStack('Priya Lim'), findsOneWidget);
      expect(inStack('James Wu'), findsNothing);
      expect(inStack('4 lessons with you since Dec 2026'), findsOneWidget);
      expect(inStack('Earns the same as James'), findsOneWidget);
      expect(find.text('2 of 2'), findsOneWidget);
    });

    testPhone(
      'a swipe left shows the next card, a swipe right the one before',
      (t) async {
        await openRequests(t, scheduleApp());
        await t.drag(inStack('James Wu'), const Offset(-200, 0));
        await t.pumpAndSettle();
        expect(inStack('Priya Lim'), findsOneWidget);
        await t.drag(inStack('Priya Lim'), const Offset(200, 0));
        await t.pumpAndSettle();
        expect(inStack('James Wu'), findsOneWidget);
      },
    );

    testPhone('a short drag springs back', (t) async {
      await openRequests(t, scheduleApp());
      await t.timedDrag(
        inStack('James Wu'),
        const Offset(-30, 0),
        const Duration(seconds: 1),
      );
      await t.pumpAndSettle();
      expect(inStack('James Wu'), findsOneWidget);
    });

    testPhone('Accept asks first and says what HiCoach does', (t) async {
      final app = scheduleApp(answerReply: (_) => answered({james, priya}));
      await openRequests(t, app);
      await t.tap(buttonOn('James Wu', 'Accept'));
      await t.pumpAndSettle();
      expect(find.text('Accept James Wu?'), findsOneWidget);
      expect(
        find.text(
          "Priya Lim also asked for this time. You don't need to do anything "
          "else: HiCoach declines Priya's request, tells Priya the time is "
          'taken and suggests your other open times.',
        ),
        findsOneWidget,
      );
      expect(app.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testPhone('Cancel sends nothing', (t) async {
      final app = scheduleApp(answerReply: (_) => answered({james}));
      await openRequests(t, app);
      await t.tap(buttonOn('James Wu', 'Accept'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await t.pumpAndSettle();
      expect(find.text('Accept James Wu?'), findsNothing);
      expect(app.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      expect(app.adapter.requests.where((r) => r.method == 'PATCH'), isEmpty);
    });

    testPhone("Don't ask me again turns the question off, then accepts", (
      t,
    ) async {
      final app = scheduleApp(answerReply: (_) => answered({james}));
      await openRequests(t, app);
      await t.tap(buttonOn('James Wu', 'Accept'));
      await t.pumpAndSettle();
      await t.tap(find.text("Don't ask me again"));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Next time several students ask for one time, Accept and Decline '
          'answer at once. You can turn this back on in Settings.',
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('same-time-accept')));
      await t.pumpAndSettle();
      final patch = app.adapter.requests.singleWhere(
        (r) => r.method == 'PATCH',
      );
      expect(patch.path, '/api/v1/coach/settings');
      expect(patch.data, {'confirm_same_time_accept': false});
      final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(post.path, '/api/v1/coach/bookings/$james/accept');
    });

    group("Don't ask me again never holds up the answer:", () {
      /// Accepts James's request with the question turned off, with the
      /// setting's own answer coming from [setting].
      Future<TestApp> accept(
        WidgetTester t,
        FutureOr<ResponseBody> Function(RequestOptions) setting,
      ) async {
        final app = scheduleApp(
          answerReply: (_) => answered({james}),
          settingReply: setting,
        );
        await openRequests(t, app);
        await t.tap(buttonOn('James Wu', 'Accept'));
        await t.pumpAndSettle();
        await t.tap(find.text("Don't ask me again"));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('same-time-accept')));
        await t.pump();
        return app;
      }

      Iterable<RequestOptions> sent(TestApp app) =>
          app.requestsTo('POST', '/api/v1/coach/bookings/$james/accept');

      testPhone('the coach leaves while the setting is saved', (t) async {
        final setting = Completer<ResponseBody>();
        final app = await accept(t, (_) => setting.future);
        await t.pump(const Duration(milliseconds: 300));
        app.container.read(routerProvider).go(Routes.students);
        await t.pumpAndSettle();
        setting.complete(jsonReply(200, example('coach_settings')));
        await t.pumpAndSettle();
        expect(sent(app), hasLength(1));
        expect(find.text('Lesson confirmed.'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testPhone('the setting is slow', (t) async {
        final setting = Completer<ResponseBody>();
        final app = await accept(t, (_) => setting.future);
        await t.pumpAndSettle();
        expect(sent(app), hasLength(1));
        expect(find.text('Lesson confirmed.'), findsOneWidget);
        // Once it is saved the list is read again, so the next Accept
        // doesn't ask.
        final reads = app.requestsTo('GET', '/api/v1/coach/requests').length;
        setting.complete(jsonReply(200, example('coach_settings')));
        await t.pumpAndSettle();
        expect(
          app.requestsTo('GET', '/api/v1/coach/requests'),
          hasLength(reads + 1),
        );
      });

      testPhone('the setting fails', (t) async {
        final app = await accept(t, (_) => errorReply(500, 'down'));
        await t.pumpAndSettle();
        expect(sent(app), hasLength(1));
        expect(find.text('Lesson confirmed.'), findsOneWidget);
        expect(find.text('test message for down'), findsNothing);
      });
    });

    testPhone('with the question off, Accept sends at once', (t) async {
      final app = scheduleApp(
        requests: notAsking(),
        answerReply: (_) => answered({james}),
      );
      await openRequests(t, app);
      await t.tap(buttonOn('James Wu', 'Accept'));
      await t.pumpAndSettle();
      expect(find.text('Accept James Wu?'), findsNothing);
      final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(post.path, '/api/v1/coach/bookings/$james/accept');
    });

    Iterable<RequestOptions> sent(TestApp app, String method) =>
        app.adapter.requests.where((r) => r.method == method);

    testPhone('Decline asks first, and Go back sends nothing', (t) async {
      final app = scheduleApp(answerReply: (_) => answered({james}));
      await openRequests(t, app);
      await t.tap(buttonOn('James Wu', 'Decline'));
      await t.pumpAndSettle();
      expect(find.text("Decline James Wu's request?"), findsOneWidget);
      expect(
        find.text(
          "You can't undo this. James is told, and shown your other open "
          'times.',
        ),
        findsOneWidget,
      );
      expect(sent(app, 'POST'), isEmpty);
      await t.tap(find.text('Go back'));
      await t.pumpAndSettle();
      expect(find.text("Decline James Wu's request?"), findsNothing);
      expect(sent(app, 'POST'), isEmpty);
      expect(
        t.widget<OutlinedButton>(buttonOn('James Wu', 'Decline')).onPressed,
        isNotNull,
      );
    });

    testPhone("Don't ask me again on Decline turns both questions off", (
      t,
    ) async {
      final app = scheduleApp(answerReply: (_) => answered({james}));
      await openRequests(t, app);
      await t.tap(buttonOn('James Wu', 'Decline'));
      await t.pumpAndSettle();
      await t.tap(find.text("Don't ask me again"));
      await confirmDecline(t);
      await t.pumpAndSettle();
      expect(sent(app, 'PATCH').single.data, {
        'confirm_same_time_accept': false,
      });
      expect(
        sent(app, 'POST').single.path,
        '/api/v1/coach/bookings/$james/decline',
      );
    });

    testPhone('with the question off, Decline sends at once in a stack and '
        'still asks for a request on its own', (t) async {
      final app = scheduleApp(
        requests: notAsking(),
        answerReply: (_) => answered({james}),
      );
      await openRequests(t, app);
      await t.tap(buttonOn('Sarah Koh', 'Decline'));
      await t.pumpAndSettle();
      expect(find.text("Decline Sarah Koh's request?"), findsOneWidget);
      expect(find.text("Don't ask me again"), findsNothing);
      await t.tap(find.text('Go back'));
      await t.pumpAndSettle();
      await t.tap(buttonOn('James Wu', 'Decline'));
      await t.pumpAndSettle();
      expect(
        sent(app, 'POST').single.path,
        '/api/v1/coach/bookings/$james/decline',
      );
    });

    test('a stack counts as one and sits where its oldest request is', () {
      final requests = [
        for (final r in example('coach_requests')['requests'] as List)
          CoachRequest.fromJson(r as Map<String, dynamic>),
      ];
      final items = sameTimeStacks(requests);
      expect(
        [for (final i in items) i.map((r) => r.learnerName).join(' + ')],
        ['James Wu + Priya Lim', 'Sarah Koh', 'Alex Tan'],
      );
    });
  });
}
