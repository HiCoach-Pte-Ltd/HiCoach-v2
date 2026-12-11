import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

void main() {
  testPhone('a request shows what the lesson earns', (t) async {
    await openRequests(t, scheduleApp());
    // James's, Priya's and Alex's requests; Sarah's weekly request has no
    // line.
    expect(find.text('You earn S\$76.12'), findsNWidgets(3));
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
    await t.pumpAndSettle();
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
    await t.pumpAndSettle();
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
        await t.pumpAndSettle();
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
        final app = scheduleApp(
          answerReply: (_) => answered({sarahSeries}, skippedDates: skipped),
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
    await t.pumpAndSettle();
    expect(
      find.text(
        "Declined. We'll inform Lisa Moh and show your other open times.",
      ),
      findsOneWidget,
    );
  });

  testPhone("a request for a child shows the child's age", (t) async {
    final body = example('coach_requests');
    (((body['requests'] as List).first as Map<String, dynamic>)['lesson']
          as Map<String, dynamic>)
      ..['learner_name'] = 'Chloe'
      ..['learner_age'] = '9 this year'
      ..['payer_name'] = 'Lisa Moh';
    await openRequests(t, scheduleApp(requests: body));
    expect(find.text('Chloe, 9 this year'), findsOneWidget);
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
        'Pick one of the times Alex offered · 1 hr',
        'Sun 13 Dec, 7:00 am',
        'Sun 13 Dec, 8:00 am',
        'No longer free',
        'Wed 16 Dec, 7:00 am',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(accept(t), isNull);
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
        'Pick one of the times James offered · 1 hr',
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
      await t.pumpAndSettle();
      final post = app.adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(post.path, '/api/v1/coach/bookings/$james/accept');
      expect(post.data, {'starts_at': '2026-12-28T09:00:00+08:00'});
    });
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
    await openRequests(t, scheduleApp(requests: body));
    for (final line in lines) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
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
    await t.pumpAndSettle();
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

  testPhone('no connection shows the message and the buttons come back', (
    t,
  ) async {
    final app = scheduleApp(answerReply: offline);
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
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
    final app = scheduleApp(answerReply: (_) => reply.future);
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await t.pump(const Duration(milliseconds: 10));
    final buttons = find.byType(OutlinedButton);
    expect(buttons, findsNWidgets(8));
    for (final b in t.widgetList<OutlinedButton>(buttons)) {
      expect(b.onPressed, isNull);
    }
    // Further taps send nothing and do not open the lesson.
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
    await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
    await t.pump();
    expect(app.adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    await t.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.text('Lesson'), findsNothing);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$james'), isEmpty);
    reply.complete(answered({james}));
    await t.pumpAndSettle();
    expect(find.text('Lesson confirmed.'), findsOneWidget);
    for (final b in t.widgetList<OutlinedButton>(find.byType(OutlinedButton))) {
      expect(b.onPressed, isNotNull);
    }
  });

  testPhone('tapping a button does not open the lesson', (t) async {
    final app = scheduleApp(answerReply: (_) => answered({james}));
    await openRequests(t, app);
    await t.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
    await t.pumpAndSettle();
    expect(find.text('Lesson'), findsNothing); // the lesson screen's title
    expect(find.text('Requests'), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$james'), isEmpty);
  });

  testPhone('screen readers no longer hear "Coming soon"', (t) async {
    final handle = t.ensureSemantics();
    await openRequests(t, scheduleApp());
    expect(find.bySemanticsLabel(RegExp('Coming soon')), findsNothing);
    expect(semantic('Accept'), findsNWidgets(3));
    expect(semantic('Accept every Wed'), findsOneWidget);
    expect(semantic('Decline'), findsNWidgets(4));
    // A card that opens a lesson is a button; a series request opens nothing.
    final card = find.bySemanticsLabel(
      RegExp('^Booking request from James Wu'),
    );
    expect(t.getSemantics(card), isSemantics(isButton: true));
    handle.dispose();
  });
}
