import 'dart:io';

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

  test('no screen measures its room with a size Android leaves as it is', () {
    final wrong = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final m in RegExp(
            r'textScaler(?:Of\(context\))?\s*\.scale\((\d+)',
          ).allMatches(file.readAsStringSync()))
            // 1 is the smallest text; 30 is the largest the app writes with.
            if (int.parse(m.group(1)!) > 30) '${file.path}: ${m.group(0)}',
    ];
    expect(wrong, isEmpty, reason: 'use HcLayout.textSizeOf');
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
