import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/features/lesson/lesson_details.dart';
import 'package:hi_coach/features/lesson/series_scope_sheet.dart';
import 'package:material_ui/material_ui.dart';

import 'lesson_support.dart';

/// Opens the sheet of [kind] over a button and remembers what it answered.
Future<List<SeriesScope?>> openSheet(
  WidgetTester t,
  SeriesSheetKind kind,
) async {
  final details = LessonDetails.fromJson(example('coach_lesson'));
  final answers = <SeriesScope?>[];
  await t.pumpWidget(
    MaterialApp(
      theme: buildHiCoachTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await showSeriesScopeSheet(context, kind: kind, details: details),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
  return answers;
}

void main() {
  testPhone('Reschedule on a series lesson offers three options', (t) async {
    await pumpLesson(t);
    await t.tap(find.text('Reschedule'));
    await t.pumpAndSettle();
    for (final s in [
      'Reschedule which lessons?',
      "Chloe's lesson repeats every Sat at 11:00 am. This one is Sat 12 Dec.",
      'This lesson only',
      'From this lesson until…',
      'This and all later lessons',
      'Go back',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  testPhone('the cancel kind offers two options', (t) async {
    await openSheet(t, SeriesSheetKind.cancel);
    for (final s in [
      'Cancel which lessons?',
      "Chloe's lesson repeats every Sat at 11:00 am. This one is Sat 12 Dec.",
      'This lesson only',
      'This and all later lessons',
      'Go back',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(find.text('From this lesson until…'), findsNothing);
  });

  for (final (label, scope) in [
    ('This lesson only', SeriesScope.thisLesson),
    ('From this lesson until…', SeriesScope.until),
    ('This and all later lessons', SeriesScope.allLater),
    ('Go back', null),
  ]) {
    testPhone('"$label" answers $scope and closes the sheet', (t) async {
      final answers = await openSheet(t, SeriesSheetKind.reschedule);
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(answers, [scope]);
      expect(find.text('Reschedule which lessons?'), findsNothing);
    });
  }

  testPhone('a one-off lesson goes straight to the picker', (t) async {
    await pumpLesson(
      t,
      change: (j) {
        j['series'] = null;
        (j['lesson'] as Map)['series'] = null;
      },
    );
    await t.tap(find.text('Reschedule'));
    await t.pumpAndSettle();
    expect(find.text('Reschedule which lessons?'), findsNothing);
    expect(find.text('Pick a new time'), findsOneWidget);
  });

  for (final label in [
    'From this lesson until…',
    'This and all later lessons',
  ]) {
    testPhone('"$label" is not a dead tap: the coming-later screen opens', (
      t,
    ) async {
      await pumpLesson(t);
      await t.tap(find.text('Reschedule'));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(find.textContaining('coming in a later update'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text("Chloe's backhand"), findsOneWidget);
    });
  }
}
