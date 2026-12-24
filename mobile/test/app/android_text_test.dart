import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/layout/wide_layout.dart';
import 'package:material_ui/material_ui.dart';

import '../features/students/students_screen_test.dart' show loadAppFonts;
import '../support/android_text.dart';
import '../support/coach_screens.dart';
import '../support/fake_api.dart';
import '../support/student_screens.dart';
import '../support/word_split.dart';

/// Android 14 and later grows small words more than big ones, so a size of 100
/// stays 100 at any setting. The app measured with 100, and never gave those
/// phones its layouts for large text: "Decline" was broken inside the word and
/// students' names were cut (24 Dec 2026).
void main() {
  testWidgets("Android's largest text is large text", (t) async {
    late BuildContext at;
    await t.pumpWidget(
      MaterialApp(
        home: androidText(
          Builder(
            builder: (context) {
              at = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(HcLayout.textSizeOf(at), 2);
    expect(HcLayout.largeTextOf(at), isTrue);
  });

  for (final (side, screens, make) in [
    ('coach', coachScreens, coachApp),
    ('student', studentScreens, studentApp),
  ]) {
    testWidgets("every $side screen keeps its words whole at Android's largest "
        'text on a small phone', (t) async {
      t.view
        ..devicePixelRatio = 1
        // As wide as many Android phones, and long, so a list draws it all.
        ..physicalSize = const Size(360, 4000);
      addTearDown(t.view.reset);
      await t.runAsync(loadAppFonts);
      final broken = <String>[];
      for (final (name, route) in screens) {
        final TestApp app = make();
        await app.pump(t, around: androidText);
        app.container.read(routerProvider).go(route);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: name);
        broken.addAll([for (final word in brokenWords(t)) '$name: $word']);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(minutes: 1));
      }
      expect(broken, isEmpty);
    });
  }
}
