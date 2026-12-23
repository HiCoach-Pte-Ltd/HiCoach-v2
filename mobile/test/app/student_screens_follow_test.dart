import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:hi_coach/core/push/push_phone.dart';

import '../support/fake_api.dart';
import '../support/fake_push.dart';
import '../support/parse_example.dart';

// What a student or parent has open follows what the coach, the other parent
// or HiCoach does (docs/requirements.md, Notifications, "What is on screen
// follows"): each screen is read again when a push says so, when the app comes
// back from the background and when they come back to it. What someone is in
// the middle of is in student_screens_keep_test.dart.

const _lesson = '00000000-0000-4000-8000-000000000041';
const _request = '00000000-0000-4000-8000-000000000042';
const _class = '00000000-0000-4000-8000-000000000501';
const _slug = 'daniel-reyes';
const _code = 'K7QM4-XP2RD';
const _api = '/api/v1/student';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

/// Each screen, what it is read from, and the example that answers.
final _screens = <(String, String, String, String)>[
  ('Home', Routes.studentHome, '$_api/home', 'home'),
  ('Lessons', Routes.studentLessons, '$_api/lessons', 'lessons'),
  ('Past lessons', Routes.studentHistory, _history, 'history'),
  (
    'a lesson',
    Routes.studentLesson(_lesson),
    '$_api/lessons/$_lesson',
    'lesson',
  ),
  (
    'a weekly request',
    Routes.studentWeeklyRequest(_request),
    '$_api/weekly_requests/$_request',
    'weekly_request',
  ),
  (
    'a class',
    Routes.studentClass(_class),
    '$_api/group_classes/$_class',
    'group_class',
  ),
  ('Messages', Routes.studentMessages, '$_api/chats', 'chats'),
  ('a chat', Routes.studentChat(_slug), '$_api/chats/$_slug', 'chat'),
  ('Your packages', Routes.studentPackages, '$_api/packages', 'packages'),
  ('Your card', Routes.studentCard, '$_api/card', 'card'),
  ('Payments', Routes.studentPayments, '$_api/payments', 'payments'),
  (
    'a payment to approve',
    Routes.studentLessonPayment(_lesson),
    '$_api/payments/lessons/$_lesson',
    'payment',
  ),
  ('Your children', Routes.studentChildren, '$_api/children', 'children'),
  ('Holidays', Routes.studentHolidays, '$_api/holidays', 'holidays'),
  ('Account', Routes.studentAccount, '$_api/account', 'account'),
  ('Find a coach', Routes.studentFind, _explore, 'explore'),
  (
    "a coach's page and times",
    Routes.studentBook(_slug),
    '$_api/coaches/$_slug/booking',
    'booking',
  ),
  (
    "a coach's packages",
    Routes.studentCoachPackages(_slug),
    '$_api/coaches/$_slug/packages',
    'coach_packages',
  ),
  (
    'a lesson the coach sent',
    Routes.studentLink(_code),
    '$_api/lesson_links/$_code',
    'lesson_link',
  ),
  (
    'a package the coach sent',
    Routes.studentPackageLink(_code),
    '$_api/package_links/$_code',
    'package_link',
  ),
  ('Notifications', Routes.studentNotices, '/api/v1/notifications', ''),
];

const _history = '$_api/lessons/history';
const _explore = '$_api/explore';

/// The coach moves a lesson. A lesson cancelled, a payment that failed and a
/// change by the other parent come on the same channel.
const _moves = PushNotice(
  kind: 'lesson_moved',
  address: '/my/lessons/$_lesson',
  channel: 'other',
  login: 'u1',
);

/// The coach asks to move one, which waits for an answer.
const _asksToMove = PushNotice(
  kind: 'reschedule_requested',
  address: '/my/lessons/$_lesson',
  channel: 'requests',
  login: 'u1',
);

/// HiCoach asks for a payment, on a page of hicoach.app.
const _paymentFailed = PushNotice(
  kind: 'payment_failed',
  address: 'https://hicoach.app/account/card',
  channel: 'reminders',
  login: 'u1',
);

const _writes = PushNotice(
  kind: 'chat_message',
  address: '/my/chat/$_slug',
  channel: 'messages',
  login: 'u1',
);

/// [reply] answers first; null leaves it to the examples.
TestApp _app({
  FakePushPhone? phone,
  ResponseBody? Function(RequestOptions)? reply,
}) => TestApp(
  token: 'saved',
  reply: (o) {
    if (reply?.call(o) case final own?) return own;
    for (final (_, _, path, example) in _screens) {
      if (o.path == path && o.method == 'GET' && example.isNotEmpty) {
        return jsonReply(200, _example('student_$example'));
      }
    }
    return switch (o.path) {
      '/api/v1/me' => jsonReply(200, {
        'user': userJson(sides: ['student']),
      }),
      '/api/v1/notifications' => jsonReply(200, _example('notifications')),
      '/api/v1/notifications/unread' ||
      '$_api/chats/unread' ||
      '$_api/chats/$_slug/read' => jsonReply(200, {'unread': 0}),
      _ => errorReply(404, 'not_found'),
    };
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

Future<void> awayAndBack(WidgetTester t) async {
  const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(t.binding.handleAppLifecycleStateChanged);
  await settle(t);
}

/// A screen read again behind what it shows asks for no frame meanwhile.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 1));
  }
}

int _asked(TestApp app, String path) => app.requestsTo('GET', path).length;

void main() {
  for (final (name, address, path, _) in _screens) {
    Future<void> readsAgain(
      WidgetTester t,
      TestApp app,
      Future<void> Function() happens,
    ) async {
      final before = _asked(app, path);
      expect(before, greaterThan(0), reason: 'opened');
      await happens();
      expect(_asked(app, path), before + 1);
      expect(t.takeException(), isNull);
    }

    // A chat message says nothing about a lesson, and the others nothing
    // about the chats. An open chat hears of it over its live connection, and
    // no notice is sent about a coach in Find a coach.
    for (final (what, notice) in [
      if (address == Routes.studentMessages)
        ('a message', _writes)
      else if (path != _explore && address != Routes.studentChat(_slug)) ...[
        ('a lesson moved', _moves),
        ('a request to move', _asksToMove),
        ('a payment that failed', _paymentFailed),
      ],
    ]) {
      _testPhone('$name is read again on a push about $what', (t) async {
        final phone = FakePushPhone(asked: true);
        final app = _app(phone: phone);
        await _open(t, app, address);
        await readsAgain(t, app, () async {
          phone.arrive(notice);
          await settle(t);
        });
      });
    }

    // Past lessons stay as they are: "A long list of past lessons stays where
    // it was scrolled to, and pulling down reads it again".
    if (path != _history) {
      _testPhone('$name is read again when the app comes back', (t) async {
        final app = _app();
        await _open(t, app, address);
        await readsAgain(t, app, () => awayAndBack(t));
      });
    }

    _testPhone('$name is read again on coming back to it', (t) async {
      final app = _app();
      await _open(t, app, address);
      await readsAgain(t, app, () async {
        final router = app.container.read(routerProvider);
        router.go(
          address == Routes.studentHome
              ? Routes.studentLessons
              : Routes.studentCalendar,
        );
        await t.pumpAndSettle();
        router.go(address);
        await t.pumpAndSettle();
      });
    });

    _testPhone('$name stays when it is read again with no connection', (
      t,
    ) async {
      var cut = false;
      final app = _app(
        reply: (o) => cut
            ? throw DioException.connectionError(
                requestOptions: o,
                reason: 'cut',
              )
            : null,
      );
      await _open(t, app, address);
      final words = _words(t);
      expect(words, isNotEmpty);
      cut = true;
      await awayAndBack(t);
      // Under the line that says how old it is.
      final [_, age, ...page] = _words(t);
      expect(age, startsWith('Last updated '));
      expect(page, words);
    });
  }

  group('how far down a list they are stays', () {
    _testPhone('the coaches shown', (t) async {
      final page = _example('student_explore');
      final coaches = (page['coaches'] as List).cast<Map<String, dynamic>>();
      Map<String, dynamic> named(String name) => {
        ...coaches.first,
        'name': name,
        'slug': name.toLowerCase(),
      };
      final app = _app(
        reply: (o) => switch ((o.path, '${o.queryParameters['page']}')) {
          (_explore, '2') => jsonReply(200, {
            ...page,
            'coaches': [named('Zoe')],
            'next_page': null,
          }),
          (_explore, _) => jsonReply(200, {
            ...page,
            'coaches': [named('Amy')],
            'next_page': 2,
          }),
          _ => null,
        },
      );
      await _open(t, app, Routes.studentFind);
      await t.tap(find.byKey(const ValueKey('find-coach-more')));
      await t.pumpAndSettle();
      expect(find.text('Zoe'), findsOneWidget);
      await awayAndBack(t);
      expect(find.text('Amy'), findsOneWidget);
      expect(find.text('Zoe'), findsOneWidget);
    });

    _testPhone('the past lessons shown, on a push', (t) async {
      final phone = FakePushPhone(asked: true);
      final page = _example('student_history');
      final month = (page['months'] as List).first as Map<String, dynamic>;
      final lesson = (month['lessons'] as List).first as Map<String, dynamic>;
      Map<String, dynamic> only(String id, String name, int? next) => {
        ...page,
        'months': [
          {
            ...month,
            'name': name,
            'lessons': [
              {...lesson, 'id': id},
            ],
          },
        ],
        'next_page': next,
      };
      final app = _app(
        phone: phone,
        reply: (o) => switch ((o.path, '${o.queryParameters['page']}')) {
          (_history, '2') => jsonReply(200, only('l2', 'October 2026', null)),
          (_history, _) => jsonReply(200, only('l1', 'November 2026', 2)),
          _ => null,
        },
      );
      await _open(t, app, Routes.studentHistory);
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(find.text('October 2026'), findsOneWidget);
      phone.arrive(_moves);
      await t.pumpAndSettle();
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('October 2026'), findsOneWidget);
    });
  });

  // The phone may have cut the live connection without the app hearing.
  group('an open chat, back from the background', () {
    const path = '$_api/chats/$_slug';
    final example = _example('student_chat');
    final messages = (example['messages'] as List).cast<Map<String, dynamic>>();
    Map<String, dynamic> said(String id, String text) => {
      ...messages.first,
      'id': id,
      'text': text,
    };

    _testPhone('shows what was written meanwhile, on a new connection, with '
        'the earlier messages and the words being typed kept', (t) async {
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
              if (written) said('m9', 'Court 5 instead'),
            ],
            'earlier': messages.first['id'],
          }),
          _ => null,
        },
      );
      await _open(t, app, Routes.studentChat(_slug));
      await t.tap(find.text('Earlier messages'));
      await t.pumpAndSettle();
      expect(find.text('Hi Daniel, first message'), findsOneWidget);
      await t.enterText(find.byType(EditableText), 'On our way');
      final opened = app.live.opened;

      written = true;
      await awayAndBack(t);
      expect(find.text('Court 5 instead'), findsOneWidget);
      expect(find.text('Hi Daniel, first message'), findsOneWidget);
      expect(find.text('On our way'), findsOneWidget);
      expect(app.live.opened, opened + 1);
      expect(app.live.listening, {example['conversation_id']});
      expect(app.requestsTo('POST', path), isEmpty);
    });

    _testPhone('listens again though it could not be read yet', (t) async {
      var cut = false;
      final app = _app(
        reply: (o) => cut && o.path == path
            ? throw DioException.connectionError(
                requestOptions: o,
                reason: 'cut',
              )
            : null,
      );
      await _open(t, app, Routes.studentChat(_slug));
      final opened = app.live.opened;
      cut = true;
      await awayAndBack(t);
      expect(app.live.opened, opened + 1);
      expect(app.live.listening, {example['conversation_id']});
    });
  });

  // Booked, moved or cancelled, with the answer lost: the lists behind the
  // screen must not go on as if nothing happened.
  for (final (name, address, path) in [
    ('Home', Routes.studentHome, '$_api/home'),
    ('Lessons', Routes.studentLessons, '$_api/lessons'),
    ('Your children', Routes.studentChildren, '$_api/children'),
    ('Holidays', Routes.studentHolidays, '$_api/holidays'),
  ]) {
    _testPhone('$name is read again when the answer to a change is lost', (
      t,
    ) async {
      final app = _app(
        reply: (o) => o.path != '$_api/lessons/$_lesson/cancel'
            ? null
            : throw DioException.receiveTimeout(
                timeout: const Duration(seconds: 15),
                requestOptions: o,
              ),
      );
      await _open(t, app, address);
      final before = _asked(app, path);
      Object? error;
      app.container
          .read(apiClientProvider)
          .post('$_api/lessons/$_lesson/cancel')
          .then((_) {})
          .catchError((Object e) {
            error = e;
          });
      await settle(t);
      expect(error, isA<ApiError>());
      expect(_asked(app, path), before + 1);
    });
  }
}

/// Every word on screen.
List<String> _words(WidgetTester t) => [
  for (final text in t.widgetList<RichText>(find.byType(RichText)))
    text.text.toPlainText(),
];
