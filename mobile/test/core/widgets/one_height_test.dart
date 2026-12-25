import 'dart:async';

import 'package:flutter/services.dart' show JSONMessageCodec;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/students/students_screen_test.dart' show loadAppFonts;
import '../../support/pump.dart';

/// Alone in its file: letters load once for all the tests of a file.
void main() {
  testWidgets('a card fits its words again when their letters arrive late', (
    t,
  ) async {
    Widget card(Key key) => wrap(
      Center(
        child: SizedBox(
          width: 350,
          child: HcLessonCard(key: key, lesson: chloe),
        ),
      ),
    );
    double height() => t.getSize(find.byType(HcLessonCard)).height;

    await t.pumpWidget(card(const ValueKey('early')));
    final before = height();
    await t.runAsync(loadAppFonts);
    await t.pump();
    await t.pump();
    final after = height();
    await t.pumpWidget(card(const ValueKey('late')));
    expect(before, isNot(height()), reason: 'the letters change the height');
    expect(after, height());
  });

  testWidgets('letters may arrive in the middle of a frame, or as the card '
      'goes', (t) async {
    void arriveMidFrame() => t.binding.scheduleFrameCallback(
      (_) => scheduleMicrotask(
        () => t.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/system',
          const JSONMessageCodec().encodeMessage({'type': 'fontsChange'}),
          (_) {},
        ),
      ),
    );

    await t.pumpWidget(wrap(HcLessonCard(lesson: chloe)));
    arriveMidFrame();
    await t.pump();
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('Chloe (Lisa Moh)'), findsOneWidget);

    arriveMidFrame();
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
