import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart' show Size;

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
    Routes.invite,
    Routes.lesson(id),
    Routes.groupClass(id),
    Routes.setup,
    Routes.settings,
    Routes.settingsRates,
    Routes.priceChange(id),
    Routes.classRates(id),
    Routes.settingsBankAccount,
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
      handle.dispose();
    });
  }
}
