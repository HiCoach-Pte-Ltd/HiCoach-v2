import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:material_ui/material_ui.dart' show ValueKey;

import '../links/group_class_test.dart'
    show classApp, classExample, classId, weeklyExample;
import '../links/links_test.dart' show FakeSharing, open, tapText;
import 'lesson_support.dart';

/// "Add to calendar" on a lesson or a group class, for a coach whose lessons
/// don't go into Google Calendar by themselves: the API sends
/// `calendar_file_url`.
void main() {
  const file = 'https://hicoach.app/calendar/lesson?t=signed';
  const row = ValueKey('add-to-calendar');

  testPhone('the row opens the lesson\'s calendar file', (t) async {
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

  const classFile = 'https://hicoach.app/calendar/class?t=signed';

  Map<String, dynamic> withFile(Map<String, dynamic> body) {
    (body['group_class']! as Map<String, dynamic>)['calendar_file_url'] =
        classFile;
    return body;
  }

  testPhone('a group class: the link opens its calendar file', (t) async {
    final sharing = FakeSharing();
    await open(
      t,
      classApp(
        details: withFile(classExample()),
        overrides: [sharingProvider.overrideWithValue(sharing)],
      ),
      Routes.groupClass(classId),
    );
    await tapText(t, 'Add to calendar');
    expect(sharing.opened, [Uri.parse(classFile)]);
  });

  testPhone('a week of a weekly class says it adds just that class', (t) async {
    await open(
      t,
      classApp(details: withFile(weeklyExample())),
      Routes.groupClass(classId),
    );
    expect(find.text('Add just this class to calendar'), findsOneWidget);
    expect(find.text('Add to calendar'), findsNothing);
  });

  testPhone('a group class with no file has no link', (t) async {
    await open(t, classApp(), Routes.groupClass(classId));
    expect(find.textContaining('to calendar'), findsNothing);
  });
}
