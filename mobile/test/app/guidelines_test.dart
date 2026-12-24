import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:hi_coach/app/router.dart';

import '../features/home/home_screen_test.dart' show appWith, home;
import '../features/home/large_text_test.dart' show openMessages, testAt;
import '../features/schedule/schedule_support.dart'
    show openSchedule, scheduleApp;
import '../features/students/students_screen_test.dart'
    show loadAppFonts, openStudents;
import '../support/fake_api.dart';
import '../support/parse_example.dart';
import 'update_required_test.dart' show updateApp, updateRequiredJson;

TestApp _student() => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 12, 0, 45),
  reply: (o) => switch (o.path) {
    '/api/v1/me' => jsonReply(200, {
      'user': userJson(sides: ['student']),
    }),
    '/api/v1/student/home' => jsonReply(200, readExample('student_home')),
    '/api/v1/student/lessons' => jsonReply(200, readExample('student_lessons')),
    '/api/v1/student/coaches/daniel-reyes/booking' => jsonReply(
      200,
      readExample('student_booking'),
    ),
    '/api/v1/student/holidays' => jsonReply(
      200,
      readExample('student_holidays'),
    ),
    _ => errorReply(404, 'not_found'),
  },
);

/// An app on [side] that answers `/api/v1/<side>/<name>` with the example
/// `<side>_<name>.json` where there is one, and the notices list with its own.
TestApp answering(String side) => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 12, 0, 45),
  reply: (o) {
    if (o.path == '/api/v1/me') {
      return jsonReply(200, {
        'user': userJson(sides: [side]),
      });
    }
    if (o.path == '/api/v1/notifications') {
      return jsonReply(200, readExample('notifications'));
    }
    final prefix = '/api/v1/$side/';
    if (o.path.startsWith(prefix)) {
      final rest = o.path.substring(prefix.length);
      // One lesson: /lessons/<id> answers with `<side>_lesson`.
      final name = rest.startsWith('lessons/')
          ? '${side}_lesson'
          : '${side}_$rest';
      if (File('../docs/api/examples/$name.json').existsSync()) {
        return jsonReply(200, readExample(name));
      }
    }
    return errorReply(404, 'not_found');
  },
);

/// What a screen reader finds on the main screens: everything it can tap has
/// words on the same node (a card read as one button, not a wordless tap
/// above its words), and each is at least 44 by 44, the smallest target
/// docs/brand.md and CLAUDE.md allow. Flutter's text contrast check is left
/// out: it measures the tab bar's icon with its label and reports 1.2 to 1,
/// where the label's own Grey on Paper passes (hicoach_theme_test.dart).
Future<void> _check(WidgetTester t) async {
  final h = t.ensureSemantics();
  await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
  h.dispose();
}

void main() {
  testAt(
    'a screen reader opens the next lesson from its card',
    const Size(390, 844),
    1,
    (t) async {
      final h = t.ensureSemantics();
      final app = _student();
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentHome);
      await t.pumpAndSettle();
      // Throws unless the node with the card's words can be tapped itself.
      t.semantics.tap(find.semantics.byLabel(RegExp("Chloe's backhand")));
      await t.pumpAndSettle();
      // The lesson page opened and asked for its lesson.
      expect(
        app.adapter.requests.map((r) => r.path),
        contains(startsWith('/api/v1/student/lessons/')),
      );
      h.dispose();
    },
  );

  for (final (name, route) in [
    ('Home', Routes.studentHome),
    ('Lessons', Routes.studentLessons),
    ('Booking', Routes.studentBook('daniel-reyes')),
    ('Holidays', Routes.studentHolidays),
    ('Account', Routes.studentAccount),
  ]) {
    testAt('student $name', const Size(390, 844), 1, (t) async {
      await t.runAsync(loadAppFonts);
      final app = _student();
      await app.pump(t);
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      await _check(t);
    });
  }
  testAt('Update required', const Size(390, 844), 1, (t) async {
    await t.runAsync(loadAppFonts);
    await updateApp((_) => jsonReply(200, updateRequiredJson)).pump(t);
    await _check(t);
    // One line of text and one button: here the contrast check applies.
    await expectLater(t, meetsGuideline(textContrastGuideline));
  });
  testAt('coach Home', const Size(390, 844), 1, (t) async {
    await t.runAsync(loadAppFonts);
    await appWith(
      home(),
      requests: readExample('coach_requests') as Map<String, dynamic>,
    ).pump(t);
    await _check(t);
  });
  testAt('coach Schedule', const Size(390, 844), 1, (t) async {
    await t.runAsync(loadAppFonts);
    await openSchedule(t, scheduleApp());
    await _check(t);
  });
  testAt('coach Messages', const Size(390, 844), 1, (t) async {
    await t.runAsync(loadAppFonts);
    await openMessages(t);
    await _check(t);
  });
  testAt('coach Students', const Size(390, 844), 1, (t) async {
    await t.runAsync(loadAppFonts);
    await openStudents(t);
    await _check(t);
  });

  for (final (side, name, route) in [
    ('student', 'Find a coach', Routes.studentFind),
    ('student', 'Your packages', Routes.studentPackages),
    ('student', 'Payments', Routes.studentPayments),
    ('student', 'Your children', Routes.studentChildren),
    ('student', 'Notifications', Routes.studentNotices),
    ('student', 'a lesson', Routes.studentLesson('lsn_1')),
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
    testAt('$side $name', const Size(390, 844), 1, (t) async {
      await t.runAsync(loadAppFonts);
      final app = answering(side);
      await app.pump(t);
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      // The screen loaded from its example, not its error line.
      expect(find.textContaining("Couldn't"), findsNothing);
      await _check(t);
    });
  }
}
