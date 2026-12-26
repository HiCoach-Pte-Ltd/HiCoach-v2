import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/widgets/ink_band.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart';

const _question = 'How will you use HiCoach?';
const _student = "I'm a student or parent";
const _coach = "I'm a coach";

/// A phone whose login has [sides]. Answering the question, or starting to
/// coach, adds that side; [coachReply] and [studentReply] answer instead.
TestApp sidesApp(
  List<String> sides, {
  ResponseBody Function(RequestOptions)? coachReply,
  ResponseBody Function(RequestOptions)? studentReply,
  bool alarm = false,
  TokenStore? lastSide,
}) => TestApp(
  token: 'tok',
  alarm: alarm,
  lastSide: lastSide,
  reply: (o) => switch ((o.method, o.path)) {
    (_, '/api/v1/me') => jsonReply(200, {'user': userJson(sides: sides)}),
    ('POST', '/api/v1/coach/profile') =>
      coachReply?.call(o) ??
          jsonReply(201, {
            'user': userJson(sides: ['coach', ...sides]),
            'setup': readExample('coach_setup'),
          }),
    ('POST', '/api/v1/student/profile') =>
      studentReply?.call(o) ??
          jsonReply(200, {
            'user': userJson(sides: [...sides, 'student']),
          }),
    ('GET', '/api/v1/coach/setup') => jsonReply(
      200,
      readExample('coach_setup'),
    ),
    ('GET', '/api/v1/coach/home') => jsonReply(200, readExample('coach_home')),
    ('GET', '/api/v1/coach/settings') => jsonReply(
      200,
      readExample('coach_settings'),
    ),
    ('DELETE', '/api/v1/session') => ResponseBody.fromString('', 204),
    _ => errorReply(404, 'not_found'),
  },
);

String pathOf(TestApp app) => app.container.read(routerProvider).state.uri.path;

Side? sideOf(TestApp app) =>
    (app.container.read(sessionControllerProvider) as SignedIn).side;

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

/// A phone whose storage can't be read or written.
class _BrokenStore implements TokenStore {
  @override
  Future<String?> read() => Future.error(StateError('unreadable'));
  @override
  Future<void> write(String value) => Future.error(StateError('full'));
  @override
  Future<void> clear() => Future.error(StateError('full'));
}

void main() {
  group('someone new', () {
    testPhone('is asked once, and is not made a coach', (t) async {
      final app = sidesApp([]);
      await app.pump(t);
      expect(find.text('Hi Mei'), findsOneWidget);
      expect(find.text(_question), findsOneWidget);
      // Students and parents first, because most people are.
      expect(
        t.getTopLeft(find.text(_student)).dy,
        lessThan(t.getTopLeft(find.text(_coach)).dy),
      );
      expect(app.requestsTo('POST', '/api/v1/coach/profile'), isEmpty);
      // No other screen opens before the answer.
      for (final path in [Routes.schedule, Routes.studentAccount]) {
        app.container.read(routerProvider).go(path);
        await t.pumpAndSettle();
        expect(find.text(_question), findsOneWidget);
      }
    });

    testPhone('can sign out, as when it is the wrong account', (t) async {
      final app = sidesApp([]);
      await app.pump(t);
      // The test font is wider than ours, so the button is further down.
      await t.ensureVisible(find.text('Sign out'));
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));
      expect(pathOf(app), Routes.signIn);
    });

    testPhone('who picks student or parent gets the student side', (t) async {
      final app = sidesApp([]);
      await app.pump(t);
      await t.tap(find.text(_student));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/student/profile'), hasLength(1));
      expect(app.requestsTo('POST', '/api/v1/coach/profile'), isEmpty);
      expect(pathOf(app), Routes.studentHome);
      expect(find.text('Hi Mei'), findsOneWidget);
    });

    testPhone('who picks coach is made one and opens the set-up path', (
      t,
    ) async {
      final app = sidesApp([]);
      await app.pump(t);
      await t.tap(find.text(_coach));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/coach/profile'), hasLength(1));
      expect(find.text('Welcome, Mei'), findsOneWidget);
      expect(find.text('2 of 6 done'), findsOneWidget);
      expect(sideOf(app), Side.coach);
    });

    testPhone('can try again when the answer is not saved', (t) async {
      var calls = 0;
      final app = sidesApp(
        [],
        studentReply: (_) => ++calls == 1
            ? errorReply(503, 'server_error')
            : jsonReply(200, {
                'user': userJson(sides: ['student']),
              }),
      );
      await app.pump(t);
      await t.tap(find.text(_student));
      await t.pumpAndSettle();
      expect(find.text('test message for server_error'), findsOneWidget);
      expect(find.text(_question), findsOneWidget);
      await t.tap(find.text(_student));
      await t.pumpAndSettle();
      expect(pathOf(app), Routes.studentHome);
    });

    testPhone('can try again or go back when coaching is not set up', (
      t,
    ) async {
      var calls = 0;
      final app = sidesApp(
        [],
        coachReply: (_) => ++calls <= 2
            ? errorReply(503, 'server_error')
            : jsonReply(201, {'user': userJson()}),
      );
      await app.pump(t);
      await t.tap(find.text(_coach));
      await t.pumpAndSettle();
      expect(find.text("Couldn't set up your coach account"), findsOneWidget);
      expect(find.text('test message for server_error'), findsOneWidget);
      await t.tap(find.text('Go back'));
      await t.pumpAndSettle();
      expect(find.text(_question), findsOneWidget);
      await t.tap(find.text(_coach));
      await t.pumpAndSettle();
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Welcome, Mei'), findsOneWidget);
    });
  });

  for (final (who, sides, home) in [
    ('someone new', <String>[], Routes.welcome),
    ('a parent', ['student'], Routes.studentHome),
  ]) {
    testPhone("opening the set-up address doesn't make $who a coach", (
      t,
    ) async {
      final app = sidesApp(sides);
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.holding);
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/coach/profile'), isEmpty);
      expect(pathOf(app), home);
    });
  }

  group('a student or parent', () {
    testPhone('goes straight to their own four tabs', (t) async {
      final app = sidesApp(['student'], alarm: true);
      await app.pump(t);
      expect(pathOf(app), Routes.studentHome);
      for (final (tab, path) in [
        ('Lessons', Routes.studentLessons),
        ('Messages', Routes.studentMessages),
        ('Account', Routes.studentAccount),
        ('Home', Routes.studentHome),
      ]) {
        await t.tap(find.text(tab));
        await t.pumpAndSettle();
        expect(pathOf(app), path);
      }
      for (final coachTab in ['Schedule', 'Students', 'Wallet']) {
        expect(find.text(coachTab), findsNothing);
      }
      // Nothing of the coach's is asked for, and no coach screen opens.
      app.container.read(routerProvider).go(Routes.wallet);
      await t.pumpAndSettle();
      expect(pathOf(app), Routes.studentHome);
      expect(
        app.adapter.requests.where((r) => r.path.contains('/coach/')),
        isEmpty,
      );
    });

    testPhone('can start coaching from Account', (t) async {
      final app = sidesApp(['student']);
      await app.pump(t);
      await t.tap(find.text('Account'));
      await t.pumpAndSettle();
      expect(find.text('Mei Tan'), findsOneWidget);
      expect(find.text('Go to your coach screens'), findsNothing);
      await t.tap(find.text('Start coaching on HiCoach'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/coach/profile'), hasLength(1));
      expect(find.text('Welcome, Mei'), findsOneWidget);
      expect(await app.lastSide.read(), 'coach');
    });

    testWidgets('keeps the phone layout on a computer', (t) async {
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await sidesApp(['student']).pump(t);
      expect(find.byType(HcSideMenu), findsNothing);
      expect(find.text('Account'), findsOneWidget);
    });

    testPhone('reads the clock over Home and over the other tabs', (t) async {
      SystemUiOverlayStyle shown() => t.binding.renderViews.first.debugLayer!
          .find<SystemUiOverlayStyle>(const Offset(10, 5))!;
      final app = sidesApp(['student']);
      await app.pump(t);
      expect(shown(), lightStatusBar);
      await t.tap(find.text('Account'));
      await t.pumpAndSettle();
      expect(shown(), darkStatusBar);
    });
  });

  // Seen on Android, 23 Dec 2026: dark on dark on Home, Schedule and Wallet.
  testPhone("a coach reads the clock over every tab's dark top", (t) async {
    final app = sidesApp(['coach']);
    await app.pump(t);
    for (var tab = 0; tab < 5; tab++) {
      app.container.read(routerProvider).go(Routes.forTab(tab));
      await t.pumpAndSettle();
      expect(
        t.binding.renderViews.first.debugLayer!.find<SystemUiOverlayStyle>(
          const Offset(10, 5),
        ),
        lightStatusBar,
        reason: Routes.forTab(tab),
      );
    }
  });

  group('someone who is both', () {
    testPhone('starts on the coach side, changes over, and the phone '
        'remembers', (t) async {
      final app = sidesApp(['coach', 'student']);
      await app.pump(t);
      expect(pathOf(app), Routes.home);

      // To the student side, from Settings.
      app.container.read(routerProvider).push(Routes.settings);
      await t.pumpAndSettle();
      final toStudent = find.byKey(const ValueKey('settings-student-side'));
      await t.scrollUntilVisible(
        toStudent,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await t.ensureVisible(toStudent);
      await t.pumpAndSettle();
      await t.tap(toStudent);
      await t.pumpAndSettle();
      expect(pathOf(app), Routes.studentHome);
      expect(await app.lastSide.read(), 'student');

      // The app starts again: still on the student side.
      // Not awaited: the test's clock moves only while it pumps.
      app.container.read(sessionControllerProvider.notifier).restore().ignore();
      await t.pumpAndSettle();
      expect(pathOf(app), Routes.studentHome);

      // And back, from Account.
      await t.tap(find.text('Account'));
      await t.pumpAndSettle();
      await t.tap(find.text('Go to your coach screens'));
      await t.pumpAndSettle();
      expect(pathOf(app), Routes.home);
      expect(await app.lastSide.read(), 'coach');
      expect(app.requestsTo('POST', '/api/v1/coach/profile'), isEmpty);
    });

    testPhone('opens the side used last after signing in again', (t) async {
      final app = TestApp(
        reply: (o) => o.path == '/api/v1/sessions/google'
            ? jsonReply(201, sessionJson(sides: ['coach', 'student']))
            : errorReply(404, 'not_found'),
      );
      await app.lastSide.write('student');
      await app.pump(t);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(pathOf(app), Routes.studentHome);
    });
  });

  testPhone("a last side this login doesn't have is ignored", (t) async {
    final app = sidesApp(['coach']);
    await app.lastSide.write('student');
    await app.pump(t);
    expect(pathOf(app), Routes.home);
    app.container.read(routerProvider).go(Routes.studentHome);
    await t.pumpAndSettle();
    expect(pathOf(app), Routes.home);
  });

  testPhone('a coach who books no lessons has nothing to change over to', (
    t,
  ) async {
    final app = sidesApp(['coach']);
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.settings);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Sign out'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const ValueKey('settings-student-side')), findsNothing);
  });

  testPhone('a new name or WhatsApp number keeps the side in use', (t) async {
    final app = sidesApp(['coach', 'student']);
    await app.pump(t);
    final session = app.container.read(sessionControllerProvider.notifier)
      ..useSide(Side.student);
    await t.pumpAndSettle();
    for (final save in [
      () => session.saveName('Mei Tan'),
      () => session.saveWhatsappNumber('9123 4567'),
    ]) {
      unawaited(save());
      await t.pumpAndSettle();
      expect(sideOf(app), Side.student);
      expect(pathOf(app), Routes.studentHome);
    }
  });

  testPhone('works when the phone cannot keep the side used last', (t) async {
    final app = sidesApp(['coach', 'student'], lastSide: _BrokenStore());
    await app.pump(t);
    expect(pathOf(app), Routes.home);
    app.container
        .read(sessionControllerProvider.notifier)
        .useSide(Side.student);
    await t.pumpAndSettle();
    expect(pathOf(app), Routes.studentHome);
  });

  testPhone('the question and Account fit large text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = sidesApp([]);
    await app.pump(t);
    expect(t.takeException(), isNull);
    await t.ensureVisible(find.text(_student));
    await t.tap(find.text(_student));
    await t.pumpAndSettle();
    await t.tap(find.text('Account'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
