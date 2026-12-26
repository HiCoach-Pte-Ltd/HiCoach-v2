import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/lesson/series_scope_sheet.dart';
import 'package:hi_coach/features/lesson/week_picker_sheet.dart';
import 'package:material_ui/material_ui.dart' show Scaffold, Size;

import '../support/fake_api.dart';
import '../support/parse_example.dart';

/// While the server takes its time, each of the coach's screens says it is
/// loading, and after 5 seconds why it takes long, as the student's do.
void main() {
  const id = '6f1d2c3a-0c55-4a8e-9d1e-2b7c5a9e1f01';
  const why = 'Still trying to reach HiCoach.\nYour signal may be weak.';

  for (final screen in [
    Routes.students,
    Routes.student(id),
    Routes.messages,
    Routes.newChat,
    Routes.chat(id),
    Routes.wallet,
    Routes.schedule,
    Routes.earnings,
    Routes.invite,
    Routes.lesson(id),
    Routes.groupClass(id),
    Routes.setup,
    Routes.settings,
    Routes.settingsRates,
    Routes.priceChange(id),
    Routes.classRates(id),
    Routes.settingsBankAccount,
    Routes.settingsIdCheck,
    Routes.settingsCalendar,
    Routes.settingsNotifications,
    Routes.settingsReviews,
    Routes.settingsCloseAccount,
    Routes.notices,
  ]) {
    testWidgets('$screen says it is loading, and why it takes long', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final handle = t.ensureSemantics();
      var slow = false;
      final app = TestApp(
        token: 'tok',
        now: DateTime.utc(2026, 12, 12, 0, 45),
        reply: (o) => slow
            ? Completer<ResponseBody>().future
            : switch (o.path) {
                '/api/v1/me' => jsonReply(200, {'user': userJson()}),
                '/api/v1/coach/home' => jsonReply(
                  200,
                  readExample('coach_home'),
                ),
                '/api/v1/coach/requests' => jsonReply(200, {
                  'requests': <Object?>[],
                }),
                _ => errorReply(404, 'not_found'),
              },
      );
      await app.pump(t);
      slow = true;
      app.container.read(routerProvider).go(screen);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.bySemanticsLabel('Loading'), findsWidgets);
      expect(find.text(why), findsNothing);
      await t.pump(const Duration(seconds: 5));
      expect(find.text(why), findsOneWidget);
      // The smallest phone with the largest text: nothing runs out of its room.
      app.container.read(routerProvider).go(Routes.settingsName);
      t.view.physicalSize = const Size(320, 568);
      t.platformDispatcher.textScaleFactorTestValue = 3.1;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      app.container.read(routerProvider).go(screen);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 5));
      expect(t.takeException(), isNull);
      handle.dispose();
    });
  }

  for (final (state, words) in [
    ('takes its time', why),
    (
      "can't be reached",
      'Could not reach HiCoach. Check your connection and try again.',
    ),
  ]) {
    testWidgets('while the server $state, the week picker keeps "Go back" on '
        'the smallest phone with the largest text', (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 3.1;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = TestApp(
        token: 'tok',
        now: DateTime.utc(2026, 12, 12, 0, 45),
        reply: (o) => switch (o.path) {
          '/api/v1/me' => jsonReply(200, {'user': userJson()}),
          _ when !o.path.endsWith('/week_options') => errorReply(
            404,
            'not_found',
          ),
          _ when words == why => Completer<ResponseBody>().future,
          _ => throw DioException.connectionError(
            requestOptions: o,
            reason: 'down',
          ),
        },
      );
      await app.pump(t);
      unawaited(
        showWeekPicker(
          t.element(find.byType(Scaffold).first),
          lessonId: id,
          scope: SeriesScope.allLater,
          date: DateTime(2026, 12, 19),
          startsAt: DateTime.utc(2026, 12, 19, 1),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 5));
      expect(t.takeException(), isNull);
      expect(find.text(words), findsOneWidget);
      expect(t.getRect(find.text('Go back')).bottom, lessThanOrEqualTo(568));
    });
  }
}
