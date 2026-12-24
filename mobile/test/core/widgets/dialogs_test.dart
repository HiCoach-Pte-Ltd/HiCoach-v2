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
