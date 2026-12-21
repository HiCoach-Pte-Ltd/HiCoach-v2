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
}
