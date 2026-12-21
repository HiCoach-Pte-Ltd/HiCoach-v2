import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, Size;
import 'package:hi_coach/app/router.dart';

import '../features/home/large_text_test.dart' show testAt;
import '../support/fake_api.dart';

/// An app on [side] whose server fails every request but the sign-in check.
TestApp _failing(String side) => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 12, 0, 45),
  reply: (o) => o.path == '/api/v1/me'
      ? jsonReply(200, {
          'user': userJson(sides: [side]),
        })
      : errorReply(500, 'server_error'),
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
    testAt('$side $name, server down', const Size(390, 844), 1, (t) async {
      final app = _failing(side);
      await app.pump(t);
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      // Settings keeps its lesson rules below the fold of a lazy list.
      if (find.text('Try again').evaluate().isEmpty) {
        await t.scrollUntilVisible(
          find.text('Try again'),
          300,
          scrollable: find.byType(Scrollable).last,
        );
      }
      expect(find.text('Try again'), findsWidgets);
    });
  }
}
