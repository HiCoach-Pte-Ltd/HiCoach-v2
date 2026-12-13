import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/widgets.dart' show RouteInformation, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show UncontrolledProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/web_links.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/sharing/sharing.dart';

import '../features/links/links_test.dart' show FakeSharing;
import '../support/fake_api.dart';
import '../support/parse_example.dart';

// Links that open the app (spec, "Deep links"; piece 7 of the student side):
// the hicoach.app page a person is sent to opens the app's screen for it, or
// the browser when the app doesn't show that page. Lisa is a parent on the
// student side; Daniel Reyes is her daughter's coach.

const _lesson = '00000000-0000-4000-8000-000000000001';

/// Every page the app shows, and the screen it opens.
const _mapped = {
  '/daniel-reyes': '/my/coaches/daniel-reyes/book',
  '/daniel-reyes/custom': '/my/coaches/daniel-reyes/book',
  '/l/K7QM4-XP2RD': '/my/links/K7QM4-XP2RD',
  '/l/k7qm4xp2rd': '/my/links/k7qm4xp2rd',
  '/home': '/my/home',
  '/lessons': '/my/lessons',
  '/home/history': '/my/lessons?show=history',
  '/home/lessons/$_lesson': '/my/lessons/$_lesson',
  '/home/lessons/$_lesson/cancel': '/my/lessons/$_lesson',
  '/home/lessons/$_lesson/move': '/my/lessons/$_lesson/move',
  '/home/lessons/$_lesson/weather': '/my/lessons/$_lesson/weather',
  '/home/lessons/$_lesson/no-show': '/my/lessons/$_lesson/no_show',
  '/home/lessons/$_lesson/disagree': '/my/lessons/$_lesson/disagreement',
  '/home/lessons/$_lesson/disagree/files': '/my/lessons/$_lesson/disagreement',
  '/home/requests/$_lesson': '/my/requests/$_lesson',
  '/home/weeks/$_lesson': '/my/weeks/$_lesson',
  '/messages': '/my/messages',
  '/chat/daniel-reyes': '/my/chat/daniel-reyes',
  '/account': '/my/account',
  '/account/children': '/my/account/children',
  '/account/holidays': '/my/account/holidays',
  '/account/calendar': '/my/account/calendar',
  '/sign-in': '/home',
};

/// Pages the app doesn't show (paying, the card, a package, joining a class,
/// a parent's invitation, the website), and addresses in the wrong shape.
const _browser = [
  '/p/K7QM4-XP2RD',
  '/g/K7QM4-XP2RD',
  '/account/card',
  '/account/pay/$_lesson',
  '/parent/K7QM4-XP2RD',
  '/emails/stop/abc',
  '/explore',
  '/privacy',
  '/terms',
  '/get',
  '/',
  '/home/lessons/42',
  '/home/lessons/$_lesson/somewhere',
  '/Daniel-Reyes',
  '/daniel--reyes',
  '/daniel-reyes/money',
  '/l/K7QM4',
  '/chat/home',
];

Uri _link(String path) => Uri.parse('https://hicoach.app$path');

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// Lisa's phone, [signedIn] or not, on the [sides] she has. Pages that
/// hicoach.app shows instead open into [sharing].
TestApp _app({
  bool signedIn = true,
  List<String> sides = const ['student'],
  FakeSharing? sharing,
  bool android = false,
}) => TestApp(
  token: signedIn ? 'tok' : null,
  android: android,
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  reply: (o) => _reply(o, sides),
);

ResponseBody _reply(RequestOptions o, List<String> sides) => switch ((
  o.method,
  o.path,
)) {
  ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson(sides: sides)}),
  ('POST', '/api/v1/sessions/google') => jsonReply(
    201,
    sessionJson(sides: sides),
  ),
  ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
  ('GET', '/api/v1/student/coaches/daniel-reyes/booking') => jsonReply(
    200,
    _example('booking'),
  ),
  ('GET', '/api/v1/student/lesson_links/K7QM4-XP2RD') => jsonReply(
    200,
    _example('lesson_link'),
  ),
  ('GET', '/api/v1/coach/home') => jsonReply(200, readExample('coach_home')),
  ('GET', '/api/v1/coach/requests') => jsonReply(200, {
    'requests': <Object?>[],
  }),
  _ => errorReply(404, 'not_found'),
};

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

String _at(TestApp app) =>
    app.container.read(routerProvider).state.uri.toString();

/// The phone hands the running app a hicoach.app link (a tap in WhatsApp).
Future<void> _tapLink(WidgetTester t, TestApp app, String path) async {
  await app.container
      .read(routerProvider)
      .routeInformationProvider
      .didPushRouteInformation(RouteInformation(uri: _link(path)));
  await t.pumpAndSettle();
}

Future<void> _signInWithGoogle(WidgetTester t) async {
  await t.tap(find.text('Continue with Google'));
  await t.pumpAndSettle();
}

void main() {
  group('which screen a hicoach.app page opens', () {
    for (final MapEntry(key: path, value: screen) in _mapped.entries) {
      test('$path opens $screen', () {
        expect(appScreenFor(_link(path)), screen);
      });
    }

    for (final path in _browser) {
      test('$path opens in the browser', () {
        expect(appScreenFor(_link(path)), isNull);
      });
    }

    test('only hicoach.app addresses are its links', () {
      expect(isWebLink(_link('/daniel-reyes')), isTrue);
      expect(isWebLink(Uri.parse('http://hicoach.app/home')), isTrue);
      expect(isWebLink(Uri.parse('https://www.hicoach.app/home')), isFalse);
      expect(isWebLink(Uri.parse('https://coach.hicoach.app/home')), isFalse);
      expect(isWebLink(Uri.parse('https://example.com/daniel-reyes')), isFalse);
      expect(isWebLink(Uri.parse('/daniel-reyes')), isFalse);
    });
  });

  group('signed in on the student side', () {
    testPhone("Daniel's booking page opens the booking screen", (t) async {
      final app = _app();
      await app.pump(t);
      await _tapLink(t, app, '/daniel-reyes?length=90');
      expect(_at(app), '/my/coaches/daniel-reyes/book');
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
    });

    testPhone('a lesson link opens the lesson Daniel sent', (t) async {
      final app = _app();
      await app.pump(t);
      await _tapLink(t, app, '/l/K7QM4-XP2RD');
      expect(_at(app), '/my/links/K7QM4-XP2RD');
      expect(find.text("Chloe's serve with Daniel Reyes"), findsWidgets);
    });

    testPhone('History opens the Lessons tab on History', (t) async {
      final app = _app();
      await app.pump(t);
      await _tapLink(t, app, '/home/history');
      expect(_at(app), Routes.studentHistory);
    });

    testPhone('a page the app does not show opens in the browser, and the '
        'app stays where it was', (t) async {
      final sharing = FakeSharing();
      final app = _app(sharing: sharing);
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentMessages);
      await t.pumpAndSettle();

      await _tapLink(t, app, '/account/card');
      expect(sharing.opened, [_link('/account/card')]);
      expect(_at(app), Routes.studentMessages);
    });

    testPhone('a bad name or id opens hicoach.app, which says what is '
        'wrong', (t) async {
      final sharing = FakeSharing();
      final app = _app(sharing: sharing);
      await app.pump(t);
      await _tapLink(t, app, '/home/lessons/42');
      await _tapLink(t, app, '/Daniel-Reyes');
      expect(sharing.opened, [
        _link('/home/lessons/42'),
        _link('/Daniel-Reyes'),
      ]);
      expect(_at(app), Routes.studentHome);
    });

    testPhone('on Android, which only hands over the pages the app shows, an '
        'address in the wrong shape opens Home and no browser', (t) async {
      final sharing = FakeSharing();
      final app = _app(sharing: sharing, android: true);
      await app.pump(t);
      await _tapLink(t, app, '/home/lessons/42');
      expect(sharing.opened, isEmpty);
      expect(_at(app), Routes.studentHome);
    });
  });

  group('signed out', () {
    testPhone('the link asks to sign in, then opens its screen', (t) async {
      final app = _app(signedIn: false);
      await app.pump(t);
      await _tapLink(t, app, '/daniel-reyes');
      expect(find.text('Continue with Google'), findsOneWidget);

      await _signInWithGoogle(t);
      expect(_at(app), '/my/coaches/daniel-reyes/book');
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
    });

    testPhone('the screen opens once: signing in again later opens Home', (
      t,
    ) async {
      final app = _app(signedIn: false);
      await app.pump(t);
      await _tapLink(t, app, '/l/K7QM4-XP2RD');
      await _signInWithGoogle(t);
      expect(_at(app), '/my/links/K7QM4-XP2RD');

      unawaited(
        app.container.read(sessionControllerProvider.notifier).signOut(),
      );
      await t.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      await _signInWithGoogle(t);
      expect(_at(app), Routes.studentHome);
    });

    testPhone('a page the app does not show opens in the browser without '
        'asking to sign in', (t) async {
      final sharing = FakeSharing();
      final app = _app(signedIn: false, sharing: sharing);
      await app.pump(t);
      await _tapLink(t, app, '/p/K7QM4-XP2RD');
      expect(sharing.opened, [_link('/p/K7QM4-XP2RD')]);
      await _signInWithGoogle(t);
      expect(_at(app), Routes.studentHome);
    });
  });

  testPhone('a link that starts the app opens its screen once the app has '
      'signed back in', (t) async {
    final answer = Completer<void>();
    final app = _app();
    app.adapter.hold = answer.future;
    addTearDown(app.container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const HiCoachApp(),
      ),
    );
    await t.pump();
    await app.container
        .read(routerProvider)
        .routeInformationProvider
        .didPushRouteInformation(
          RouteInformation(uri: _link('/home/lessons/$_lesson')),
        );
    await t.pump();
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(_at(app), '/my/lessons/$_lesson');
  });

  testPhone('someone new chooses their side first, then the link opens', (
    t,
  ) async {
    final app = TestApp(
      reply: (o) => switch ((o.method, o.path)) {
        ('POST', '/api/v1/student/profile') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        _ => _reply(o, const []),
      },
    );
    await app.pump(t);
    await _tapLink(t, app, '/daniel-reyes');
    await _signInWithGoogle(t);
    expect(_at(app), Routes.welcome);

    await t.tap(find.text("I'm a student or parent"));
    await t.pumpAndSettle();
    expect(_at(app), '/my/coaches/daniel-reyes/book');
  });

  testPhone('on the coach side a student page opens Home, not the browser', (
    t,
  ) async {
    final sharing = FakeSharing();
    final app = _app(sides: ['coach'], sharing: sharing);
    await app.pump(t);
    await _tapLink(t, app, '/home/lessons/$_lesson');
    expect(_at(app), Routes.home);
    expect(sharing.opened, isEmpty);
  });
}
