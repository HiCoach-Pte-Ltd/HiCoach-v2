import 'dart:typed_data' show ByteData;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/lesson/series_scope_sheet.dart'
    show showLessonSheet;
import 'package:hi_coach/features/student_side/coach_video_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/student_screens.dart';
import 'guidelines_test.dart' show answering;

const _clock = Rect.fromLTWH(0, 0, 390, 44);

/// The phone's clock can be read: light over a dark top, dark over a light
/// one. Seen on Android, 23 Dec 2026: dark on dark on three coach screens.
Future<void> _readable(WidgetTester t, String where) async {
  final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
  final style = layer.find<SystemUiOverlayStyle>(
    Offset(_clock.width / 2, _clock.height / 2),
  )!;
  final light = style.statusBarIconBrightness == Brightness.light;
  // The iPhone is told the brightness of what lies behind it.
  expect(
    style.statusBarBrightness,
    light ? Brightness.dark : Brightness.light,
    reason: where,
  );
  late ByteData pixels;
  await t.runAsync(() async {
    final image = await layer.toImage(_clock);
    pixels = (await image.toByteData())!;
    image.dispose();
  });
  // Beside the left edge, under the first digit.
  final at = (22 * _clock.width.toInt() + 30) * 4;
  final behind = Color.fromARGB(
    255,
    pixels.getUint8(at),
    pixels.getUint8(at + 1),
    pixels.getUint8(at + 2),
  ).computeLuminance();
  final ink = light ? 1.0 : 0.0;
  final contrast = light
      ? (ink + 0.05) / (behind + 0.05)
      : (behind + 0.05) / (ink + 0.05);
  expect(contrast, greaterThan(3), reason: '$where: clock over $behind');
}

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 44);
    addTearDown(t.view.reset);
  }

  /// At the top, scrolled down, and under an open sheet.
  Future<void> walk(WidgetTester t, String name) async {
    await _readable(t, name);
    final lists = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    if (lists.evaluate().isNotEmpty) {
      await t.dragFrom(const Offset(195, 600), const Offset(0, -450));
      await t.pumpAndSettle();
      await _readable(t, '$name, scrolled');
    }
    final page = find.byType(Scaffold).last;
    showLessonSheet<void>(
      t.element(page),
      (_) => const SizedBox(height: 200),
    ).ignore();
    await t.pumpAndSettle();
    await _readable(t, '$name, under a sheet');
  }

  for (final (name, route) in studentScreens) {
    testWidgets('student: $name', (t) async {
      phone(t);
      await openStudent(t, studentApp(), route);
      await walk(t, name);
    });
  }

  for (final route in [
    for (var tab = 0; tab < 5; tab++) Routes.forTab(tab),
    Routes.notices,
    Routes.invite,
    Routes.lessonLink,
    Routes.holiday,
    Routes.holidays,
    Routes.holidayWho,
    Routes.studentsAway,
    Routes.newChat,
    Routes.lesson('lsn_1'),
    Routes.earnings,
    Routes.stats,
    Routes.setup,
    Routes.setupSport,
    Routes.setupPhoto,
    Routes.setupRate,
    Routes.setupHours,
    Routes.settings,
    Routes.settingsRates,
    Routes.settingsNotifications,
    Routes.settingsNumber,
    Routes.settingsBankAccount,
    Routes.settingsIdCheck,
    Routes.settingsReviews,
    Routes.settingsPromoCodes,
    Routes.settingsPromoCodeNew,
    Routes.settingsPackages,
    Routes.settingsCalendar,
    Routes.settingsCloseAccount,
    Routes.packageNew,
    Routes.packageSend,
  ]) {
    testWidgets('coach: $route', (t) async {
      phone(t);
      final app = answering('coach');
      await app.pump(t);
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      await walk(t, route);
    });
  }

  testWidgets("a coach's video", (t) async {
    phone(t);
    await openStudent(t, studentApp(), Routes.studentHome);
    Navigator.of(t.element(find.byType(Scaffold).last))
        .push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const CoachVideoScreen(url: 'https://example.invalid/v.mp4'),
          ),
        )
        .ignore();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await _readable(t, 'video');
  });

  for (final route in [
    Routes.signIn,
    Routes.signInEmail,
    Routes.signInForgot,
  ]) {
    testWidgets('signed out: $route', (t) async {
      phone(t);
      final app = TestApp(reply: (_) => errorReply(404, 'not_found'));
      await app.pump(t);
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      await _readable(t, route);
    });
  }
}
