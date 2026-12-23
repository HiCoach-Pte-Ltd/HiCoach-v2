import 'dart:async';
import 'dart:io' show File;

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
import 'package:hi_coach/core/widgets/segmented_control.dart';
import 'package:material_ui/material_ui.dart' show TextField;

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
  '/p/K7QM4-XP2RD': '/my/package-links/K7QM4-XP2RD',
  '/p/k7qm4xp2rd': '/my/package-links/k7qm4xp2rd',
  '/g/K7QM4-XP2RD': '/my/classes/K7QM4-XP2RD',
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
  '/explore': '/my/find',
};

/// Pages the app doesn't show (paying, the card, a parent's
/// invitation, the website), and addresses in the wrong shape.
const _browser = [
  '/account/card',
  '/account/pay/$_lesson',
  '/parent/K7QM4-XP2RD',
  '/emails/stop/abc',
  '/explore/tennis',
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
  '/p/K7QM4',
  '/g/K7QM4',
  '/chat/home',
];

Uri _link(String path) => Uri.parse('https://hicoach.app$path');

/// Whether the App Links filter in AndroidManifest.xml (the one with
/// `autoVerify`) takes a hicoach.app path: its `path`s exactly, its
/// `pathAdvancedPattern`s as whole-path patterns (their syntax is a regular
/// expression's for what the filter uses). A `pathPrefix` or `pathPattern`
/// fails, as either would take more than the app shows.
bool Function(String path) _appLinksFilter() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();
  final start = manifest.indexOf('android:autoVerify="true"');
  final filter = manifest.substring(
    start,
    manifest.indexOf('</intent-filter>', start),
  );
  final attribute = RegExp(r'android:(\w+)="([^"]*)"');
  final paths = <String>{};
  final patterns = <RegExp>[];
  for (final m in attribute.allMatches(filter)) {
    switch (m[1]) {
      case 'path':
        paths.add(m[2]!);
      case 'pathAdvancedPattern':
        patterns.add(RegExp('^${m[2]}\$'));
      case 'pathPrefix' || 'pathPattern' || 'pathSuffix':
        fail('the filter has ${m[1]}="${m[2]}"');
    }
  }
  return (path) =>
      paths.contains(path) || patterns.any((p) => p.hasMatch(path));
}

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// Lisa's phone, [signedIn] or not, on the [sides] she has. Pages that
/// hicoach.app shows instead open into [sharing].
TestApp _app({
  bool signedIn = true,
  List<String> sides = const ['student'],
  FakeSharing? sharing,
  bool android = false,
  List<Uri>? webView,
  ResponseBody? Function(RequestOptions o)? answer,
}) => TestApp(
  token: signedIn ? 'tok' : null,
  android: android,
  overrides: [
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
    if (webView != null)
      webViewProvider.overrideWithValue((uri) async {
        webView.add(uri);
        return true;
      }),
  ],
  reply: (o) => answer?.call(o) ?? _reply(o, sides),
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
  ('GET', '/api/v1/student/explore') => jsonReply(200, _example('explore')),
  ('GET', '/api/v1/student/lesson_links/K7QM4-XP2RD') => jsonReply(
    200,
    _example('lesson_link'),
  ),
  ('GET', '/api/v1/student/package_links/K7QM4-XP2RD') => jsonReply(
    200,
    _example('package_link'),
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
Future<void> _tapLink(WidgetTester t, TestApp app, String path) =>
    _tapUri(t, app, _link(path));

Future<void> _tapUri(WidgetTester t, TestApp app, Uri uri) async {
  await app.container
      .read(routerProvider)
      .routeInformationProvider
      .didPushRouteInformation(RouteInformation(uri: uri));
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

    test(
      'Find a coach keeps the sport, the tags and the area, not the page',
      () {
        expect(
          appScreenFor(
            _link(
              '/explore?sport=tennis&tags=kid_friendly&tags=balls_provided'
              '&area=tampines&page=2&other=x',
            ),
          ),
          '/my/find?sport=tennis&tags=kid_friendly&tags=balls_provided'
          '&area=tampines',
        );
      },
    );

    test('a refusal\'s card and approval pages are the app\'s own screens; '
        'a package\'s approval and other pages are not', () {
      expect(
        cardScreenFor(_link('/account/card?return_to=%2Fdaniel-reyes')),
        Routes.studentCard,
      );
      expect(
        cardScreenFor(_link('/account/pay/$_lesson?return_to=%2Fl%2FK7QM4')),
        Routes.studentLessonPayment(_lesson),
      );
      expect(
        cardScreenFor(_link('/account/pay/class/$_lesson')),
        Routes.studentClassPlacePayment(_lesson),
      );
      for (final path in [
        '/account/pay/month/$_lesson',
        '/account/pay/42',
        '/account/pay/class/42',
        '/p/K7QM4-XP2RD?approve=1',
        '/account',
        '/home/lessons/$_lesson',
      ]) {
        expect(cardScreenFor(_link(path)), isNull, reason: path);
      }
    });

    test('the card and approval pages are read by their whole path: a page '
        'under them, a longer or shorter one and junk are left to the '
        'browser', () {
      // The test site's own address before cutover names the same pages.
      expect(
        cardScreenFor(Uri.parse('https://test.example.sg/account/card/')),
        Routes.studentCard,
      );
      for (final path in [
        // What the pages post to, and anything else under them.
        '/account/card/setup',
        '/account/card/pay',
        '/account/pay/$_lesson/setup',
        '/account/pay/class/$_lesson/setup',
        // Too short, or the kind where the id goes.
        '/account/pay',
        '/account/pay/class',
        '/account/pay/class/class',
        '/account/pay/month',
        // The same words somewhere else in the address.
        '/explore/account/card',
        '/daniel-reyes/account/pay/$_lesson',
        '/Account/Card',
        '/account/cards',
        // Ids that aren't the server's.
        '/account/pay/$_lesson$_lesson',
        '/account/pay/${_lesson.substring(1)}',
        '/account/pay/..%2F$_lesson',
        '/account/pay/class/$_lesson%2Fsetup',
        '/',
        '',
      ]) {
        expect(cardScreenFor(_link(path)), isNull, reason: path);
      }
      expect(cardScreenFor(Uri()), isNull);
      // Named only in what follows the path: not the page.
      expect(cardScreenFor(_link('/home?return_to=%2Faccount%2Fcard')), isNull);
      expect(cardScreenFor(_link('/home#/account/card')), isNull);
    });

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

    testPhone('hicoach.app/explore opens Find a coach, asking with its '
        'filters', (t) async {
      final app = _app();
      await app.pump(t);
      await _tapLink(
        t,
        app,
        '/explore?sport=tennis&tags=kid_friendly&area=tampines',
      );
      expect(_at(app), '/my/find?sport=tennis&tags=kid_friendly&area=tampines');
      final asked = app.requestsTo('GET', '/api/v1/student/explore').single;
      expect(asked.queryParameters, {
        'sport': 'tennis',
        'tags[]': ['kid_friendly'],
        'area': 'tampines',
      });
      expect(find.text('Find a coach'), findsOneWidget);
    });

    testPhone('a lesson link opens the lesson Daniel sent', (t) async {
      final app = _app();
      await app.pump(t);
      await _tapLink(t, app, '/l/K7QM4-XP2RD');
      expect(_at(app), '/my/links/K7QM4-XP2RD');
      expect(find.text("Chloe's serve with Daniel Reyes"), findsWidgets);
    });

    testPhone('a package link opens the package Daniel sent', (t) async {
      final app = _app();
      await app.pump(t);
      await _tapLink(t, app, '/p/K7QM4-XP2RD');
      expect(_at(app), '/my/package-links/K7QM4-XP2RD');
      expect(find.text('10 hours of tennis with Daniel Reyes'), findsWidgets);
      expect(find.text('Pay S\$955'), findsOneWidget);
    });

    testPhone('History opens the Lessons tab on History', (t) async {
      final app = _app();
      await app.pump(t);
      await _tapLink(t, app, '/home/history');
      expect(_at(app), Routes.studentHistory);
    });

    testPhone('History opens it also when Lessons is already open, each time', (
      t,
    ) async {
      bool onHistory() =>
          t
              .widget<HcSegmentedControl>(find.byType(HcSegmentedControl))
              .selectedIndex ==
          1;
      final app = _app();
      await app.pump(t);
      await t.tap(find.text('Lessons'));
      await t.pumpAndSettle();
      expect(onHistory(), isFalse);
      await _tapLink(t, app, '/home/history');
      expect(onHistory(), isTrue);
      await t.tap(find.text('Coming up'));
      await t.pumpAndSettle();
      expect(onHistory(), isFalse);
      await _tapLink(t, app, '/home/history');
      expect(onHistory(), isTrue);
    });

    testPhone('a page the app does not show opens in the browser, and the '
        'app stays where it was', (t) async {
      final sharing = FakeSharing();
      final app = _app(sharing: sharing);
      await app.pump(t);
      final router = app.container.read(routerProvider);
      unawaited(router.push(Routes.studentMessages));
      await t.pumpAndSettle();

      await _tapLink(t, app, '/account/card');
      expect(sharing.opened, [_link('/account/card')]);
      expect(_at(app), Routes.studentMessages);
      // The screens opened on top are all still there.
      expect(router.canPop(), isTrue);
      router.pop();
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentHome);
    });

    testPhone('an app address with no screen is reported and opens Home, '
        'so a broken route fails its test', (t) async {
      final app = _app();
      await app.pump(t);
      unawaited(app.container.read(routerProvider).push('/my/nothing'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNotNull);
      expect(_at(app), Routes.studentHome);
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

    for (final uri in [
      'https://example.com/l/K7QM4-XP2RD',
      'https://www.hicoach.app/l/K7QM4-XP2RD',
      'https://hicoach.app.example.com/l/K7QM4-XP2RD',
      'https://hicoach.app@example.com/l/K7QM4-XP2RD',
      '$appLinkScheme://hicoach.app/l/K7QM4-XP2RD',
    ]) {
      testPhone('$uri is no hicoach.app link: Home, and nothing is asked '
          'about it', (t) async {
        final sharing = FakeSharing();
        final app = _app(sharing: sharing);
        await app.pump(t);
        await _tapUri(t, app, Uri.parse(uri));
        t.takeException(); // An address with no screen is reported.
        expect(_at(app), Routes.studentHome);
        expect(
          app.requestsTo('GET', '/api/v1/student/lesson_links/K7QM4-XP2RD'),
          isEmpty,
        );
        expect(sharing.opened, isEmpty);
      });
    }

    testPhone('a lesson link for somebody else says so, with nothing to '
        'accept or decline', (t) async {
      const title = 'This link is for another account';
      final app = _app(
        answer: (o) => o.path == '/api/v1/student/lesson_links/K7QM4-XP2RD'
            ? jsonReply(200, {
                ..._example('lesson_link'),
                'state': 'other_account',
                'title': title,
                'question': null,
                'lines': ['Daniel sent this lesson to another account.'],
                'rows': <Object>[],
                'notes': <Object>[],
                'buttons': {
                  'accept': null,
                  'decline': null,
                  'message': 'Message Daniel',
                },
                'accept': null,
                'decline': null,
              })
            : null,
      );
      await app.pump(t);
      await _tapLink(t, app, '/l/K7QM4-XP2RD');
      expect(find.text(title), findsOneWidget);
      expect(find.text('Accept'), findsNothing);
      expect(find.text('Decline'), findsNothing);
    });

    testPhone("a link to somebody else's lesson shows only that it isn't "
        'found', (t) async {
      final app = _app();
      await app.pump(t);
      await _tapLink(t, app, '/home/lessons/$_lesson');
      expect(
        app.requestsTo('GET', '/api/v1/student/lessons/$_lesson'),
        hasLength(1),
      );
      expect(find.text('test message for not_found'), findsOneWidget);
    });

    testPhone('on Android an address the app does not show opens in a web '
        'view inside the app, and the app stays where it was', (t) async {
      final sharing = FakeSharing();
      final shown = <Uri>[];
      final app = _app(sharing: sharing, android: true, webView: shown);
      await app.pump(t);
      final router = app.container.read(routerProvider);
      unawaited(router.push(Routes.studentMessages));
      await t.pumpAndSettle();

      await _tapLink(t, app, '/sign-in/custom');
      // The browser would hand it straight back to the app.
      expect(sharing.opened, isEmpty);
      expect(shown, [_link('/sign-in/custom')]);
      expect(_at(app), Routes.studentMessages);
      expect(router.canPop(), isTrue);
    });
  });

  group('signed out', () {
    testPhone('a page the app does not show leaves the sign-in form as it '
        'was, with what was typed', (t) async {
      final sharing = FakeSharing();
      final app = _app(signedIn: false, sharing: sharing);
      await app.pump(t);
      await t.tap(find.text('Sign in with email'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.signInEmail);
      await t.enterText(find.byType(TextField).at(0), 'lisa@example.com');

      await _tapLink(t, app, '/account/card');
      expect(sharing.opened, [_link('/account/card')]);
      expect(_at(app), Routes.signInEmail);
      expect(find.text('lisa@example.com'), findsOneWidget);
    });

    testPhone('the link asks to sign in, then opens its screen', (t) async {
      const waits = 'Your link opens once you sign in.';
      final app = _app(signedIn: false);
      await app.pump(t);
      expect(find.text(waits), findsNothing);
      await _tapLink(t, app, '/daniel-reyes');
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text(waits), findsOneWidget);

      await _signInWithGoogle(t);
      expect(_at(app), '/my/coaches/daniel-reyes/book');
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
    });

    testPhone('a package link opens the package once signed in', (t) async {
      final app = _app(signedIn: false);
      await app.pump(t);
      await _tapLink(t, app, '/p/K7QM4-XP2RD');
      expect(find.text('Continue with Google'), findsOneWidget);
      await _signInWithGoogle(t);
      expect(_at(app), '/my/package-links/K7QM4-XP2RD');
      expect(find.text('Pay S\$955'), findsOneWidget);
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
      await _tapLink(t, app, '/account/card');
      expect(sharing.opened, [_link('/account/card')]);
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

  for (final path in ['/sign-in', '/daniel-reyes']) {
    testPhone('someone new can still choose the coach side after $path: '
        'the link is dropped', (t) async {
      final app = TestApp(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '/api/v1/coach/profile') => jsonReply(201, {
            'user': userJson(sides: ['coach']),
            'setup': readExample('coach_setup'),
          }),
          ('GET', '/api/v1/coach/setup') => jsonReply(
            200,
            readExample('coach_setup'),
          ),
          _ => _reply(o, const []),
        },
      );
      await app.pump(t);
      await _tapLink(t, app, path);
      await _signInWithGoogle(t);
      expect(_at(app), Routes.welcome);

      await t.tap(find.text("I'm a coach"));
      await t.pumpAndSettle();
      expect(_at(app), Routes.setup);
      expect(find.text('Welcome, Mei'), findsOneWidget);
    });
  }

  test("a class link keeps the week it names", () {
    expect(
      appScreenFor(_link('/g/K7QM4-XP2RD?week=2026-12-30')),
      '/my/classes/K7QM4-XP2RD?week=2026-12-30',
    );
  });

  // Android hands the app only the addresses in AndroidManifest.xml's App
  // Links filter. Each must be one the app shows, so Android never opens the
  // app on a page it then can't show (Home, or a coach page that isn't one).
  group("Android's App Links filter", () {
    late final filter = _appLinksFilter();
    final corpus = {
      ..._mapped.keys,
      ..._browser,
      '/homes/x',
      '/homepage',
      '/home/anything',
      '/home/lessons',
      '/home/lessons/$_lesson/',
      '/lessons/x',
      '/account/card',
      '/account/x',
      '/mary-jane-tan',
      '/mary-jane-tan/custom',
      '/a-b-c-d-e',
      '/daniel-',
      '/-daniel',
      '/daniel-reyes/custom/x',
      '/sign-up/custom',
      '/sign-in/custom',
    };

    test('opens the app only on addresses the app shows', () {
      // A booking page's custom time under a name hicoach.app keeps for
      // itself: Android's patterns can't leave these two out. No page links
      // to them; the app shows them in a web view.
      const cannotBeLeftOut = {'/sign-in/custom', '/sign-up/custom'};
      for (final path in corpus.difference(cannotBeLeftOut)) {
        if (filter(path)) {
          expect(appScreenFor(_link(path)), isNotNull, reason: path);
        }
      }
      for (final path in cannotBeLeftOut) {
        expect(filter(path), isTrue, reason: path);
        expect(appScreenFor(_link(path)), isNull, reason: path);
      }
    });

    test('takes every page the app shows, but the lesson and package links and '
        'the chat', () {
      for (final path in _mapped.keys) {
        final kept =
            path.startsWith('/l/') ||
            path.startsWith('/p/') ||
            path.startsWith('/chat/');
        expect(filter(path), !kept, reason: path);
      }
      expect(filter('/mary-jane-tan/custom'), isTrue);
    });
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
