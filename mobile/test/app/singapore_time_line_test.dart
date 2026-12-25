import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import '../support/coach_screens.dart';
import '../support/student_screens.dart';

/// A page that says until when something is free says whose time that is, once,
/// to a phone that isn't on Singapore's time.
void main() {
  final line = find.text('Times are Singapore time.');
  const says = {
    'Schedule', 'Requests', 'A lesson', 'A lesson cancelled late', //
    'A group class', 'Booking', 'A weekly request', 'A lesson link',
    'A full class',
  };

  for (final (side, screens) in [
    ('coach', coachScreens),
    ('student', studentScreens),
  ]) {
    for (final (name, route) in screens) {
      testWidgets('$side, $name, in London', (t) async {
        final app = side == 'coach' ? coachApp() : studentApp();
        app.phoneOffset = Duration.zero;
        await app.pump(t);
        app.container.read(routerProvider).go(route);
        await t.pumpAndSettle();
        expect(line, findsNWidgets(says.contains(name) ? 1 : 0));
      });
    }
  }

  testWidgets('not on a phone with the time of Singapore', (t) async {
    await openStudent(t, studentApp(), Routes.studentLesson('l1'));
    expect(line, findsNothing);
  });
}
