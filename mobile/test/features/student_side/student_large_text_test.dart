import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/word_split.dart';
import '../home/large_text_test.dart' show phones, testAt;
import '../students/students_screen_test.dart' show loadAppFonts;

/// A parent's app answering each screen with its example.
TestApp _app() => TestApp(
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

void main() {
  // Student app audit (21 Dec 2026): at 200% the lesson cards read
  // "11:00 / am", and the booking and holiday calendars "Mo / n", "We / d".
  for (final phone in phones) {
    for (final (name, route) in [
      ('Home', Routes.studentHome),
      ('Lessons', Routes.studentLessons),
      ('Booking', Routes.studentBook('daniel-reyes')),
      ('Holidays', Routes.studentHolidays),
    ]) {
      testAt('student $name breaks no word in the middle', phone, 2, (t) async {
        await t.runAsync(loadAppFonts);
        final app = _app();
        await app.pump(t);
        app.container.read(routerProvider).go(route);
        await t.pumpAndSettle();
        expect(splitWords(t), isEmpty);
      });
    }
  }
}
