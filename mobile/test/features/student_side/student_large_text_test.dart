import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/student_screens.dart';
import '../../support/word_split.dart';
import '../home/large_text_test.dart' show phones, testAt;
import '../students/students_screen_test.dart' show loadAppFonts;

/// The sentences cut short with "...", but for a chat's last message, which
/// Messages shows one line of at every size.
List<String> _cut(WidgetTester t) => [
  for (final object in t.allRenderObjects)
    if (object is RenderParagraph &&
        object.attached &&
        object.didExceedMaxLines &&
        !object.text.toPlainText().startsWith('HiCoach: '))
      object.text.toPlainText(),
];

void main() {
  // The largest text an iPhone has, on the smallest one: "Messag / e" on its
  // own button, "Verifi / ed Coach" (24 Dec 2026).
  for (final (name, route) in studentScreens) {
    testAt('student $name keeps every word whole', const Size(320, 9000), 3.1, (
      t,
    ) async {
      await t.runAsync(loadAppFonts);
      await openStudent(t, studentApp(), route);
      expect(brokenWords(t), isEmpty);
      expect(_cut(t), isEmpty);
    });
  }

  // Student app audit (21 and 23 Dec 2026): at 200% the lesson cards read
  // "11:00 / am", History "Cancell / ed", the booking calendar "Mo / n".
  for (final phone in phones) {
    for (final (name, route) in studentScreens) {
      // The whole page in view, so everything on it is built.
      testAt(
        'student $name keeps every word whole',
        Size(phone.width, 9000),
        2,
        (t) async {
          await t.runAsync(loadAppFonts);
          await openStudent(t, studentApp(), route);
          expect(brokenWords(t), isEmpty);
          expect(_cut(t), isEmpty);
        },
      );
    }
    testAt(
      'joining a waiting list keeps every word whole',
      Size(phone.width, 5000),
      2,
      (t) async {
        await t.runAsync(loadAppFonts);
        await openStudent(t, studentApp(), Routes.studentClass('full'));
        await t.tap(find.text('Join the waiting list'));
        await t.pumpAndSettle();
        expect(find.text('Join automatically'), findsOneWidget);
        expect(brokenWords(t), isEmpty);
      },
    );
  }
}
