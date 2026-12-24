import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/features/lesson/sure_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/button_look.dart';
import '../../support/word_split.dart';
import '../students/students_screen_test.dart' show loadAppFonts;

void main() {
  bool? answer;

  Future<void> ask(WidgetTester t, SureSheet sheet) async {
    answer = null;
    await t.pumpWidget(
      MaterialApp(
        theme: buildHiCoachTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await askSure(context, sheet),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
  }

  testWidgets('only the button is a yes', (t) async {
    const sheet = SureSheet(
      title: 'Delete this package?',
      line: 'No one can buy it again.',
      label: 'Delete',
    );
    await ask(t, sheet);
    expect(find.text('Delete this package?'), findsOneWidget);
    expect(find.text('No one can buy it again.'), findsOneWidget);
    expectDangerButton(t, 'Delete');
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(answer, isTrue);

    await ask(t, sheet);
    await t.tap(find.text('Keep it'));
    await t.pumpAndSettle();
    expect(answer, isFalse);

    // Beside it, over the page.
    await ask(t, sheet);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(answer, isFalse);
  });

  testWidgets('at twice the text size on a small phone every word is whole', (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await ask(
      t,
      const SureSheet(
        title: 'Disconnect Google Calendar?',
        line: 'You can connect again any time.',
        label: 'Disconnect',
      ),
    );
    expect(brokenWords(t), isEmpty);
    expect(t.takeException(), isNull);
  });
}
