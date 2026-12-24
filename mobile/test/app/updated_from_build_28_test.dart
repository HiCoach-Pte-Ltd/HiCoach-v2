import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/offline/last_loaded.dart';
import 'package:hi_coach/core/widgets/last_updated_strip.dart';
import 'package:material_ui/material_ui.dart' show Size;

import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;

// An app that was build 28 yesterday and is this one today. What build 28 left
// in the phone's storage is in test/fixtures, written by build 28's own code
// (0792a3dec) with the example answers of its day. Don't bring those files up to
// date: they are what is on the phones.

/// The phone of a [side] with build 28's storage, some of it changed by
/// [change], opened with this app.
Future<TestApp> _updated(
  WidgetTester t,
  String side, {
  required bool Function() online,
  void Function(Map<String, String> kept)? change,
}) async {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final kept = (jsonDecode(
    File('test/fixtures/kept_by_build_28_$side.json').readAsStringSync(),
  ) as Map<String, dynamic>).cast<String, String>();
  change?.call(kept);
  FlutterSecureStorage.setMockInitialValues(kept);
  final names = ProviderContainer();
  addTearDown(names.dispose);
  final app = TestApp(
    now: DateTime.utc(2026, 12, 12, 0, 45),
    // The app's own stores, so its own names for what it keeps.
    store: names.read(tokenStoreProvider),
    lastSide: names.read(lastSideStoreProvider),
    reply: (o) => !online()
        ? offline(o)
        : switch (o.path) {
            '/api/v1/me' => jsonReply(200, {
              'user': userJson(sides: [side]),
            }),
            '/api/v1/coach/home' => jsonReply(200, readExample('coach_home')),
            '/api/v1/coach/schedule' => jsonReply(
              200,
              readExample('coach_schedule'),
            ),
            '/api/v1/student/home' => jsonReply(
              200,
              readExample('student_home'),
            ),
            _ => errorReply(404, 'not_found'),
          },
  );
  for (final (from, to) in [
    (lastLoginStoreProvider, app.lastLogin),
    (lastHomeStoreProvider, app.lastHome),
    (lastScheduleStoreProvider, app.lastSchedule),
    (lastStudentHomeStoreProvider, app.lastStudentHome),
  ]) {
    if (await names.read(from).read() case final value?) await to.write(value);
  }
  await app.pump(t);
  return app;
}

void main() {
  for (final (side, words) in [
    ('coach', 'Marcus Tan'),
    ('student', "Chloe's backhand with Daniel"),
  ]) {
    testWidgets('a $side with no signal opens on what build 28 kept', (
      t,
    ) async {
      final app = await _updated(t, side, online: () => false);
      expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
      expect(find.text('Last updated 8:10 am'), findsOneWidget);
      expect(find.text(words), findsWidgets);
    });

    testWidgets('a $side with signal is still signed in, and today\'s answer '
        'takes the place of the kept one', (t) async {
      final app = await _updated(t, side, online: () => true);
      expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
      expect(
        app.adapter.requests.first.headers['Authorization'],
        'Bearer new-token',
      );
      expect(find.byType(LastUpdatedStrip), findsNothing);
      expect(find.text(words), findsWidgets);
      final now = await LastLoaded.read(
        side == 'coach' ? app.lastHome : app.lastStudentHome,
        'u1',
      );
      expect(now?.savedAt, DateTime.utc(2026, 12, 12, 0, 45));
    });

    for (final (what, broken) in [
      ('is not JSON', '{"user":"u1","at'),
      (
        'lost everything',
        '{"user":"u1","at":"2026-12-12T00:10:00.000Z","body":{}}',
      ),
    ]) {
      testWidgets('a kept Home of a $side that $what signs nobody out', (
        t,
      ) async {
        var online = false;
        final app = await _updated(
          t,
          side,
          online: () => online,
          change: (kept) =>
              kept[side == 'coach'
                      ? 'hicoach_last_home'
                      : 'hicoach_last_student_home'] =
                  broken,
        );
        expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
        online = true;
        await t.tap(find.text('Try again').first);
        await t.pumpAndSettle();
        expect(find.text(words), findsWidgets);
      });
    }

    testWidgets(
      'a kept login of a $side that cannot be read waits for signal',
      (t) async {
        var online = false;
        final app = await _updated(
          t,
          side,
          online: () => online,
          change: (kept) => kept['hicoach_last_login'] = '{"id":1}',
        );
        expect(find.text("Can't reach HiCoach right now."), findsOneWidget);
        expect(await app.tokens.read(), 'new-token');
        online = true;
        await t.tap(find.text('Try again'));
        await t.pumpAndSettle();
        expect(find.text(words), findsWidgets);
      },
    );
  }

  testWidgets("a coach's Schedule with no signal is the one build 28 kept", (
    t,
  ) async {
    final app = await _updated(t, 'coach', online: () => false);
    app.container.read(routerProvider).go(Routes.schedule);
    await t.pumpAndSettle();
    expect(find.text('Last updated 8:10 am'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsWidgets);
  });
}
