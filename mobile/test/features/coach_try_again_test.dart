import 'dart:convert';

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/coach_examples.dart';
import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;
import 'links/links_test.dart' show inviteJson;
import 'schedule/schedule_support.dart' show testPhone;

const _id = '0b8a1c5e-9f7d-4f0e-8d55-2f6f1b1c9a01';
final _tennis =
    ((readExample('coach_sports')! as Map)['sports'] as List).first['id']
        as String;

/// A coach's app at [route], where the examples are the server's answers.
/// [instead] can answer the read of [path] first.
Future<void> _open(
  WidgetTester t,
  String route,
  String path,
  ResponseBody? Function(Object? example) instead,
) async {
  final app = TestApp(
    token: 'tok',
    now: DateTime.utc(2026, 12, 12, 0, 45),
    reply: (o) {
      final json = o.path == '/api/v1/coach/invited_students'
          ? inviteJson()
          : coachExample(o);
      final own = o.path == '/api/v1/coach/$path' ? instead(json) : null;
      return own ??
          (json == null ? errorReply(404, 'not_found') : jsonReply(200, json));
    },
  );
  await app.pump(t);
  app.container.read(routerProvider).go(route);
  await t.pumpAndSettle();
  // The lessons taught are a list of their own on Schedule.
  if (path == 'lessons') {
    await t.tap(find.text('Completed'));
    await t.pumpAndSettle();
  }
}

/// A coach's screens that couldn't be read, and that were read a while ago.
void main() {
  // The screen, its address, what it couldn't read, and words of the answer.
  for (final (name, route, path, words) in [
    ('Home', Routes.home, 'home', 'Month to date'),
    ('Month by month', Routes.home, 'earnings_trend', 'Month by month'),
    ("Home's requests", Routes.home, 'requests', 'Requests waiting'),
    ('Schedule', Routes.schedule, 'schedule', 'Marcus Tan'),
    ('Requests', Routes.scheduleRequests, 'requests', 'James Wu'),
    ('Completed', Routes.schedule, 'lessons', 'Condo court, Bukit Timah'),
    ('a lesson', Routes.lesson(_id), 'lessons/$_id', 'Lisa books the court'),
    (
      'a class',
      Routes.groupClass(_id),
      'group_classes/$_id',
      'Who can find it',
    ),
    ('Students', Routes.students, 'students/overview', '3 students'),
    ('a student', Routes.student(_id), 'students/$_id', 'Chloe'),
    ('Wallet', Routes.wallet, 'wallet', r'S$1,399.56'),
    ('Earnings', Routes.earnings, 'earnings', 'December 2026'),
    ('Income', Routes.earnings, 'income_statement', r'S$13,701.60'),
    ('Travel', Routes.earnings, 'travel', _travel),
    ('Stats', Routes.stats, 'stats', 'December 2026'),
    ('Bank account', Routes.settingsBankAccount, 'bank_account', _bank),
    ('Packages', Routes.settingsPackages, 'packages', '10 hours of tennis'),
    ('New package', Routes.packageNew, 'packages', 'Weeks the credit lasts'),
    ('Send a package', Routes.packageSend, 'packages', _package),
    ('Settings', Routes.settings, 'settings', '24 hours before'),
    ('Close', Routes.settingsCloseAccount, 'account_closure', _close),
    ('Sports and rates', Routes.settingsRates, 'sports', 'Tennis'),
    ('Planned rises', Routes.settingsRates, 'price_changes', 'Call off'),
    ('Class rates', Routes.classRates(_tennis), 'sports', 'Most students'),
    ('New rate', Routes.priceChange(_tennis), 'sports', 'Continue'),
    ('New code', Routes.settingsPromoCodeNew, 'promo_codes', 'Works on'),
    ('Your holidays', Routes.holidays, 'holidays', 'Thu 24 – Sun 27 Dec'),
    ('Invite', Routes.invite, 'invited_students', 'hicoach.app/daniel-reyes'),
    ('Weekly hours', Routes.setupHours, 'weekly_hours', '7:00 am – 10:00 am'),
    ('Photo', Routes.setupPhoto, 'media', 'Video added'),
    ('Your rate', Routes.setupRate, 'sports', r'S$80 an hour'),
    ('What you teach', Routes.setupSport, 'sports', 'You teach'),
    ('Get set up', Routes.setup, 'setup', 'Rate and packages'),
  ]) {
    testPhone("$name couldn't be read: the button reads it again", (t) async {
      // An answer the app can't read. After one that didn't come it would try
      // again by itself, with or without the button.
      var broken = true;
      await _open(
        t,
        route,
        path,
        (_) => broken ? jsonReply(200, <String, Object?>{}) : null,
      );
      final shown = find.text(words, skipOffstage: false);
      final again = find.text(
        path == 'earnings_trend' ? 'Reload' : 'Try again',
        skipOffstage: false,
      );
      expect(shown, findsNothing);
      await t.ensureVisible(again);
      await t.pumpAndSettle();
      broken = false;
      await t.tap(again);
      await t.pumpAndSettle();
      expect(shown, findsWidgets);
    });
  }

  // As above; the words were others when the screen was read.
  for (final (name, route, path, words) in [
    ('Schedule', Routes.schedule, 'schedule', 'Marcus Tan'),
    ('Requests', Routes.scheduleRequests, 'requests', 'James Wu'),
    ('Completed', Routes.schedule, 'lessons', 'Condo court, Bukit Timah'),
    ('Students', Routes.students, 'students/overview', '3 students'),
    ('A student', Routes.student(_id), 'students/$_id', _credit),
    ('Wallet', Routes.wallet, 'wallet', 'Paid on Sun 6 Dec'),
    ('Earnings', Routes.earnings, 'earnings', 'December 2026'),
    ('Reviews', Routes.settingsReviews, 'reviews', 'Patient with Chloe.'),
  ]) {
    testPhone('$name pulled down shows what the server has now', (t) async {
      const before = 'From before';
      var old = true;
      await _open(
        t,
        route,
        path,
        (json) => old
            ? jsonReply(
                200,
                jsonDecode(jsonEncode(json).replaceAll(words, before)),
              )
            : null,
      );
      expect(find.text(before), findsWidgets);
      expect(find.text(words), findsNothing);
      old = false;
      // By its left edge, where nothing else takes the finger.
      await t.flingFrom(
        t.getTopLeft(find.byType(RefreshIndicator).first) + const Offset(8, 8),
        const Offset(0, 400),
        1000,
      );
      await t.pumpAndSettle();
      expect(find.text(before), findsNothing);
      expect(find.text(words), findsWidgets);
    });
  }
}

const _travel =
    'What an hour brings in once the drive to the lesson counts too.';
const _bank = 'DBS / POSB account ending 4321';
const _package = r'10 hours of tennis · S$750';
const _close = 'Finish these first';
const _credit = 'Lisa has 3 h of tennis credit left, expires 30 Nov 2027';
