import 'dart:async';

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show CircularProgressIndicator, Scrollable, Size, SizedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/router.dart';

import '../features/home/large_text_test.dart' show testAt;
import '../support/fake_api.dart';

/// An app on [side] whose server fails every request but the sign-in check.
TestApp _slow(String side) => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 12, 0, 45),
  reply: (o) => o.path == '/api/v1/me'
      ? jsonReply(200, {
          'user': userJson(sides: [side]),
        })
      : Completer<ResponseBody>().future,
);

void main() {
  for (final (side, name, route) in [
    ('student', 'Home', Routes.studentHome),
    ('student', 'Lessons', Routes.studentLessons),
    ('student', 'Booking', Routes.studentBook('daniel-reyes')),
    ('student', 'Holidays', Routes.studentHolidays),
    ('student', 'Account', Routes.studentAccount),
    ('student', 'Messages', Routes.studentMessages),
    ('student', 'Find a coach', Routes.studentFind),
    ('student', 'Your packages', Routes.studentPackages),
    ('student', 'Your children', Routes.studentChildren),
    ('student', 'Notifications', Routes.studentNotices),
    ('student', 'a lesson', Routes.studentLesson('lsn_1')),
    ('coach', 'Home', Routes.home),
    ('coach', 'Schedule', Routes.schedule),
    ('coach', 'Students', Routes.students),
    ('coach', 'Messages', Routes.messages),
    ('coach', 'Wallet', Routes.wallet),
    ('coach', 'Earnings', Routes.earnings),
    ('coach', 'Stats', Routes.stats),
    ('coach', 'Settings', Routes.settings),
    ('coach', 'Notifications', Routes.notices),
    ('coach', 'Packages', Routes.settingsPackages),
    ('coach', 'Promo codes', Routes.settingsPromoCodes),
    ('coach', 'New promo code', Routes.settingsPromoCodeNew),
    ('coach', 'a lesson', Routes.lesson('lsn_1')),
  ]) {
    testAt('$side $name, slow server', const Size(390, 844), 1, (t) async {
      final app = _slow(side);
      // Not app.pump: it waits for animations to end, and a spinner never does.
      addTearDown(app.container.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: app.container,
          child: const HiCoachApp(),
        ),
      );
      // Let start-up (the token read and /me) finish, off the splash.
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      final router = app.container.read(routerProvider);
      router.go(route);
      // Long enough for the page to finish sliding in, so the one under it
      // goes offstage.
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(router.state.uri.toString(), route);
      // Settings keeps its lesson rules below the fold of a lazy list.
      final spinner = find.byType(CircularProgressIndicator);
      if (spinner.hitTestable().evaluate().isEmpty) {
        await t.scrollUntilVisible(
          spinner,
          300,
          scrollable: find.byType(Scrollable).last,
        );
        await t.ensureVisible(spinner.first);
        await t.pump();
      }
      // On top, not on a screen underneath.
      expect(spinner.hitTestable(), findsWidgets);
      // Close the app and let its timers (polling, time-outs) run out.
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 5));
    });
  }
}
