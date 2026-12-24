import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/app/app.dart';
import 'package:dio/dio.dart' show ResponseBody;
import 'package:hi_coach/core/widgets/pressable.dart';
import 'package:hi_coach/core/widgets/tab_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/students/students_screen_test.dart' show loadAppFonts;
import '../support/fake_api.dart';
import '../features/home/home_screen_test.dart' show saturdayMorning;

/// Very large text on a small phone: what the screens do at 200%.
/// Set SHOT_DIR to save what each screen drew as a picture.
Future<void> _shot(WidgetTester t, String name) async {
  final dir = Platform.environment['SHOT_DIR'];
  if (dir == null) return;
  await t.runAsync(() async {
    final boundary = t.renderObject(
      find.byType(RepaintBoundary).first,
    ) as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void _phone(WidgetTester t, double w, double h, {double text = 2}) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

/// True when [label]'s one line was cut (it broke inside the word).
bool _cut(WidgetTester t, String label) =>
    t.renderObject<RenderParagraph>(find.text(label)).didExceedMaxLines;

Widget _bar(Widget bar) => MaterialApp(
  theme: buildHiCoachTheme(),
  home: Scaffold(body: const SizedBox.expand(), bottomNavigationBar: bar),
);

void main() {
  testWidgets('the coach tab bar keeps every word whole at 200% text', (
    t,
  ) async {
    _phone(t, 390, 844);
    await t.runAsync(loadAppFonts);
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      RepaintBoundary(
        child: _bar(HcTabBar(currentIndex: 0, onSelected: (_) {})),
      ),
    );
    await _shot(t, 'coach-tab-bar-390-200');
    for (final l in ['Home', 'Schedule', 'Students', 'Messages', 'Wallet']) {
      expect(_cut(t, l), isFalse, reason: '$l is cut');
      // A screen reader still hears the whole word.
      expect(find.bySemanticsLabel(l), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('the student tab bar keeps every word whole at 200% text', (
    t,
  ) async {
    _phone(t, 390, 844);
    await t.runAsync(loadAppFonts);
    await t.pumpWidget(
      RepaintBoundary(
        child: _bar(HcStudentTabBar(currentIndex: 2, onSelected: (_) {})),
      ),
    );
    await _shot(t, 'student-tab-bar-390-200');
    for (final l in ['Home', 'Lessons', 'Messages', 'Account']) {
      expect(_cut(t, l), isFalse, reason: '$l is cut');
    }
  });

  // At 320 "Messages" read "Message" (23 Dec 2026).
  for (final width in [320.0, 360.0, 390.0]) {
    for (final text in [1.0, 1.3, 2.0]) {
      testWidgets('both tab bars draw every word whole and full size at $width '
          'wide, $text text', (t) async {
        _phone(t, width, 568, text: text);
        await t.runAsync(loadAppFonts);
        for (final (name, bar, labels) in [
          (
            'coach',
            HcTabBar(currentIndex: 3, onSelected: (_) {}, unreadMessages: 12),
            ['Home', 'Schedule', 'Students', 'Messages', 'Wallet'],
          ),
          (
            'student',
            HcStudentTabBar(currentIndex: 2, onSelected: (_) {}),
            ['Home', 'Lessons', 'Messages', 'Account'],
          ),
        ]) {
          await t.pumpWidget(RepaintBoundary(child: _bar(bar)));
          await _shot(t, '$name-tab-bar-${width.toInt()}-$text');
          expect(t.takeException(), isNull);
          var right = 0.0;
          for (final l in labels) {
            final word = find.text(l);
            // As wide on the screen as the word is: neither cut nor shrunk.
            final needs = t
                .renderObject<RenderParagraph>(word)
                .getMaxIntrinsicWidth(double.infinity);
            final drawn = t.getRect(word);
            expect(drawn.width, moreOrLessEquals(needs, epsilon: 0.5));
            expect(drawn.left, greaterThanOrEqualTo(right), reason: l);
            right = drawn.right;
            final tab = find.ancestor(
              of: word,
              matching: find.byType(HcPressable),
            );
            expect(t.getSize(tab).width, greaterThanOrEqualTo(44), reason: l);
          }
          expect(right, lessThanOrEqualTo(width));
        }
      });
    }
  }

  testWidgets('the sign-in screen scrolls at 200% text on a 320 by 640 phone', (
    t,
  ) async {
    _phone(t, 320, 640);
    await t.runAsync(loadAppFonts);
    final app = TestApp(reply: (_) => errorReply(401, 'unauthorized'));
    await app.pump(t);
    await _shot(t, 'sign-in-320x640-200');
    expect(t.takeException(), isNull, reason: 'it overflowed');
    // The last line is reachable by scrolling.
    final terms = find.text('privacy policy');
    await t.ensureVisible(terms);
    await t.pumpAndSettle();
    expect(t.getBottomLeft(terms).dy, lessThanOrEqualTo(640));
    await t.dragUntilVisible(
      find.text('Your lessons.'),
      find.byType(SingleChildScrollView).first,
      const Offset(0, 300),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('the sign-in screen is unchanged at normal text', (t) async {
    _phone(t, 390, 844, text: 1);
    await t.runAsync(loadAppFonts);
    final app = TestApp(reply: (_) => errorReply(401, 'unauthorized'));
    await app.pump(t);
    expect(t.takeException(), isNull);
    expect(
      t.getBottomLeft(find.text('privacy policy')).dy,
      lessThanOrEqualTo(844),
    );
    await _shot(t, 'sign-in-390-100');
  });

  testWidgets('the coach loading circle is readable on paper (3 to 1)', (
    t,
  ) async {
    _phone(t, 390, 844, text: 1);
    final never = Completer<ResponseBody>();
    final app = TestApp(
      token: 'tok',
      now: saturdayMorning,
      reply: (o) => switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': userJson()}),
        _ => never.future,
      },
    );
    addTearDown(app.container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const HiCoachApp(),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await _shot(t, 'coach-loading-390');
    final circle = t.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    final color =
        circle.color ??
        ProgressIndicatorTheme.of(
          t.element(find.byType(CircularProgressIndicator)),
        ).color!;
    final paper = HiCoachColors.brand.paper;
    final hi = [color, paper].map((c) => c.computeLuminance()).toList()..sort();
    expect((hi.last + 0.05) / (hi.first + 0.05), greaterThanOrEqualTo(3));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 2));
  });
}
