import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart' show unreadMessagesProvider;
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/format/sg_format.dart';
import 'package:hi_coach/core/push/push_phone.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/ink_band.dart';
import 'package:hi_coach/features/notices/notices.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/fake_push.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart' show slow;
import '../links/links_test.dart' show FakeSharing;

// The bell on Home and the list of notices (slice 8, piece 12). Every word
// is the server's (docs/api/examples/notifications.json); the phone is
// FakePushPhone, so a push arriving in front can be faked.

const _list = '/api/v1/notifications';
const _unread = '/api/v1/notifications/unread';
const _coachLesson = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';
const _studentLesson = '00000000-0000-4000-8000-000000000001';

/// The example list, with the second row opening the coach's lesson of the
/// coach_lesson example, and a fourth row on the student side.
Map<String, dynamic> _notices() {
  final json = readExample('notifications')! as Map<String, dynamic>;
  final rows = [
    for (final row in json['notifications'] as List)
      Map<String, dynamic>.from(row as Map),
  ];
  rows[1]['address'] = '/lessons/$_coachLesson';
  rows.add({
    'id': 'student-row',
    'recorded_at': '2026-12-10T09:00:00+08:00',
    'when': 'Thu',
    'title': "Leo's lesson is booked",
    'body': "Mei accepted Leo's lesson on Sat 19 Dec, 9:00 am.",
    'address': '/my/lessons/$_studentLesson',
    'side': 'student',
    'read': false,
  });
  return {...json, 'notifications': rows, 'unread': 3};
}

/// A signed-in login with [sides], on the side used [last]. [list] answers
/// the list, [unread] the bell; a row marked read leaves [left] unread.
TestApp _app({
  List<String> sides = const ['coach'],
  Side? last,
  bool web = false,
  FakePushPhone? phone,
  FutureOr<ResponseBody> Function(String? page)? list,
  int Function()? unread,
  int? unreadMessages,
  int left = 2,
  bool readFails = false,
  Map<String, dynamic>? home,
  FakeSharing? sharing,
}) => TestApp(
  token: 'tok',
  web: web,
  lastSide: InMemoryTokenStore()..write((last ?? Side.coach).name),
  fullScreenAsked: InMemoryTokenStore()..write('asked'),
  overrides: [
    pushPhoneProvider.overrideWithValue(phone ?? FakePushPhone(asked: true)),
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
  ],
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson(sides: sides)}),
    ('POST', '/api/v1/devices') => jsonReply(200, {'device': {}}),
    ('GET', '/api/v1/coach/home') => jsonReply(
      200,
      home ?? readExample('coach_home'),
    ),
    // The requests Home counts.
    ('GET', '/api/v1/coach/requests') => jsonReply(
      200,
      readExample('coach_requests'),
    ),
    ('GET', '/api/v1/coach/lessons/$_coachLesson') => jsonReply(
      200,
      readExample('coach_lesson'),
    ),
    ('GET', '/api/v1/student/home') => jsonReply(
      200,
      readExample('student_home'),
    ),
    ('GET', '/api/v1/student/lessons/$_studentLesson') => jsonReply(
      200,
      readExample('student_lesson'),
    ),
    ('GET', _unread) => jsonReply(200, {
      'unread': unread?.call() ?? 3,
      'unread_messages': ?unreadMessages,
    }),
    ('GET', _list) =>
      list?.call(o.queryParameters['page'] as String?) ??
          jsonReply(200, _notices()),
    ('POST', final path)
        when path.startsWith(_list) && path.endsWith('/read') =>
      readFails ? _failed() : jsonReply(200, {'unread': left}),
    _ => errorReply(404, 'not_found'),
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

String _at(TestApp app) =>
    app.container.read(routerProvider).state.uri.toString();

Side? _side(TestApp app) =>
    switch (app.container.read(sessionControllerProvider)) {
      SignedIn(:final side) => side,
      _ => null,
    };

Finder get _bell => find.byKey(const ValueKey('notice-bell'));
Finder _row(String id) => find.byKey(ValueKey('notice-$id'));
Finder get _dots => find.byKey(const ValueKey('notice-unread-dot'));

Future<void> _openList(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await t.tap(_bell);
  await t.pumpAndSettle();
}

/// Page 2, the last: one older notice.
ResponseBody _older() => jsonReply(200, {
  'notifications': [
    {
      ...(_notices()['notifications'] as List).first as Map<String, dynamic>,
      'id': 'older',
      'title': 'An older one',
    },
  ],
  'next_page': null,
  'unread': 3,
});

ResponseBody _failed() => jsonReply(500, {
  'error': {'code': 'server_error', 'message': 'Something went wrong.'},
});

void main() {
  group('the bell', () {
    testPhone('on the coach Home says how many are unread, to screen readers '
        'too, and opens the list', (t) async {
      final app = _app();
      await app.pump(t);
      expect(find.bySemanticsLabel('Notifications, 3 unread'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('notice-bell-count')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );

      await t.tap(_bell);
      await t.pumpAndSettle();
      expect(_at(app), Routes.notices);
      expect(find.text('Notifications'), findsOneWidget);
    });

    testPhone('the number stands beside the bell with large text', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _app().pump(t);
      final bell = t.getRect(
        find.descendant(of: _bell, matching: find.byType(Icon)),
      );
      final count = t.getRect(find.byKey(const ValueKey('notice-bell-count')));
      expect(count.overlaps(bell), isFalse);
      expect(count.right, lessThanOrEqualTo(t.getRect(_bell).right));
    });

    for (final (count, shown) in [(12, '12'), (99, '99'), (120, '99+')]) {
      testPhone('says $shown for $count unread', (t) async {
        await _app(unread: () => count).pump(t);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('notice-bell-count')),
            matching: find.text(shown),
          ),
          findsOneWidget,
        );
      });
    }

    testPhone('keeps its number when it can\'t be read again', (t) async {
      var fails = false;
      final app = _app(unread: () => fails ? throw StateError('no signal') : 3);
      await app.pump(t);
      fails = true;
      final asked = app.requestsTo('GET', _unread).length;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _unread).length, greaterThan(asked));
      expect(find.bySemanticsLabel('Notifications, 3 unread'), findsOneWidget);
    });

    testPhone('takes the number that comes with the list', (t) async {
      final app = _app(unread: () => 5);
      await _openList(t, app);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.home);
      expect(find.bySemanticsLabel('Notifications, 3 unread'), findsOneWidget);
    });

    testPhone('shows no number with nothing unread', (t) async {
      final app = _app(unread: () => 0);
      await app.pump(t);
      expect(find.bySemanticsLabel('Notifications'), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-bell-count')), findsNothing);
    });

    testPhone('on the student Home opens the same list on the student side', (
      t,
    ) async {
      final app = _app(sides: const ['student']);
      await app.pump(t);
      expect(_at(app), Routes.studentHome);
      expect(find.bySemanticsLabel('Notifications, 3 unread'), findsOneWidget);

      await t.tap(_bell);
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentNotices);
      expect(_row('student-row'), findsOneWidget);
    });

    testPhone('asks again when the app comes back to the front', (t) async {
      var count = 3;
      final app = _app(unread: () => count);
      await app.pump(t);
      final asked = app.requestsTo('GET', _unread).length;

      count = 5;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _unread).length, asked + 1);
      expect(find.bySemanticsLabel('Notifications, 5 unread'), findsOneWidget);
    });

    testPhone('asks again when a notice is pushed while the app is open, and '
        'not for a chat message, which is no notice', (t) async {
      var count = 3;
      final phone = FakePushPhone(asked: true);
      final app = _app(phone: phone, unread: () => count, unreadMessages: 7);
      await app.pump(t);
      final asked = app.requestsTo('GET', _unread).length;

      phone.arrive(
        const PushNotice(
          kind: 'chat_message',
          address: '/messages/chat/c1',
          channel: 'messages',
          login: 'u1',
        ),
      );
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _unread).length, asked);

      count = 4;
      phone.arrive(
        const PushNotice(kind: 'payout_paid', address: '/wallet', login: 'u1'),
      );
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _unread).length, asked + 1);
      expect(find.bySemanticsLabel('Notifications, 4 unread'), findsOneWidget);
      // The messages that come with it are the login's student side's.
      unawaited(app.container.read(unreadNoticesProvider.notifier).refresh());
      await t.pumpAndSettle();
      expect(app.container.read(unreadMessagesProvider), 0);
    });
  });

  group('the list', () {
    testPhone('shows the server\'s rows newest first, each with its title, '
        'when and words, unread ones marked by a dot and to screen readers', (
      t,
    ) async {
      final app = _app();
      await _openList(t, app);
      final rows = (_notices()['notifications'] as List)
          .cast<Map<String, dynamic>>();
      final tops = [
        for (final row in rows) t.getTopLeft(_row(row['id'] as String)).dy,
      ];
      expect(tops, [...tops]..sort());
      for (final row in rows) {
        final words = find.descendant(
          of: _row(row['id'] as String),
          matching: find.byType(Text),
        );
        expect(words.evaluate().map((e) => (e.widget as Text).data).toList(), [
          row['title'],
          row['when'],
          SgFormat.wholeTimes(row['body'] as String),
        ]);
      }
      // Three unread: the two coach rows at the top and the student row.
      expect(_dots, findsNWidgets(3));
      expect(
        find.descendant(of: _row(rows[2]['id'] as String), matching: _dots),
        findsNothing,
      );
      expect(find.bySemanticsLabel(RegExp('^Unread')), findsNWidgets(3));
    });

    testPhone('shows loading, then the rows', (t) async {
      final app = _app();
      await app.pump(t);
      final answer = Completer<void>();
      app.adapter.hold = answer.future;
      await t.tap(_bell);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);

      answer.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Loading'), findsNothing);
      expect(_dots, findsNWidgets(3));
    });

    testPhone('says when it failed, and Try again reads it again', (t) async {
      var fail = true;
      final app = _app(
        list: (_) => fail ? _failed() : jsonReply(200, _notices()),
      );
      await _openList(t, app);
      expect(find.text("Couldn't load your notifications."), findsOneWidget);

      fail = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text("Couldn't load your notifications."), findsNothing);
      expect(_dots, findsNWidgets(3));
    });

    testPhone('with nothing in 90 days says so', (t) async {
      final app = _app(
        list: (_) => jsonReply(200, {
          'notifications': <Object?>[],
          'next_page': null,
          'unread': 0,
        }),
      );
      await _openList(t, app);
      expect(find.text('No notifications in the last 90 days'), findsOneWidget);
      expect(
        find.text(
          'Changes to your lessons, and anything waiting for your answer, '
          'show here.',
        ),
        findsOneWidget,
      );
    });

    testPhone('shows the next page under the first with Show more', (t) async {
      final app = TestApp(
        token: 'tok',
        fullScreenAsked: InMemoryTokenStore()..write('asked'),
        overrides: [
          pushPhoneProvider.overrideWithValue(FakePushPhone(asked: true)),
        ],
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson()}),
          ('GET', '/api/v1/coach/home') => jsonReply(
            200,
            readExample('coach_home'),
          ),
          ('GET', _list) when o.queryParameters['page'] == '2' => jsonReply(
            200,
            {
              'notifications': [
                {
                  ...(_notices()['notifications'] as List).first
                      as Map<String, dynamic>,
                  'id': 'older',
                  'title': 'An older one',
                },
              ],
              'next_page': null,
              'unread': 3,
            },
          ),
          ('GET', _list) => jsonReply(200, {..._notices(), 'next_page': 2}),
          _ => errorReply(404, 'not_found'),
        },
      );
      await _openList(t, app);
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(find.text('An older one'), findsOneWidget);
      expect(find.text('Show more'), findsNothing);
    });

    testPhone('Show more pressed twice asks once, and the bell takes the '
        'number that comes with the page', (t) async {
      final app = _app(
        list: (page) => page == '2'
            ? jsonReply(200, {
                'notifications': <Object?>[],
                'next_page': null,
                'unread': 5,
              })
            : jsonReply(200, {..._notices(), 'next_page': 2}),
      );
      await _openList(t, app);
      final asked = app.requestsTo('GET', _list).length;
      final answer = slow(app);
      await t.tap(find.text('Show more'));
      await t.pump();
      await t.tap(find.text('Show more'), warnIfMissed: false);
      await t.pump();
      answer();
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _list), hasLength(asked + 1));
      expect(app.container.read(unreadNoticesProvider), 5);
    });

    testPhone('Show more is still there after a row was opened', (t) async {
      final app = _app(
        list: (_) => jsonReply(200, {..._notices(), 'next_page': 2}),
      );
      await _openList(t, app);
      final id = (_notices()['notifications'] as List)[1]['id'] as String;
      await t.tap(_row(id));
      await t.pumpAndSettle();
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(find.text('Show more'), findsOneWidget);
    });

    // The urgent notices open a page of hicoach.app.
    for (final (address, screens) in [
      (
        'https://hicoach.app/home/lessons/$_studentLesson',
        [Routes.studentLesson(_studentLesson)],
      ),
      (
        'https://hicoach.app/account/card?return_to=/g/K7QM4-XP2RD',
        [Routes.studentCard, Routes.studentClassLink('K7QM4-XP2RD')],
      ),
      // Not in the app: the browser, over the list.
      ('https://hicoach.app/account/pay/month/$_studentLesson', <String>[]),
    ]) {
      testPhone('Back after a row with $address returns to the list', (
        t,
      ) async {
        final notices = _notices();
        (notices['notifications'] as List).last['address'] = address;
        final sharing = FakeSharing();
        final app = _app(
          sides: const ['student'],
          list: (_) => jsonReply(200, notices),
          sharing: sharing,
        );
        await _openList(t, app);
        await t.tap(_row('student-row'));
        await t.pumpAndSettle();
        for (final screen in screens) {
          expect(_at(app), screen);
          app.container.read(routerProvider).pop();
          await t.pumpAndSettle();
        }
        expect(_at(app), Routes.studentNotices);
        expect(sharing.opened, [if (screens.isEmpty) Uri.parse(address)]);
      });
    }

    testPhone('Show more that fails says why, and can be pressed again', (
      t,
    ) async {
      var fail = true;
      final app = _app(
        list: (page) => page == '2'
            ? (fail ? _failed() : _older())
            : jsonReply(200, {..._notices(), 'next_page': 2}),
      );
      await _openList(t, app);
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(find.text('Something went wrong.'), findsOneWidget);
      expect(_dots, findsNWidgets(3));

      fail = false;
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(find.text('An older one'), findsOneWidget);
    });

    testPhone('a notice moved on to the next page by a newer one shows once', (
      t,
    ) async {
      final app = _app(
        list: (page) => jsonReply(200, {
          ..._notices(),
          'next_page': page == '2' ? null : 2,
        }),
      );
      await _openList(t, app);
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Show more'), findsNothing);
      expect(_row('student-row'), findsOneWidget);
    });

    testPhone('a row opened while the next page loads stays read', (t) async {
      final second = Completer<void>();
      Future<ResponseBody> page2() async {
        await second.future;
        return _older();
      }

      final app = _app(
        list: (page) => page == '2'
            ? page2()
            : jsonReply(200, {..._notices(), 'next_page': 2}),
      );
      await _openList(t, app);
      final id = (_notices()['notifications'] as List)[1]['id'] as String;
      await t.tap(find.text('Show more'));
      await t.pump();
      await t.tap(_row(id));
      await t.pumpAndSettle();
      expect(_at(app), Routes.lesson(_coachLesson));
      second.complete();
      await t.pumpAndSettle();
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(find.text('An older one'), findsOneWidget);
      expect(find.descendant(of: _row(id), matching: _dots), findsNothing);
    });

    testPhone('pulled down, it is read again', (t) async {
      var later = false;
      final app = _app(
        list: (_) => later ? _older() : jsonReply(200, _notices()),
      );
      await _openList(t, app);
      later = true;
      await t.fling(_row('student-row'), const Offset(0, 1200), 1500);
      await t.pumpAndSettle();
      expect(find.text('An older one'), findsOneWidget);
      expect(_row('student-row'), findsNothing);
    });

    testPhone('a next page asked for before the list was read again is '
        'asked for again, under the newer list', (t) async {
      // Page 2 answers only when told to, after the list was read again.
      final second = Completer<void>();
      Future<ResponseBody> page2() async {
        await second.future;
        return _older();
      }

      final app = _app(
        list: (page) => page == '2'
            ? page2()
            : jsonReply(200, {..._notices(), 'next_page': 2}),
      );
      await _openList(t, app);
      await t.tap(find.text('Show more'));
      await t.pump();
      // The app comes back to the front while page 2 is on its way, and the
      // list is read again before page 2 answers.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      second.complete();
      await t.pumpAndSettle();

      expect(
        app
            .requestsTo('GET', _list)
            .where((o) => o.queryParameters['page'] == '2'),
        hasLength(2),
      );
      expect(find.text('An older one'), findsOneWidget);
      expect(find.text('Show more'), findsNothing);
    });

    testPhone('Show more pressed while the list is read again brings the '
        'next page and the newer list', (t) async {
      Completer<void>? again;
      Future<ResponseBody> page1() async {
        if (again == null) {
          return jsonReply(200, {..._notices(), 'next_page': 2});
        }
        await again.future;
        final rows = _notices()['notifications'] as List;
        return jsonReply(200, {
          'notifications': [
            {...rows.first as Map, 'id': 'newer', 'title': 'A newer one'},
            ...rows,
          ],
          'next_page': 2,
          'unread': 4,
        });
      }

      final app = _app(list: (page) => page == '2' ? _older() : page1());
      await _openList(t, app);
      again = Completer<void>();
      app.container.invalidate(noticesProvider);
      await t.pump();
      await t.tap(find.text('Show more'));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      again.complete();
      await t.pumpAndSettle();
      expect(find.text('A newer one'), findsOneWidget);
      expect(find.text('An older one'), findsOneWidget);
    });

    testPhone('read again, the list keeps as many as were shown', (t) async {
      final app = _app(
        list: (page) => page == '2'
            ? _older()
            : jsonReply(200, {..._notices(), 'next_page': 2}),
      );
      await _openList(t, app);
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(find.text('An older one'), findsOneWidget);

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('An older one'), findsOneWidget);
      expect(find.text('Show more'), findsNothing);
    });

    testPhone('the bell on a Home that a notice opened over the list reads '
        'the list again', (t) async {
      final notices = _notices();
      (notices['notifications'] as List)[1]['address'] = Routes.home;
      final app = _app(list: (_) => jsonReply(200, notices));
      await _openList(t, app);
      final id = (notices['notifications'] as List)[1]['id'] as String;
      await t.tap(_row(id));
      await t.pumpAndSettle();
      expect(_at(app), Routes.home);
      final asked = app.requestsTo('GET', _list).length;

      await t.tap(_bell.last);
      await t.pumpAndSettle();
      expect(_at(app), Routes.notices);
      expect(app.requestsTo('GET', _list), hasLength(asked + 1));
    });

    // A tab's own screen has no Back: opened over the list it gets one.
    for (final (side, address) in [
      (Side.coach, Routes.home),
      (Side.coach, Routes.schedule),
      (Side.coach, Routes.scheduleRequests),
      (Side.coach, Routes.wallet),
      (Side.student, Routes.studentHome),
      (Side.student, Routes.studentLessons),
    ]) {
      for (final width in const [390.0, 1280.0]) {
        testPhone('Back on $address, opened from a row, returns to the list '
            'at ${width.round()} wide', (t) async {
          t.view.physicalSize = Size(width, 2400);
          final notices = _notices();
          final row = (notices['notifications'] as List)[1] as Map;
          row['address'] = address;
          final app = _app(
            sides: [side.name],
            last: side,
            list: (_) => jsonReply(200, notices),
          );
          await app.pump(t);
          final back = find.byTooltip('Back');
          expect(back, findsNothing, reason: 'Home as a tab');
          final list = side == Side.coach
              ? Routes.notices
              : Routes.studentNotices;
          await t.tap(_bell);
          await t.pumpAndSettle();
          await t.tap(_row(row['id'] as String));
          await t.pumpAndSettle();
          expect(_at(app), address);
          if (address == Routes.schedule) {
            final arrow = find.descendant(
              of: back,
              matching: find.byType(Icon),
            );
            expect(
              t.getTopLeft(arrow).dx,
              t
                  .getTopLeft(
                    find.descendant(
                      of: find.byType(HcInkBand),
                      matching: find.text('Schedule'),
                    ),
                  )
                  .dx,
              reason: 'in line with the title',
            );
          }

          await t.tap(back);
          await t.pumpAndSettle();
          expect(_at(app), list);

          // The tab opened as a tab has none.
          app.container.read(routerProvider).go(address);
          await t.pumpAndSettle();
          expect(back, findsNothing);
        });
      }
    }

    testPhone('is read again when the app comes back to the front', (t) async {
      final app = _app();
      await _openList(t, app);
      final asked = app.requestsTo('GET', _list).length;

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _list), hasLength(asked + 1));
      expect(_dots, findsNWidgets(3));
    });

    testPhone('a row the server didn\'t mark read shows unread again, and the '
        'bell asks for its number again', (t) async {
      final app = _app(readFails: true);
      await _openList(t, app);
      final id = (_notices()['notifications'] as List)[1]['id'] as String;
      final lists = app.requestsTo('GET', _list).length;
      final bells = app.requestsTo('GET', _unread).length;

      await t.tap(_row(id));
      await t.pumpAndSettle();
      expect(_at(app), Routes.lesson(_coachLesson));
      expect(t.takeException(), isNull);
      expect(app.requestsTo('GET', _list), hasLength(lists + 1));
      expect(app.requestsTo('GET', _unread), hasLength(bells + 1));

      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(find.descendant(of: _row(id), matching: _dots), findsOneWidget);
      expect(_dots, findsNWidgets(3));
      expect(app.container.read(unreadNoticesProvider), 3);
    });

    testPhone('a row of the side in use opens its screen over the list, is '
        'marked read, and the bell takes the server\'s new number', (t) async {
      final app = _app();
      await _openList(t, app);
      final id = (_notices()['notifications'] as List)[1]['id'] as String;

      await t.tap(_row(id));
      await t.pumpAndSettle();
      expect(_at(app), Routes.lesson(_coachLesson));
      expect(app.requestsTo('POST', '$_list/$id/read'), hasLength(1));

      // Back returns to the list, where the row shows read.
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(_at(app), Routes.notices);
      expect(find.descendant(of: _row(id), matching: _dots), findsNothing);
      expect(_dots, findsNWidgets(2));
      expect(app.container.read(unreadNoticesProvider), 2);

      // A read row opens again without telling the server twice.
      await t.tap(_row(id));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '$_list/$id/read'), hasLength(1));
    });

    testPhone('a row of the other side switches side first, then opens it', (
      t,
    ) async {
      final app = _app(sides: const ['coach', 'student']);
      await _openList(t, app);
      expect(_side(app), Side.coach);

      await t.tap(_row('student-row'));
      await t.pumpAndSettle();
      expect(_side(app), Side.student);
      expect(_at(app), Routes.studentLesson(_studentLesson));
      expect(app.requestsTo('POST', '$_list/student-row/read'), hasLength(1));
    });

    testPhone('a number asked for before a row was read is asked for again', (
      t,
    ) async {
      final app = _app();
      await _openList(t, app);
      final id = (_notices()['notifications'] as List)[1]['id'] as String;
      final reply = app.adapter.reply;
      final late = Completer<void>();
      app.adapter.reply = (o) async {
        if (o.method != 'GET' || o.path != _unread) return reply(o);
        if (late.isCompleted) return jsonReply(200, {'unread': 2});
        await late.future;
        return jsonReply(200, {'unread': 3});
      };
      unawaited(app.container.read(unreadNoticesProvider.notifier).refresh());
      await t.pump();
      await t.tap(_row(id));
      await t.pumpAndSettle();
      expect(app.container.read(unreadNoticesProvider), 2);
      late.complete();
      await t.pumpAndSettle();
      expect(app.container.read(unreadNoticesProvider), 2);
    });

    testPhone('a next page asked for before a row was read does not put its '
        'number back', (t) async {
      final app = _app(
        list: (page) => page == '2'
            ? _older()
            : jsonReply(200, {..._notices(), 'next_page': 2}),
      );
      await _openList(t, app);
      final id = (_notices()['notifications'] as List)[1]['id'] as String;
      final reply = app.adapter.reply;
      final late = Completer<void>();
      app.adapter.reply = (o) async {
        if (o.queryParameters['page'] == '2') await late.future;
        return reply(o);
      };
      await t.tap(find.text('Show more'));
      await t.pump();
      await t.tap(_row(id));
      await t.pumpAndSettle();
      expect(app.container.read(unreadNoticesProvider), 2);
      late.complete();
      await t.pumpAndSettle();
      expect(app.container.read(unreadNoticesProvider), 2);
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(find.text('An older one'), findsOneWidget);
    });

    testPhone('a list asked for while a row is being marked read does not show '
        'it unread again', (t) async {
      final app = _app();
      await _openList(t, app);
      final id = (_notices()['notifications'] as List)[1]['id'] as String;
      final reply = app.adapter.reply;
      final marked = Completer<void>();
      final listed = Completer<void>();
      var asked = 0;
      app.adapter.reply = (o) async {
        if (o.path == '$_list/$id/read') await marked.future;
        if (o.method != 'GET' || o.path != _list) return reply(o);
        if (asked++ == 0) {
          await listed.future;
          return jsonReply(200, _notices());
        }
        final now = _notices();
        (now['notifications'] as List)[1]['read'] = true;
        return jsonReply(200, {...now, 'unread': 2});
      };
      await t.tap(_row(id));
      await t.pump();
      app.container.invalidate(noticesProvider);
      await t.pump();
      marked.complete();
      await t.pumpAndSettle();
      listed.complete();
      await t.pumpAndSettle();
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(find.descendant(of: _row(id), matching: _dots), findsNothing);
      expect(app.container.read(unreadNoticesProvider), 2);
    });

    testPhone(
      'a list asked for before a row was read does not show it unread again',
      (t) async {
        final app = _app();
        await _openList(t, app);
        final id = (_notices()['notifications'] as List)[1]['id'] as String;
        final reply = app.adapter.reply;
        var asked = 0;
        final late = Completer<void>();
        app.adapter.reply = (o) async {
          if (o.method != 'GET' || o.path != _list) return reply(o);
          if (asked++ == 0) {
            await late.future;
            return jsonReply(200, _notices());
          }
          final now = _notices();
          (now['notifications'] as List)[1]['read'] = true;
          return jsonReply(200, {...now, 'unread': 2});
        };
        app.container.invalidate(noticesProvider);
        await t.pump();
        await t.tap(_row(id));
        await t.pumpAndSettle();
        late.complete();
        await t.pumpAndSettle();
        app.container.read(routerProvider).pop();
        await t.pumpAndSettle();
        expect(find.descendant(of: _row(id), matching: _dots), findsNothing);
        expect(app.container.read(unreadNoticesProvider), 2);
      },
    );

    testPhone('works in the browser, which has no push', (t) async {
      final app = _app(web: true);
      await _openList(t, app);
      expect(_dots, findsNWidgets(3));
      final id = (_notices()['notifications'] as List)[1]['id'] as String;
      await t.tap(_row(id));
      await t.pumpAndSettle();
      expect(_at(app), Routes.lesson(_coachLesson));
    });
  });

  testWidgets('at twice the text size the coach header, with the greeting '
      'under the bell, and the list still fit', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

    // A new coach's Home, so only the header and the empty cards show: the
    // money band's and the lesson cards' own fit at 2x is not this piece's.
    final home = readExample('coach_home')! as Map<String, dynamic>;
    final coach = _app(
      home: {
        ...home,
        'today': {
          ...home['today'] as Map<String, dynamic>,
          'lessons': <Object?>[],
          'group_classes': <Object?>[],
          'next_lesson': null,
          'next_class': null,
        },
        'students': null,
        'money': {
          ...home['money'] as Map<String, dynamic>,
          'wallet_cents': 0,
          'pending_cents': 0,
        },
        'month': {
          ...home['month'] as Map<String, dynamic>,
          'earned_cents': null,
        },
      },
    );
    await coach.pump(t);
    expect(t.takeException(), isNull);
    // Wider than 48: the number stands beside it.
    expect(t.getSize(_bell).height, 48);
    expect(t.getSize(_bell).width, greaterThan(48));
    final greeting = find.textContaining('Daniel');
    expect(t.getTopLeft(greeting).dy, greaterThan(t.getBottomLeft(_bell).dy));
    await t.tap(_bell);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(_dots, findsWidgets);
  });

  testWidgets('at twice the text size the student Home still fits', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

    final student = _app(sides: const ['student']);
    await student.pump(t);
    expect(t.takeException(), isNull);
    expect(_bell, findsOneWidget);
  });
}
