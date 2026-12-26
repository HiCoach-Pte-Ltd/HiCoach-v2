import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/offline/last_loaded.dart';
import 'package:hi_coach/core/widgets/last_updated_strip.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';

/// Saturday 12 December 2026 in Singapore: 8:45 am, and 8:10 am.
final _morning = DateTime.utc(2026, 12, 12, 0, 45);
final _earlier = DateTime.utc(2026, 12, 12, 0, 10);

const _lesson = "Chloe's backhand with Daniel";
const _credit = '3 h of credit until 1 Oct 2027';
const _toPay = r'S$80 to pay';

Map<String, dynamic> get _home => {
  ...readExample('student_home')! as Map<String, dynamic>,
  'to_pay': {
    'title': _toPay,
    'line': 'Pay it to book again.',
    'button': 'Your card',
  },
};

/// The student's and parent's Home with no signal (docs/requirements.md, "No
/// signal"): the copy kept on the phone, as the coach's Home has.
void main() {
  late bool online;
  setUp(() => online = false);

  TestApp studentApp({
    DateTime? now,
    Duration wait = Duration.zero,
    bool homeFails = false,
    DateTime Function()? clock,
  }) => TestApp(
    token: 'tok',
    now: clock == null ? now ?? _morning : null,
    clock: clock,
    reply: (RequestOptions o) async {
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      if (!online) return offline(o);
      return switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('DELETE', '/api/v1/session') => jsonReply(200, <String, Object?>{}),
        ('GET', '/api/v1/student/home') =>
          homeFails
              ? errorReply(500, 'server_error')
              : jsonReply(200, {..._home, 'to_pay': null}),
        _ => errorReply(404, 'not_found'),
      };
    },
  );

  Future<void> keep(
    TestApp app, {
    String user = 'u1',
    DateTime? at,
    bool login = true,
  }) async {
    if (login) {
      await app.lastLogin.write(jsonEncode(userJson(sides: ['student'])));
    }
    await LastLoaded.keep(
      app.lastStudentHome,
      userId: user,
      json: _home,
      at: at ?? _earlier,
    );
  }

  void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) async {
        t.view.physicalSize = const Size(390, 2400);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await body(t);
      });

  testPhone('opened with no signal, the app shows Home as last read, and the '
      'next try takes its place', (t) async {
    final app = studentApp();
    await keep(app);
    await app.pump(t);

    expect(find.text("Can't reach HiCoach right now."), findsNothing);
    expect(find.text('Last updated 8:10 am'), findsOneWidget);
    for (final said in [_lesson, _credit, _toPay, 'Today']) {
      expect(find.text(said), findsOneWidget, reason: said);
    }
    expect(
      app.container.read(unreadMessagesProvider),
      0,
      reason: 'an old number is not the number of unread messages now',
    );

    online = true;
    await t.pump(const Duration(minutes: 2));
    await t.pumpAndSettle();
    expect(find.byType(LastUpdatedStrip), findsNothing);
    expect(find.text(_toPay), findsNothing, reason: 'paid meanwhile');
    expect(app.container.read(unreadMessagesProvider), 2);
  });

  testPhone('with the app out of view, Home is not asked for again', (t) async {
    final app = studentApp();
    await keep(app);
    await app.pump(t);
    int asked() => app.requestsTo('GET', '/api/v1/student/home').length;
    await t.pump(const Duration(minutes: 2));
    await t.pumpAndSettle();
    final inView = asked();
    expect(inView, greaterThan(1));

    addTearDown(
      () => t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pump(const Duration(minutes: 5));
    expect(asked(), inView);
  });

  testPhone('Home is kept as it was read, for this login only', (t) async {
    online = true;
    final app = studentApp();
    await app.pump(t);
    expect(find.byType(LastUpdatedStrip), findsNothing);
    final kept = await LastLoaded.read(app.lastStudentHome, 'u1');
    expect(kept?.savedAt, _morning);
    expect(kept?.json['first_name'], 'Lisa');
    expect(await LastLoaded.read(app.lastStudentHome, 'u2'), isNull);
  });

  testPhone("another login's copy is never shown", (t) async {
    final app = studentApp();
    await keep(app, user: 'u2');
    await app.pump(t);
    expect(find.text(_lesson), findsNothing);
    expect(find.text(_credit), findsNothing);
    expect(find.text("Couldn't load your lessons."), findsOneWidget);
  });

  testPhone('signing out leaves nothing of the login on the phone', (t) async {
    final app = studentApp();
    await keep(app);
    await app.pump(t);
    expect(find.text(_lesson), findsOneWidget);

    unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
    await t.pumpAndSettle();
    expect(await app.lastStudentHome.read(), isNull);
    expect(await app.lastLogin.read(), isNull);
    expect(find.text(_lesson), findsNothing);
    expect(find.byType(LastUpdatedStrip), findsNothing);
  });

  testPhone('a sign-in the server has ended deletes the copy', (t) async {
    final app = studentApp();
    await keep(app);
    await app.pump(t);
    unawaited(
      app.container.read(sessionControllerProvider.notifier).expire('tok'),
    );
    await t.pumpAndSettle();
    expect(await app.lastStudentHome.read(), isNull);
    expect(find.text(_lesson), findsNothing);
  });

  testPhone('a copy from yesterday says the date, not "Today"', (t) async {
    final app = studentApp(now: _morning.add(const Duration(days: 1)));
    await keep(app);
    await app.pump(t);
    final line = find.text('Last updated Sat 12 Dec, 8:10 am');
    expect(line, findsOneWidget);
    // Flutter underlines words in yellow that have no page around them.
    expect(
      t.renderObject<RenderParagraph>(line).text.style?.decoration,
      isNot(TextDecoration.underline),
    );
    expect(find.text('Today'), findsNothing);
    expect(find.text('Sat 12 Dec'), findsWidgets);
  });

  testPhone('an early lesson of yesterday says its day in Singapore', (
    t,
  ) async {
    final app = studentApp(now: _morning.add(const Duration(days: 1)));
    final next = _home['next_lesson'] as Map<String, dynamic>;
    await keep(app);
    await LastLoaded.keep(
      app.lastStudentHome,
      userId: 'u1',
      // 7 am in Singapore is still Friday in UTC.
      json: {
        ..._home,
        'next_lesson': {...next, 'starts_at': '2026-12-12T07:00:00+08:00'},
      },
      at: _earlier,
    );
    await app.pump(t);
    expect(find.text('Sat 12 Dec'), findsWidgets);
    expect(find.text('Fri 11 Dec'), findsNothing);
  });

  testPhone('a phone with no login kept is asked to try again', (t) async {
    final app = studentApp();
    await keep(app, login: false);
    await app.pump(t);
    expect(find.text("Can't reach HiCoach right now."), findsOneWidget);
    expect(find.text(_lesson), findsNothing);
  });

  testPhone('a fault on the server is said, not hidden by the copy', (t) async {
    online = true;
    final app = studentApp(homeFails: true);
    await keep(app);
    await app.pump(t);
    expect(find.text("Couldn't load your lessons."), findsOneWidget);
    expect(find.text(_lesson), findsNothing);
  });

  testPhone('on a weak signal the copy shows after 5 seconds', (t) async {
    online = true;
    final start = t.binding.clock.now();
    final app = studentApp(
      wait: const Duration(seconds: 8),
      clock: () => _morning.add(t.binding.clock.now().difference(start)),
    );
    await keep(app);
    addTearDown(app.container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const HiCoachApp(),
      ),
    );
    await t.pump(const Duration(seconds: 4));
    expect(find.text(_lesson), findsNothing);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Last updated 8:10 am'), findsOneWidget);
    expect(find.text(_toPay), findsOneWidget);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(find.byType(LastUpdatedStrip), findsNothing);
    expect(find.text(_toPay), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 5));
  });

  testPhone('with no copy yet, a weak signal is said on Home', (t) async {
    final start = t.binding.clock.now();
    final app = studentApp(
      wait: const Duration(seconds: 14),
      clock: () => _morning.add(t.binding.clock.now().difference(start)),
    );
    await keep(app);
    await app.lastStudentHome.clear();
    addTearDown(app.container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const HiCoachApp(),
      ),
    );
    Future<void> seconds(int n) async {
      for (var i = 0; i < n * 2; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
    }

    await seconds(12);
    expect(
      find.text('Still trying to reach HiCoach.\nYour signal may be weak.'),
      findsOneWidget,
    );
    await seconds(10);
    expect(find.text("Couldn't load your lessons."), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 5));
  });
}
