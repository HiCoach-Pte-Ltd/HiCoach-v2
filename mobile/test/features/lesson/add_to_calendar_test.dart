import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:material_ui/material_ui.dart' show ValueKey;

import '../links/links_test.dart' show FakeSharing;
import 'lesson_support.dart';

/// "Add to calendar" on a lesson, for a coach whose lessons don't go into
/// Google Calendar by themselves: the API sends `calendar_file_url`.
void main() {
  const file = 'https://hicoach.app/calendar/lesson?t=signed';
  const row = ValueKey('add-to-calendar');

  testPhone('the row opens the lesson’s calendar file', (t) async {
    final sharing = FakeSharing();
    await pumpLesson(
      t,
      change: (j) => j['calendar_file_url'] = file,
      overrides: [sharingProvider.overrideWithValue(sharing)],
    );
    expect(find.text('Add to calendar'), findsOneWidget);
    await t.ensureVisible(find.byKey(row));
    await t.tap(find.byKey(row));
    await t.pumpAndSettle();
    expect(sharing.opened, [Uri.parse(file)]);
  });

  testPhone('no row when the API sends no file', (t) async {
    await pumpLesson(t);
    expect(find.byKey(row), findsNothing);
  });

  testPhone('an older API without the field still loads the lesson', (t) async {
    await pumpLesson(t, change: (j) => j.remove('calendar_file_url'));
    expect(find.byKey(row), findsNothing);
    expect(find.text('Student'), findsOneWidget);
  });
}
