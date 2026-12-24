import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter/widgets.dart' show Size, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart' show serverHostProvider;
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/push/push_phone.dart';

import '../support/coach_screens.dart';
import '../support/fake_api.dart';
import '../support/fake_push.dart';
import '../support/student_screens.dart';

// The phone closed HiCoach in the background, and a notice or a hicoach.app
// link starts it again. Each opens its page, freshly read, and nothing pressed
// before is sent again.

const _id = '00000000-0000-4000-8000-000000000001';
const _code = 'K7QM4-XP2RD';

/// What the server's notices open (backend/app/services/push, reminders).
const _coachNotices = {
  '/schedule?show=requests',
  '/schedule',
  '/lessons/$_id',
  '/classes/$_id',
  '/messages/chat/$_id',
  '/holiday/students-away?period=2026-12',
  '/wallet',
  '/briefing?date=2026-12-12',
  '/settings/calendar',
  '/settings/reviews',
  '/settings/whatsapp-number',
};
const _studentNotices = {
  '/my/home',
  '/my/lessons',
  '/my/lessons/$_id',
  '/my/lessons/$_id/disagreement',
  '/my/classes/$_id',
  '/my/weeks/$_id',
  '/my/packages',
  '/my/package-links/$_code',
  '/my/coaches/daniel-reyes/book?length=60',
  '/my/chat/daniel-reyes',
  '/my/account/calendar',
  '/my/account/children',
  '/my/account/holidays',
  '/my/account/whatsapp-number',
};

/// The money pages, and the request that must be made each time.
const _moneyNotices = {
  'https://hicoach.app/account/card': (Routes.studentCard, 'card'),
  'https://hicoach.app/account/pay/$_id': (
    '/my/payments/lessons/$_id',
    'payments/lessons/$_id',
  ),
  'https://hicoach.app/account/pay/class/$_id': (
    '/my/payments/class_places/$_id',
    'payments/class_places/$_id',
  ),
  'https://hicoach.app/p/$_code': (
    '/my/package-links/$_code',
    'package_links/$_code',
  ),
};

const _links = {
  '/daniel-reyes': '/my/coaches/daniel-reyes/book',
  '/l/$_code': '/my/links/$_code',
  '/p/$_code': '/my/package-links/$_code',
  '/g/$_code': '/my/classes/$_code',
  '/lessons': '/my/lessons',
  '/home/history': '/my/lessons?show=history',
  '/home/lessons/$_id': '/my/lessons/$_id',
  '/home/lessons/$_id/move': '/my/lessons/$_id/move',
  '/home/lessons/$_id/weather': '/my/lessons/$_id/weather',
  '/home/lessons/$_id/no-show': '/my/lessons/$_id/no_show',
  '/home/lessons/$_id/disagree': '/my/lessons/$_id/disagreement',
  '/home/requests/$_id': '/my/requests/$_id',
  '/home/weeks/$_id': '/my/weeks/$_id',
  '/messages': '/my/messages',
  '/chat/daniel-reyes': '/my/chat/daniel-reyes',
  '/account': '/my/account',
  '/account/children': '/my/account/children',
  '/account/holidays': '/my/account/holidays',
  '/account/calendar': '/my/account/calendar',
  '/explore': '/my/find',
};

const _waits = 'Your link opens once you sign in.';

PushNotice _notice(String address) => PushNotice(
  kind: 'lesson_changed',
  address: address,
  channel: 'lessons',
  login: 'u1',
);

String _at(TestApp app) =>
    app.container.read(routerProvider).state.uri.toString();

String _path(TestApp app) => Uri.parse(_at(app)).path;

/// Where Android's Back leaves the app (docs/requirements.md).
const _tabs = {
  Routes.home,
  Routes.schedule,
  Routes.messages,
  Routes.wallet,
  Routes.studentHome,
  Routes.studentLessons,
  Routes.studentMessages,
  Routes.studentAccount,
};

/// What was sent: anything but reading, marking read and this phone's token.
Iterable<String> _sent(TestApp app) => app.adapter.requests
    .where((o) => o.method != 'GET' && !o.path.endsWith('/read'))
    .where((o) => o.path != '/api/v1/devices')
    .map((o) => '${o.method} ${o.path}');

void _loaded(TestApp app) {
  expect(find.text('Try again'), findsNothing);
  expect(find.textContaining("Couldn't load"), findsNothing);
  expect(find.textContaining('test message for'), findsNothing);
  expect(_sent(app), isEmpty);
}

/// Android's Back.
Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
      await body(t);
    });

void main() {
  TestApp started(
    String address, {
    required bool student,
    bool Function()? online,
  }) => (student ? studentAppWith : coachAppWith)(
    (RequestOptions o) => online?.call() ?? true ? null : offline(o),
    android: true,
    overrides: [
      pushPhoneProvider.overrideWithValue(
        FakePushPhone(openedBy: _notice(address)),
      ),
      serverHostProvider.overrideWithValue('staging.example.run.app'),
    ],
  );

  group('a notice starts the app', () {
    for (final (student, addresses) in [
      (false, _coachNotices),
      (true, _studentNotices),
    ]) {
      for (final address in addresses) {
        testPhone('at $address, and Back goes to its tab', (t) async {
          final app = started(address, student: student);
          await app.pump(t);
          expect(_at(app), address);
          _loaded(app);
          for (var i = 0; i < 3 && !_tabs.contains(_path(app)); i++) {
            await _back(t);
          }
          expect(_tabs, contains(_path(app)));
        });
      }
    }

    for (final MapEntry(key: address, value: (screen, asked))
        in _moneyNotices.entries) {
      testPhone('at $screen, which asks the server first', (t) async {
        final app = started(address, student: true);
        await app.pump(t);
        expect(_at(app), screen);
        _loaded(app);
        expect(app.requestsTo('GET', '/api/v1/student/$asked'), isNotEmpty);
      });

      testPhone('at $screen with no signal: nothing to pay from before, and '
          'it loads once the signal is back', (t) async {
        var online = false;
        final app = started(address, student: true, online: () => online);
        await app.lastLogin.write(
          '{"id":"u1","name":"Lisa Moh","roles":["student"],'
          '"sides":["student"],"whatsapp_number":"+6591234567",'
          '"name_needed":false,"parent_question":null,"has_password":false}',
        );
        await app.pump(t);
        expect(_at(app), screen);
        expect(find.textContaining(r'Pay S$'), findsNothing);
        expect(find.text('Try again'), findsOneWidget);
        online = true;
        await t.tap(find.text('Try again'));
        await t.pumpAndSettle();
        _loaded(app);
      });
    }
  });

  group('a link starts the app', () {
    for (final MapEntry(key: path, value: screen) in _links.entries) {
      testPhone('$path at $screen', (t) async {
        t.platformDispatcher.defaultRouteNameTestValue =
            'https://hicoach.app$path';
        final app = studentAppWith((_) => null, android: true);
        await app.pump(t);
        expect(_at(app), screen);
        _loaded(app);
      });
    }
  });

  group('a link opened while signed out', () {
    final opened = DateTime.utc(2026, 12, 12, 0, 45);

    TestApp signedOut({DateTime? now}) => studentAppWith(
      (o) => o.method == 'POST' && o.path == '/api/v1/sessions/google'
          ? jsonReply(201, sessionJson(sides: ['student']))
          : null,
      token: null,
      android: true,
      now: now ?? opened,
    );

    /// Taps the link signed out, and the phone closes the app: what it kept.
    Future<String?> tapThenClosed(WidgetTester t, String path) async {
      t.platformDispatcher.defaultRouteNameTestValue =
          'https://hicoach.app$path';
      final app = signedOut();
      await app.pump(t);
      expect(find.text(_waits), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      t.platformDispatcher.clearDefaultRouteNameTestValue();
      return app.waitingLink.read();
    }

    Future<void> signIn(WidgetTester t) async {
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
    }

    testPhone('still opens when the phone closed the app before the sign-in, '
        'once', (t) async {
      final kept = await tapThenClosed(t, '/p/$_code');
      final app = signedOut(now: opened.add(const Duration(minutes: 20)));
      await app.waitingLink.write(kept!);
      await app.pump(t);
      expect(find.text(_waits), findsOneWidget);
      await signIn(t);
      expect(_at(app), '/my/package-links/$_code');
      expect(_sent(app), ['POST /api/v1/sessions/google']);
      expect(await app.waitingLink.read(), isNull);
    });

    testPhone('is forgotten after an hour', (t) async {
      final kept = await tapThenClosed(t, '/p/$_code');
      final app = signedOut(now: opened.add(const Duration(minutes: 61)));
      await app.waitingLink.write(kept!);
      await app.pump(t);
      expect(find.text(_waits), findsNothing);
      expect(await app.waitingLink.read(), isNull);
      await signIn(t);
      expect(_at(app), Routes.studentHome);
    });

    testPhone('gives way to a newer link', (t) async {
      final kept = await tapThenClosed(t, '/p/$_code');
      t.platformDispatcher.defaultRouteNameTestValue =
          'https://hicoach.app/daniel-reyes';
      final app = signedOut(now: opened.add(const Duration(minutes: 5)));
      await app.waitingLink.write(kept!);
      await app.pump(t);
      expect(await app.waitingLink.read(), contains('daniel-reyes'));
      await signIn(t);
      expect(_at(app), '/my/coaches/daniel-reyes/book');
      expect(await app.waitingLink.read(), isNull);
    });

    testPhone('is gone once it has opened, for whoever signs in next', (
      t,
    ) async {
      final kept = await tapThenClosed(t, '/p/$_code');
      final app = signedOut();
      await app.waitingLink.write(kept!);
      await app.pump(t);
      await signIn(t);
      unawaited(
        app.container.read(sessionControllerProvider.notifier).signOut(),
      );
      await t.pumpAndSettle();
      expect(find.text(_waits), findsNothing);
      await signIn(t);
      expect(_at(app), Routes.studentHome);
    });
  });
}
