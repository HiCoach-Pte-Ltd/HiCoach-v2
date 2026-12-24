import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/dialogs.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/students/students_screen_test.dart' show loadAppFonts;
import '../../support/button_look.dart';
import '../../support/word_split.dart';

void main() {
  testWidgets('the calendar rings the day it is in Singapore, and opens on the '
      'first day left when the form\'s own has passed', (t) async {
    DateTime? picked;
    await t.pumpWidget(
      MaterialApp(
        theme: buildHiCoachTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await pickDay(
              context,
              // 9:00 pm in London: Sunday 13 December, 5:00 am in Singapore.
              now: DateTime.utc(2026, 12, 12, 21),
              initial: DateTime.utc(2026, 12, 11),
              first: DateTime.utc(2026, 12, 13),
              last: DateTime.utc(2027, 12, 13),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    final calendar = t.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(calendar.currentDate, DateTime(2026, 12, 13));
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(picked, DateTime.utc(2026, 12, 13));
  });

  // What opens a window can stand where one of its answers comes up.
  for (final (what, open) in <(String, Future<Object?> Function(BuildContext))>[
    (
      'a question',
      (context) => showHcDialog<bool>(
        context,
        (_) => const AlertDialog(actions: [HcDangerAnswer('Delete')]),
      ),
    ),
    (
      'the calendar',
      (context) => pickDay(
        context,
        now: DateTime.utc(2026, 12, 12),
        initial: DateTime.utc(2026, 12, 13),
        first: DateTime.utc(2026, 12, 13),
        last: DateTime.utc(2027, 12, 13),
      ),
    ),
  ]) {
    testWidgets('the second tap of a double tap neither closes $what nor '
        'answers in it', (t) async {
      final answers = <Object?>[];
      await t.pumpWidget(
        MaterialApp(
          theme: buildHiCoachTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => answers.add(await open(context)),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      final answer = find.text(what == 'a question' ? 'Delete' : 'OK');
      await t.tapAt(const Offset(5, 5));
      await t.tapAt(t.getCenter(answer));
      await t.pumpAndSettle();
      expect(answer, findsOneWidget);
      expect(answers, isEmpty);

      // Once it is there, its button answers and a tap outside closes it.
      await t.tap(answer);
      await t.pumpAndSettle();
      expect(answers.single, isNotNull);
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      expect(answer, findsNothing);
      expect(answers, [isNotNull, isNull]);
    });
  }

  for (final (label, scale) in [
    ('Disconnect', 1.0),
    ('Disconnect', 2.0),
    ('Stop teaching Tennis', 2.0),
  ]) {
    testWidgets('"$label" keeps its words whole at ${scale}x text on a small '
        'phone, and says yes', (t) async {
      await t.runAsync(loadAppFonts);
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      bool? answer;
      await t.pumpWidget(
        MaterialApp(
          theme: buildHiCoachTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(actions: [HcDangerAnswer(label)]),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expectDangerButton(t, label);
      expect(brokenWords(t), isEmpty);
      final words = t.renderObject<RenderParagraph>(find.text(label));
      expect(words.textAlign, TextAlign.center);

      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(answer, isTrue);
    });
  }
}
