import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/features/lesson/lesson_details.dart';
import 'package:hi_coach/features/lesson/series_scope_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../home/large_text_test.dart' show testAt;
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
      'This and all future lessons',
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
      'This and all future lessons',
      'Go back',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(find.text('From this lesson until…'), findsNothing);
  });

  for (final (label, scope) in [
    ('This lesson only', SeriesScope.thisLesson),
    ('From this lesson until…', SeriesScope.until),
    ('This and all future lessons', SeriesScope.allLater),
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

  for (final (button, title, next) in [
    ('Reschedule', 'Reschedule which lessons?', 'Pick a new time'),
    ('Cancel', 'Cancel which lessons?', 'Why are you cancelling?'),
    ('Edit details', 'Change which lessons?', 'Save'),
  ]) {
    testPhone('$button, then Go back: nothing more is asked', (t) async {
      await pumpLesson(t);
      await t.ensureVisible(find.text(button));
      await t.pumpAndSettle();
      await t.tap(find.text(button));
      await t.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await t.tap(find.text('Go back'));
      await t.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(find.text(next), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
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

  for (final (name, phone, text, stays) in [
    ('stay under what a sheet says', const Size(320, 568), 1.0, true),
    ('scroll with it at large text', const Size(320, 568), 2.0, false),
    ('scroll with it on a phone on its side', const Size(568, 320), 1.0, false),
  ]) {
    testAt("a sheet's title and buttons $name", phone, text, (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildHiCoachTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showLessonSheet<void>(
                  context,
                  (_) => LessonSheetBody(
                    top: const [Text('Skip weeks')],
                    page: [for (var i = 0; i < 30; i++) Text('Week $i')],
                    foot: [
                      TextButton(
                        onPressed: () {},
                        child: const Text('Go back'),
                      ),
                    ],
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(
        find.text('Go back').hitTestable(),
        stays ? findsOneWidget : findsNothing,
      );
      await t.ensureVisible(find.text('Week 29'));
      await t.pumpAndSettle();
      expect(
        find.text('Skip weeks').hitTestable(),
        stays ? findsOneWidget : findsNothing,
      );
      await t.ensureVisible(find.text('Go back'));
      await t.pumpAndSettle();
      expect(find.text('Go back').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('the second tap of a double tap neither closes the sheet nor '
      'picks something in it', (tester) async {
    for (final still in [false, true]) {
      String? answer = 'nothing yet';
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHiCoachTheme(),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async => answer = await showLessonSheet(
                      context,
                      (context) => SizedBox(
                        height: 200,
                        child: TextButton(
                          onPressed: () => Navigator.pop(context, 'picked'),
                          child: const Text('Pick'),
                        ),
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final button = tester.getCenter(find.text('Open'));
      await tester.tapAt(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tapAt(button);
      await tester.tap(find.text('Pick'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Pick'), findsOneWidget);

      // Once it is there, a tap outside closes it and a button answers.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('Pick'), findsNothing);
      expect(answer, isNull);
      await tester.tapAt(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pick'));
      await tester.pumpAndSettle();
      expect(answer, 'picked');
    }
  });
}
