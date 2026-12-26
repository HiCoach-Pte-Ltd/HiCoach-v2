import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/push/push_phone.dart';
import 'package:hi_coach/features/schedule/schedule_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/fake_push.dart';
import '../support/parse_example.dart';

// What a coach has open follows what the other side does (docs/requirements.md,
// Notifications, "What is on screen follows"): each screen is read again when
// a push says so, when the app comes back from the background and when the
// coach comes back to its tab.

const _lesson = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';
const _class = '2e2cf1ec-6a5a-5c0f-8c52-0d9f4c2c5a11';
const _learner = '9a4f1a52-7d0e-4c0b-9a51-0d4b7f2c1a77';
const _chat = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a01';
const _api = '/api/v1/coach';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

/// Each screen, and everything it shows is read from.
final _screens = <(String, String, List<String>)>[
  ('Home', Routes.home, ['$_api/home', '$_api/earnings_trend']),
  ('Schedule', Routes.schedule, ['$_api/schedule']),
  ('Requests', Routes.scheduleRequests, ['$_api/requests']),
  ('a lesson', Routes.lesson(_lesson), ['$_api/lessons/$_lesson']),
  ('a class', Routes.groupClass(_class), ['$_api/group_classes/$_class']),
  ('Students', Routes.students, ['$_api/students/overview']),
  ("a student's page", Routes.student(_learner), ['$_api/students/$_learner']),
  ('Students away', Routes.studentsAway, ['$_api/students_away']),
  ('Messages', Routes.messages, ['$_api/conversations']),
  ('Balance', Routes.wallet, ['$_api/wallet']),
  ('Your ID', Routes.settingsIdCheck, ['$_api/id_check']),
  ('Earnings', Routes.earnings, ['$_api/earnings', '$_api/income_statement']),
  ('Stats', Routes.stats, ['$_api/stats']),
  ('Packages and Links sent', Routes.settingsPackages, ['$_api/packages']),
  ('Notifications', Routes.notices, ['/api/v1/notifications']),
];

/// The student asks to move a lesson.
const _asksToMove = PushNotice(
  kind: 'reschedule_requested',
  address: '/schedule?show=requests',
  channel: 'requests',
  login: 'u1',
);

/// The student buys a package. A cancelled lesson and an accepted link come on
/// the same channel.
const _buys = PushNotice(
  kind: 'package_bought',
  address: '/wallet',
  channel: 'other',
  login: 'u1',
);

const _writes = PushNotice(
  kind: 'chat_message',
  address: '/messages/chat/$_chat',
  channel: 'messages',
  login: 'u1',
);

/// [reply] answers first; null leaves it to the examples.
TestApp _app({
  FakePushPhone? phone,
  bool alarm = false,
  ResponseBody? Function(RequestOptions)? reply,
}) => TestApp(
  token: 'saved',
  // Just after a quarter of an hour: the app reads its open screens again just
  // after each one (AppFrame), whatever the time a test runs.
  now: DateTime.utc(2026, 12, 12, 1),
  alarm: alarm,
  lastSide: InMemoryTokenStore()..write('coach'),
  reply: (o) =>
      reply?.call(o) ??
      switch (o.path) {
        '/api/v1/me' => jsonReply(200, {
          'user': userJson(sides: ['coach']),
        }),
        '$_api/home' => jsonReply(200, _example('coach_home')),
        '$_api/earnings_trend' => jsonReply(
          200,
          _example('coach_earnings_trend'),
        ),
        '$_api/schedule' => jsonReply(200, _example('coach_schedule')),
        '$_api/requests' => jsonReply(200, _example('coach_requests')),
        '$_api/lessons/$_lesson' => jsonReply(200, _example('coach_lesson')),
        '$_api/group_classes/$_class' => jsonReply(
          200,
          _example('coach_group_class'),
        ),
        '$_api/students/overview' => jsonReply(
          200,
          _example('coach_students_overview'),
        ),
        '$_api/students/$_learner' => jsonReply(200, _example('coach_student')),
        '$_api/students_away' => jsonReply(
          200,
          _example('coach_students_away'),
        ),
        '$_api/earnings' => jsonReply(200, _example('coach_earnings')),
        '$_api/income_statement' => jsonReply(
          200,
          _example('coach_income_statement'),
        ),
        '$_api/stats' => jsonReply(200, _example('coach_stats')),
        '$_api/lessons' => jsonReply(200, _example('coach_lessons')),
        '$_api/reviews' => jsonReply(200, _example('coach_reviews')),
        '$_api/conversations' => jsonReply(
          200,
          _example('coach_conversations'),
        ),
        '$_api/conversations/$_chat' => jsonReply(
          200,
          _example('coach_conversation'),
        ),
        '$_api/wallet' => jsonReply(200, _example('coach_wallet')),
        '$_api/id_check' => jsonReply(200, _example('coach_id_check')),
        '$_api/packages' => jsonReply(200, _example('coach_packages')),
        '$_api/promo_codes' => jsonReply(200, _example('coach_promo_codes')),
        '$_api/holidays' => jsonReply(200, _example('coach_holidays')),
        '$_api/student_holidays' => jsonReply(200, {'holidays': <Object?>[]}),
        '/api/v1/notifications' => jsonReply(200, _example('notifications')),
        '/api/v1/notifications/unread' ||
        '$_api/conversations/unread' => jsonReply(200, {'unread': 0}),
        _ => errorReply(404, 'not_found'),
      },
  overrides: [
    pushPhoneProvider.overrideWithValue(phone ?? FakePushPhone(asked: true)),
  ],
);

void _testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

Future<void> _open(WidgetTester t, TestApp app, String address) async {
  await app.pump(t);
  app.container.read(routerProvider).go(address);
  await t.pumpAndSettle();
}

Future<void> _awayAndBack(WidgetTester t) async {
  const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(t.binding.handleAppLifecycleStateChanged);
  await t.pumpAndSettle();
}

int _asked(TestApp app, String path) => app.requestsTo('GET', path).length;

const _changed = '$_api/lessons/$_lesson/cancellation';

/// The answer to [_changed] never comes.
ResponseBody? _loses(RequestOptions o) => o.path != _changed
    ? null
    : throw DioException.receiveTimeout(
        timeout: const Duration(seconds: 15),
        requestOptions: o,
      );

/// Sends [_changed], which fails.
Future<void> _change(WidgetTester t, TestApp app) async {
  Object? error;
  app.container.read(apiClientProvider).post(_changed).then((_) {}).catchError((
    Object e,
  ) {
    error = e;
  });
  await t.pumpAndSettle();
  expect(error, isA<ApiError>());
}

void main() {
  for (final (name, address, paths) in _screens) {
    Future<void> readsAgain(
      WidgetTester t,
      TestApp app,
      Future<void> Function() happens,
    ) async {
      final before = {for (final p in paths) p: _asked(app, p)};
      expect(before.values, everyElement(greaterThan(0)), reason: 'opened');
      await happens();
      for (final p in paths) {
        expect(_asked(app, p), greaterThan(before[p]!), reason: p);
      }
      expect(t.takeException(), isNull);
    }

    // A chat message says nothing about a lesson, and the others nothing
    // about the chats.
    for (final (what, notice) in [
      if (address == Routes.messages)
        ('a message', _writes)
      else ...[
        ('a request to move', _asksToMove),
        ('a package bought', _buys),
      ],
    ]) {
      _testPhone('$name is read again on a push about $what', (t) async {
        final phone = FakePushPhone(asked: true);
        final app = _app(phone: phone);
        await _open(t, app, address);
        await readsAgain(t, app, () async {
          phone.arrive(notice);
          await t.pumpAndSettle();
        });
      });
    }

    _testPhone('$name is read again when the app comes back', (t) async {
      final app = _app();
      await _open(t, app, address);
      await readsAgain(t, app, () => _awayAndBack(t));
    });

    // The server may have done it: a lesson cancelled so left the lesson's own
    // page only, and stayed on Schedule and Home.
    if (address != Routes.messages && address != Routes.notices) {
      _testPhone('$name is read again when the answer to a change is lost', (
        t,
      ) async {
        final app = _app(reply: _loses);
        await _open(t, app, address);
        await readsAgain(t, app, () => _change(t, app));
      });
    }

    _testPhone('$name is read again on coming back to it', (t) async {
      final app = _app();
      await _open(t, app, address);
      await readsAgain(t, app, () async {
        final router = app.container.read(routerProvider);
        router.go(Routes.settings);
        await t.pumpAndSettle();
        router.go(address);
        await t.pumpAndSettle();
      });
    });
  }

  // The lists a change is made on, which no push reads again.
  for (final (name, address, path) in [
    ('Promo codes', Routes.settingsPromoCodes, '$_api/promo_codes'),
    ('Your holidays', Routes.holidays, '$_api/holidays'),
    ("Students' holidays", Routes.holidayWho, '$_api/student_holidays'),
  ]) {
    _testPhone('$name is read again when the answer to a change is lost', (
      t,
    ) async {
      final app = _app(reply: _loses);
      await _open(t, app, address);
      final before = _asked(app, path);
      expect(before, greaterThan(0));
      await _change(t, app);
      expect(_asked(app, path), before + 1);
    });
  }

  // Nothing changed, so a court with bad signal isn't asked for more.
  for (final (why, reply) in <(String, ResponseBody? Function(RequestOptions))>[
    ('never left the phone', (o) => o.path == _changed ? offline(o) : null),
    (
      'was refused',
      (o) => o.path == _changed ? errorReply(409, 'not_cancellable') : null,
    ),
  ]) {
    _testPhone('Schedule is left alone when a change $why', (t) async {
      final app = _app(reply: reply);
      await _open(t, app, Routes.schedule);
      final before = _asked(app, '$_api/schedule');
      await _change(t, app);
      expect(_asked(app, '$_api/schedule'), before);
    });
  }

  _testPhone('Reviews is read again when a student leaves one', (t) async {
    final phone = FakePushPhone(asked: true);
    final app = _app(phone: phone);
    await _open(t, app, Routes.settingsReviews);
    final before = _asked(app, '$_api/reviews');
    phone.arrive(
      const PushNotice(
        kind: 'review_left',
        address: '/settings/reviews',
        channel: 'other',
        login: 'u1',
      ),
    );
    await t.pumpAndSettle();
    expect(_asked(app, '$_api/reviews'), before + 1);
  });

  _testPhone(
    'the cancelled lessons are read again when a student cancels one',
    (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(
        phone: phone,
        reply: (o) => o.path == '$_api/lessons'
            ? jsonReply(200, _example('coach_lessons'))
            : null,
      );
      await _open(t, app, Routes.schedule);
      await t.tap(find.text('Cancelled'));
      await t.pumpAndSettle();
      final before = _asked(app, '$_api/lessons');
      expect(before, greaterThan(0));
      phone.arrive(
        const PushNotice(
          kind: 'lesson_cancelled_by_student',
          address: '/lessons/$_lesson',
          channel: 'other',
          login: 'u1',
        ),
      );
      await t.pumpAndSettle();
      expect(_asked(app, '$_api/lessons'), before + 1);
    },
  );

  // Taking a request back sends the coach nothing: the app's own check of the
  // requests, once a minute, is what finds out.
  _testPhone('a request taken back changes the lesson that is open', (t) async {
    var takenBack = false;
    final app = _app(
      alarm: true,
      reply: (o) => takenBack && o.path == '$_api/requests'
          ? jsonReply(200, {..._example('coach_requests'), 'requests': []})
          : null,
    );
    await _open(t, app, Routes.lesson(_lesson));
    const path = '$_api/lessons/$_lesson';
    final before = _asked(app, path);

    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(_asked(app, path), before, reason: 'the same requests wait');

    takenBack = true;
    final requests = _asked(app, '$_api/requests');
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(_asked(app, path), before + 1);
    expect(_asked(app, '$_api/requests'), requests + 1);
  });

  // The app in a browser has no push: the mark that comes with the requests
  // once a minute says that something happened.
  group('the news mark that comes with the requests', () {
    /// The server's answers, with [mark] as its news mark now ('' for a server
    /// from before it) and [unread] notices.
    late String mark;
    late int unread;
    late bool offline;
    setUp(() {
      mark = 'one';
      unread = 0;
      offline = false;
    });

    TestApp server({FakePushPhone? phone, bool requestsWait = false}) => _app(
      alarm: true,
      phone: phone,
      reply: (o) => switch (o.path) {
        _ when offline => throw DioException.connectionError(
          requestOptions: o,
          reason: 'no connection',
        ),
        '$_api/requests' => jsonReply(
          200,
          {
            ..._example('coach_requests'),
            if (!requestsWait) 'requests': <Object>[],
            'news_mark': mark,
          }..removeWhere((_, v) => v == ''),
        ),
        '/api/v1/notifications/unread' => jsonReply(200, {
          'unread': unread,
          if (mark != '') 'news_mark': mark,
        }),
        _ => null,
      },
    );

    Future<void> aMinute(WidgetTester t) async {
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
    }

    for (final (name, address, paths) in _screens) {
      // Requests is what is asked for every minute.
      if (address == Routes.scheduleRequests) continue;
      // A chat message isn't a notice.
      if (address == Routes.messages) continue;
      _testPhone('$name is read again once when the mark changes, and only '
          'then', (t) async {
        final app = server();
        await _open(t, app, address);
        Map<String, int> asked() => {for (final p in paths) p: _asked(app, p)};
        final before = asked();
        await aMinute(t);
        expect(asked(), before, reason: 'nothing happened');

        mark = 'two';
        await aMinute(t);
        expect(asked(), {for (final p in paths) p: before[p]! + 1});
        await aMinute(t);
        expect(asked(), {for (final p in paths) p: before[p]! + 1});
        expect(t.takeException(), isNull);
      });
    }

    // Only these two are not among the screens a push reads again.
    for (final (name, address, tab, path) in [
      (
        'the list of completed lessons',
        Routes.schedule,
        'Completed',
        'lessons',
      ),
      ('Reviews', Routes.settingsReviews, null, 'reviews'),
    ]) {
      _testPhone('$name is read again when the mark changes, and only then', (
        t,
      ) async {
        final app = server();
        await _open(t, app, address);
        if (tab != null) {
          await t.tap(find.text(tab));
          await t.pumpAndSettle();
        }
        final before = _asked(app, '$_api/$path');
        expect(before, greaterThan(0));
        await aMinute(t);
        expect(_asked(app, '$_api/$path'), before);
        mark = 'two';
        await aMinute(t);
        expect(_asked(app, '$_api/$path'), before + 1);
      });
    }

    _testPhone('the bell counts it, and nothing pops up over the app', (
      t,
    ) async {
      final app = server(requestsWait: true);
      await _open(t, app, Routes.home);
      final alarm = find.byKey(const ValueKey('requests-alarm'));
      await t.tap(find.byKey(const ValueKey('alarm-close')));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Notifications, 1 unread'), findsNothing);

      mark = 'two';
      unread = 1;
      await aMinute(t);
      expect(find.bySemanticsLabel('Notifications, 1 unread'), findsOneWidget);
      expect(alarm, findsNothing, reason: 'the same requests wait');
      expect(find.byType(SnackBar), findsNothing);
    });

    _testPhone('a push about it is not followed by a second read', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = server(phone: phone);
      await _open(t, app, Routes.schedule);
      final before = _asked(app, '$_api/schedule');
      mark = 'two';
      phone.arrive(_buys);
      await t.pumpAndSettle();
      expect(_asked(app, '$_api/schedule'), before + 1);
      await aMinute(t);
      expect(_asked(app, '$_api/schedule'), before + 1);
      // And news without one still is.
      mark = 'three';
      await aMinute(t);
      expect(_asked(app, '$_api/schedule'), before + 2);
    });

    _testPhone('coming back from the background is not followed by a second '
        'read either', (t) async {
      final app = server();
      await _open(t, app, Routes.schedule);
      mark = 'two';
      await _awayAndBack(t);
      final before = _asked(app, '$_api/schedule');
      await aMinute(t);
      expect(_asked(app, '$_api/schedule'), before);
    });

    _testPhone('coming back with no connection reads the news once there is '
        'one', (t) async {
      final app = server();
      await _open(t, app, Routes.lesson(_lesson));
      offline = true;
      await _awayAndBack(t);
      // Longer than a failed read tries again by itself.
      await aMinute(t);
      await aMinute(t);
      mark = 'two';
      offline = false;
      final before = _asked(app, '$_api/lessons/$_lesson');
      await aMinute(t);
      expect(_asked(app, '$_api/lessons/$_lesson'), before + 1);
      await aMinute(t);
      expect(_asked(app, '$_api/lessons/$_lesson'), before + 1);
    });

    _testPhone('Requests read on its own leaves the others to the next check', (
      t,
    ) async {
      final app = server();
      await _open(t, app, Routes.lesson(_lesson));
      final before = _asked(app, '$_api/lessons/$_lesson');
      mark = 'two';
      app.container.invalidate(requestsProvider);
      await t.pumpAndSettle();
      expect(_asked(app, '$_api/lessons/$_lesson'), before);
      await aMinute(t);
      expect(_asked(app, '$_api/lessons/$_lesson'), before + 1);
    });

    _testPhone('a server that sends none works as before', (t) async {
      mark = '';
      final app = server();
      await _open(t, app, Routes.schedule);
      final before = _asked(app, '$_api/schedule');
      await aMinute(t);
      await aMinute(t);
      expect(_asked(app, '$_api/schedule'), before);
      expect(t.takeException(), isNull);
      // It starts to: the first one says nothing happened.
      mark = 'one';
      await aMinute(t);
      expect(_asked(app, '$_api/schedule'), before);
      mark = 'two';
      await aMinute(t);
      expect(_asked(app, '$_api/schedule'), before + 1);
    });

    _testPhone('a note typed and not saved stays', (t) async {
      final app = server();
      await _open(t, app, Routes.student(_learner));
      await t.enterText(find.byType(EditableText), 'Serve is better');
      final before = _asked(app, '$_api/students/$_learner');
      mark = 'two';
      await aMinute(t);
      expect(_asked(app, '$_api/students/$_learner'), before + 1);
      expect(find.text('Serve is better'), findsOneWidget);
    });

    _testPhone('an open sheet and the place on the page stay', (t) async {
      t.view.physicalSize = const Size(390, 700);
      final app = server();
      await _open(t, app, Routes.lesson(_lesson));
      final page = find.byType(Scrollable).first;
      await t.drag(page, const Offset(0, -150));
      await t.pumpAndSettle();
      final place = t.state<ScrollableState>(page).position.pixels;
      expect(place, greaterThan(0));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      final before = _asked(app, '$_api/lessons/$_lesson');
      mark = 'two';
      await aMinute(t);
      expect(_asked(app, '$_api/lessons/$_lesson'), before + 1);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(t.state<ScrollableState>(page).position.pixels, place);
    });
  });

  group('what the coach is in the middle of stays', () {
    _testPhone('a note typed and not saved, which still asks', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone: phone);
      await _open(t, app, Routes.student(_learner));
      await t.enterText(find.byType(EditableText), 'Serve is better');
      await t.pump();
      phone.arrive(_buys);
      await t.pumpAndSettle();
      await _awayAndBack(t);
      expect(find.text('Serve is better'), findsOneWidget);

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
    });

    _testPhone('a package being changed', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone: phone);
      await _open(t, app, Routes.packageNew);
      final weeks = find.descendant(
        of: find.byKey(const ValueKey('package-weeks')),
        matching: find.byType(EditableText),
      );
      await t.enterText(weeks, '33');
      final before = _asked(app, '$_api/packages');
      phone.arrive(_buys);
      await t.pumpAndSettle();
      expect(_asked(app, '$_api/packages'), before + 1);
      expect(t.widget<EditableText>(weeks).controller.text, '33');
    });

    _testPhone('the chats further down the list', (t) async {
      final list = _example('coach_conversations');
      final [first, second, third] = list['conversations'] as List;
      final app = _app(
        reply: (o) => switch ((o.path, o.queryParameters['page'])) {
          ('$_api/conversations', '2') => jsonReply(200, {
            ...list,
            // The second chat moved down a place meanwhile.
            'conversations': [second, third],
          }),
          ('$_api/conversations', _) => jsonReply(200, {
            ...list,
            'conversations': [first, second],
            'next_page': 2,
          }),
          _ => null,
        },
      );
      await _open(t, app, Routes.messages);
      expect(find.text('Priya Lim'), findsNothing);
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(find.text('Priya Lim'), findsOneWidget);
      expect(find.text('Marcus Tan'), findsOneWidget);

      await _awayAndBack(t);
      expect(find.text('Priya Lim'), findsOneWidget);
      expect(find.text('Marcus Tan'), findsOneWidget);
    });
  });

  group('an open chat, back from the background', () {
    const path = '$_api/conversations/$_chat';
    final example = _example('coach_conversation');
    final messages = (example['messages'] as List).cast<Map<String, dynamic>>();
    Map<String, dynamic> said(String id, String text) => {
      ...messages.first,
      'id': id,
      'text': text,
    };

    // The phone may have cut the live connection without the app hearing.
    _testPhone('shows what was written meanwhile, on a new connection, with '
        'the earlier messages kept', (t) async {
      var written = false;
      final app = _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', path) when o.queryParameters['before'] != null => jsonReply(
            200,
            {
              ...example,
              'messages': [said('m0', 'Hi Daniel, first message')],
              'earlier': null,
            },
          ),
          ('GET', path) => jsonReply(200, {
            ...example,
            'messages': [
              ...messages,
              if (written) said('m9', 'Running 5 minutes late'),
            ],
            'earlier': messages.first['id'],
          }),
          ('POST', '$path/read') => jsonReply(200, {'unread': 0}),
          _ => null,
        },
      );
      await _open(t, app, Routes.chat(_chat));
      await t.tap(find.text('Earlier messages'));
      await t.pumpAndSettle();
      expect(find.text('Hi Daniel, first message'), findsOneWidget);
      final opened = app.live.opened;

      written = true;
      await _awayAndBack(t);
      expect(find.text('Running 5 minutes late'), findsOneWidget);
      expect(find.text('Hi Daniel, first message'), findsOneWidget);
      expect(app.live.opened, opened + 1);
      expect(app.live.listening, {_chat});
    });
  });
}
