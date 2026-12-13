import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/widgets.dart' show RouteInformation, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/install_referrer.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/token_store.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart';

// Android's install referrer (spec, "Deep links": on Android the coach is
// remembered through a fresh install). Lisa taps Google Play on Daniel's
// booking page, whose link carries "coach=daniel-reyes", installs the app and
// signs in: Daniel's page opens, once. iPhones and the browser build have no
// referrer and open Home.

ResponseBody _reply(RequestOptions o) => switch ((o.method, o.path)) {
  ('GET', '/api/v1/me') => jsonReply(200, {
    'user': userJson(sides: ['student']),
  }),
  ('POST', '/api/v1/sessions/google') => jsonReply(
    201,
    sessionJson(sides: ['student']),
  ),
  ('GET', '/api/v1/student/home') => jsonReply(
    200,
    readExample('student_home'),
  ),
  ('GET', '/api/v1/student/coaches/daniel-reyes/booking') => jsonReply(
    200,
    readExample('student_booking'),
  ),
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

/// A fresh install, signed out, which Google Play says came from [words].
TestApp _installed(
  String? words, {
  bool android = true,
  bool web = false,
  TokenStore? readBefore,
  FakeInstallReferrer? referrer,
}) => TestApp(
  android: android,
  web: web,
  referrer: referrer ?? FakeInstallReferrer(words),
  referrerRead: readBefore,
  reply: _reply,
);

Future<void> _signIn(WidgetTester t) async {
  await t.tap(find.text('Continue with Google'));
  await t.pumpAndSettle();
}

void main() {
  group("the coach a Google Play link's referrer names", () {
    test('as hicoach.app writes it, decoded or not', () {
      expect(coachIn('coach=daniel-reyes'), 'daniel-reyes');
      expect(coachIn('coach%3Ddaniel-reyes'), 'daniel-reyes');
      expect(coachIn('utm_source=x&coach=daniel-reyes'), 'daniel-reyes');
    });

    test('nobody, when it names no coach or a name that cannot be one', () {
      expect(coachIn(null), isNull);
      expect(coachIn(''), isNull);
      expect(coachIn('utm_source=google-play&utm_medium=organic'), isNull);
      expect(coachIn('coach=home'), isNull);
      expect(coachIn('coach=Daniel Reyes'), isNull);
      expect(coachIn('coach=%E0%A4%A'), isNull);
    });
  });

  group('asking Google Play', () {
    test('once on Android: the second start asks nothing', () async {
      final referrer = FakeInstallReferrer('coach=daniel-reyes');
      final read = InMemoryTokenStore();
      Future<String?> start() =>
          coachFromInstall(android: true, referrer: referrer, readBefore: read);
      expect(await start(), 'daniel-reyes');
      expect(await start(), isNull);
      expect(referrer.reads, 1);
    });

    test(
      'again at the next start when the Play Store could not answer',
      () async {
        final read = InMemoryTokenStore();
        final down = FakeInstallReferrer('coach=daniel-reyes', fails: true);
        expect(
          await coachFromInstall(
            android: true,
            referrer: down,
            readBefore: read,
          ),
          isNull,
        );
        final up = FakeInstallReferrer('coach=daniel-reyes');
        expect(
          await coachFromInstall(android: true, referrer: up, readBefore: read),
          'daniel-reyes',
        );
      },
    );

    test('never on an iPhone or in the browser', () async {
      final referrer = FakeInstallReferrer('coach=daniel-reyes');
      expect(
        await coachFromInstall(
          android: false,
          referrer: referrer,
          readBefore: InMemoryTokenStore(),
        ),
        isNull,
      );
      expect(referrer.reads, 0);
    });
  });

  testPhone("installed from Daniel's booking page, signing in opens it", (
    t,
  ) async {
    final app = _installed('coach=daniel-reyes');
    await app.pump(t);
    expect(find.text('Continue with Google'), findsOneWidget);

    await _signIn(t);
    expect(_at(app), '/my/coaches/daniel-reyes/book');
    expect(find.text('Book Daniel Reyes'), findsOneWidget);
  });

  testPhone('the next time the app starts, it opens Home', (t) async {
    final read = InMemoryTokenStore();
    await read.write('read');
    final referrer = FakeInstallReferrer('coach=daniel-reyes');
    final app = _installed(null, readBefore: read, referrer: referrer);
    await app.pump(t);
    await _signIn(t);
    expect(_at(app), Routes.studentHome);
    expect(referrer.reads, 0);
  });

  testPhone('installed from anywhere else, signing in opens Home', (t) async {
    final app = _installed('utm_source=google-play&utm_medium=organic');
    await app.pump(t);
    await _signIn(t);
    expect(_at(app), Routes.studentHome);
  });

  group('a slow Play Store never moves someone who has gone on', () {
    testPhone('its answer after sign-in leaves them where they are', (t) async {
      final answer = Completer<void>();
      final app = _installed(
        null,
        referrer: FakeInstallReferrer(
          'coach=daniel-reyes',
          until: answer.future,
        ),
      );
      await app.pump(t);
      await _signIn(t);
      expect(_at(app), Routes.studentHome);

      answer.complete();
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentHome);
    });

    testPhone('a link opened at this start wins, even once it has opened', (
      t,
    ) async {
      final answer = Completer<void>();
      final app = _installed(
        null,
        referrer: FakeInstallReferrer(
          'coach=daniel-reyes',
          until: answer.future,
        ),
      );
      await app.pump(t);
      await app.container
          .read(routerProvider)
          .routeInformationProvider
          .didPushRouteInformation(
            RouteInformation(uri: Uri.parse('https://hicoach.app/home')),
          );
      await t.pumpAndSettle();
      await _signIn(t);
      expect(_at(app), Routes.studentHome);

      answer.complete();
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentHome);
    });
  });

  // Already signed in, so the browser build (email sign-in only) starts the
  // same way as the iPhone.
  for (final (name, web) in [('an iPhone', false), ('the browser', true)]) {
    testPhone('on $name Google Play is never asked', (t) async {
      final referrer = FakeInstallReferrer('coach=daniel-reyes');
      final app = TestApp(
        token: 'stored-token',
        android: false,
        web: web,
        referrer: referrer,
        reply: _reply,
      );
      await app.pump(t);
      expect(_at(app), Routes.studentHome);
      expect(referrer.reads, 0);
    });
  }
}
