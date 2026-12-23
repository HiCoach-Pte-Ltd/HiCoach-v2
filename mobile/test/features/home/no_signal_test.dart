import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/offline/last_loaded.dart';
import 'package:hi_coach/core/widgets/last_updated_strip.dart';
import 'package:material_ui/material_ui.dart' show Size, SizedBox;

import '../../support/fake_api.dart';
import '../schedule/schedule_support.dart' show example, saturdayMorning;

/// The coach's Home and Schedule with no signal (docs/requirements.md, "No
/// signal"): the copy kept from the last load, marked "Last updated".

/// Fri 11 Dec 2026, 7:30 pm Singapore time: the evening before
/// [saturdayMorning].
final fridayEvening = DateTime.utc(2026, 12, 11, 11, 30);

/// Sat 12 Dec 2026, 8:10 am Singapore time.
final earlierThisMorning = DateTime.utc(2026, 12, 12, 0, 10);

/// A signed-in coach (login `u1`) whose Home and Schedule answer while
/// [online] says so, and get no answer at all otherwise.
/// [login] says whether the sign-in check at the start gets an answer, and
/// what login it is.
TestApp coachApp(
  bool Function() online, {
  bool Function()? login,
  Map<String, Object?>? user,
}) => TestApp(
  token: 'tok',
  now: saturdayMorning,
  reply: (o) => switch ((o.method, o.path)) {
    (_, '/api/v1/me') =>
      login?.call() ?? true
          ? jsonReply(200, {'user': user ?? userJson()})
          : offline(o),
    ('DELETE', '/api/v1/session') => jsonReply(200, <String, Object?>{}),
    (_, '/api/v1/coach/home') =>
      online() ? jsonReply(200, example('coach_home')) : offline(o),
    (_, '/api/v1/coach/schedule') =>
      online() ? jsonReply(200, example('coach_schedule')) : offline(o),
    (_, '/api/v1/coach/requests') => jsonReply(200, example('coach_requests')),
    _ => errorReply(404, 'not_found'),
  },
);

Future<void> keep(
  TestApp app, {
  String user = 'u1',
  DateTime? at,
  bool schedule = false,
}) => LastLoaded.keep(
  schedule ? app.lastSchedule : app.lastHome,
  userId: user,
  json: example(schedule ? 'coach_schedule' : 'coach_home'),
  at: at ?? earlierThisMorning,
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

void main() {
  testPhone('Home keeps what it loaded for this login', (t) async {
    final app = coachApp(() => true);
    await app.pump(t);
    final kept = await LastLoaded.read(app.lastHome, 'u1');
    expect(kept?.savedAt, saturdayMorning);
    expect(kept?.json['date'], example('coach_home')['date']);
    expect(await LastLoaded.read(app.lastHome, 'someone-else'), isNull);
    expect(find.byType(LastUpdatedStrip), findsNothing);
  });

  testPhone('with no signal Home shows the kept copy, marked with its time', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    var online = false;
    final app = coachApp(() => online);
    await keep(app);
    await app.pump(t);

    expect(find.text('Last updated 8:10 am'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsWidgets);
    expect(find.text("Couldn't load your day."), findsNothing);
    expect(
      find.bySemanticsLabel('No connection. Last updated 8:10 am'),
      findsOneWidget,
    );

    // The signal comes back: the next try, 2 minutes on, loads afresh.
    online = true;
    await t.pump(const Duration(minutes: 2));
    await t.pumpAndSettle();
    expect(find.byType(LastUpdatedStrip), findsNothing);
    expect(find.text('Marcus Tan'), findsWidgets);
    handle.dispose();
  });

  /// The app started with no signal at all, on a phone where [user] was
  /// signed in before: the login as a start with signal kept it.
  Future<TestApp> startOffline(
    WidgetTester t,
    Map<String, Object?> user,
  ) async {
    final before = coachApp(() => true, user: user);
    await before.pump(t);
    final login = await before.lastLogin.read();
    await t.pumpWidget(const SizedBox());

    final app = coachApp(() => false, login: () => false);
    await app.lastLogin.write(login!);
    await keep(app);
    await app.pump(t);
    return app;
  }

  testPhone('opened with no signal, the app goes to the kept Home', (t) async {
    final app = await startOffline(t, userJson());
    expect(find.text("Can't reach HiCoach right now."), findsNothing);
    expect(find.text('Last updated 8:10 am'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsWidgets);

    // Signed out, nothing of the login is left on the phone.
    unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
    await t.pumpAndSettle();
    expect(await app.lastLogin.read(), isNull);
  });

  testPhone('a student opening the app with no signal is asked to try again', (
    t,
  ) async {
    await startOffline(t, userJson(sides: ['student']));
    expect(find.text("Can't reach HiCoach right now."), findsOneWidget);
  });

  /// One bar of signal: the app of a login kept from before, where every
  /// answer takes [wait], or fails then when [fails].
  Future<TestApp> startWeak(
    WidgetTester t, {
    required String side,
    required Duration wait,
    bool fails = false,
    bool ended = false,
  }) async {
    final answers = coachApp(() => true, user: userJson(sides: [side]));
    await answers.pump(t);
    final login = await answers.lastLogin.read();
    await t.pumpWidget(const SizedBox());

    final start = t.binding.clock.now();
    final app = TestApp(
      token: 'tok',
      overrides: [
        clockProvider.overrideWithValue(
          () => saturdayMorning.add(t.binding.clock.now().difference(start)),
        ),
      ],
      reply: (RequestOptions o) async {
        await Future<void>.delayed(wait);
        if (fails) return offline(o);
        if (ended) return errorReply(401, 'unauthenticated');
        return await answers.adapter.reply(o);
      },
    );
    await app.lastLogin.write(login!);
    await keep(app);
    // Not app.pump: a loading circle never settles.
    addTearDown(app.container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const HiCoachApp(),
      ),
    );
    return app;
  }

  Future<void> seconds(WidgetTester t, int n) async {
    for (var i = 0; i < n * 2; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  /// Closes the app and lets what it still waits for run out.
  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 5));
  }

  testPhone('on a weak signal the kept Home shows in seconds, and the answer '
      'takes its place', (t) async {
    await startWeak(t, side: 'coach', wait: const Duration(seconds: 14));
    await seconds(t, 5);
    // The copy is read from the phone.
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Last updated 8:10 am'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsWidgets);
    await seconds(t, 15);
    expect(find.byType(LastUpdatedStrip), findsNothing);
    expect(find.text('Marcus Tan'), findsWidgets);
    await close(t);
  });

  testPhone('a sign-in checked slowly leaves Home the rest of the 5 seconds', (
    t,
  ) async {
    await startWeak(t, side: 'coach', wait: const Duration(seconds: 4));
    await seconds(t, 5);
    // The copy is read from the phone.
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 10));
    }
    expect(find.text('Last updated 8:10 am'), findsOneWidget);
    await seconds(t, 5);
    expect(find.byType(LastUpdatedStrip), findsNothing);
    expect(find.text('Marcus Tan'), findsWidgets);
    await close(t);
  });

  testPhone('a press as the late answer moves the lessons opens none', (
    t,
  ) async {
    final app = await startWeak(
      t,
      side: 'coach',
      wait: const Duration(seconds: 14),
    );
    // The lesson's own page is where a press goes, on the copy too.
    String at() => app.container.read(routerProvider).state.uri.toString();
    await seconds(t, 11);
    final card = find.text('Marcus Tan').first;
    final finger = await t.startGesture(t.getCenter(card));
    while (find.byType(LastUpdatedStrip).evaluate().isNotEmpty) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pump();
    await finger.up();
    await t.pump();
    expect(at(), Routes.home, reason: 'a press under way');
    await t.tapAt(t.getCenter(card));
    await t.pump();
    expect(at(), Routes.home, reason: 'a press right after');

    await t.pump(const Duration(seconds: 1));
    await t.tapAt(t.getCenter(card));
    await seconds(t, 1);
    expect(at(), isNot(Routes.home));
    await close(t);
  });

  testPhone('on a signal too weak for any answer the kept Home stays', (
    t,
  ) async {
    await startWeak(
      t,
      side: 'coach',
      wait: const Duration(seconds: 30),
      fails: true,
    );
    await seconds(t, 70);
    expect(find.text('Last updated 8:10 am'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsWidgets);
    await close(t);
  });

  testPhone('a sign-in that has ended closes when its answer comes', (t) async {
    await startWeak(
      t,
      side: 'coach',
      wait: const Duration(seconds: 14),
      ended: true,
    );
    await seconds(t, 11);
    expect(find.text('Marcus Tan'), findsWidgets);
    await seconds(t, 10);
    expect(find.text('Marcus Tan'), findsNothing);
    expect(find.byType(LastUpdatedStrip), findsNothing);
    await close(t);
  });

  testPhone('a student on a weak signal reads why it takes long', (t) async {
    const why = 'Still trying to reach HiCoach.\nYour signal may be weak.';
    await startWeak(
      t,
      side: 'student',
      wait: const Duration(seconds: 30),
      fails: true,
    );
    await seconds(t, 3);
    expect(find.text(why), findsNothing);
    await seconds(t, 3);
    expect(find.text(why), findsOneWidget);
    await seconds(t, 26);
    expect(find.text(why), findsNothing);
    expect(find.text("Can't reach HiCoach right now."), findsOneWidget);
    await close(t);
  });

  testPhone('a copy from another day says the day', (t) async {
    final app = coachApp(() => false);
    await keep(app, at: fridayEvening);
    await app.pump(t);
    expect(find.text('Last updated Fri 11 Dec, 7:30 pm'), findsOneWidget);
  });

  testPhone("another login's copy is never shown", (t) async {
    final app = coachApp(() => false);
    await keep(app, user: 'someone-else');
    await app.pump(t);
    expect(find.text("Couldn't load your day."), findsOneWidget);
    expect(find.byType(LastUpdatedStrip), findsNothing);
  });

  testPhone('signing out deletes the kept copies', (t) async {
    final app = coachApp(() => true);
    await keep(app, schedule: true);
    await app.pump(t);
    expect(await app.lastHome.read(), isNotNull);

    unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
    await t.pumpAndSettle();
    expect(await app.lastHome.read(), isNull);
    expect(await app.lastSchedule.read(), isNull);
  });

  group('Schedule', () {
    testPhone('with no signal shows the kept weeks on Upcoming only', (
      t,
    ) async {
      final app = coachApp(() => false);
      await keep(app);
      await keep(app, schedule: true);
      await openScheduleOffline(t, app);
      expect(find.text('Marcus Tan'), findsWidgets);
      expect(find.text("Couldn't load your schedule."), findsNothing);
      expect(find.text('Last updated 8:10 am'), findsOneWidget);

      // Requests aren't kept: they are things to answer, which needs signal.
      await t.tap(find.text('Requests').first);
      await t.pumpAndSettle();
      expect(find.byType(LastUpdatedStrip), findsNothing);
    });

    testPhone('with no signal and no copy says it could not load', (t) async {
      final app = coachApp(() => false);
      await openScheduleOffline(t, app);
      expect(find.text("Couldn't load your schedule."), findsOneWidget);
    });
  });
}

Future<void> openScheduleOffline(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await t.tap(find.text('Schedule'));
  await t.pumpAndSettle();
}
