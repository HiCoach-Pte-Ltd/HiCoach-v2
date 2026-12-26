import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart';

/// Where one of the coach's screens couldn't load, its line keeps the page's
/// margin and stands in the middle when "Try again" does, also when large
/// text folds it.
void main() {
  const id = '6f1d2c3a-0c55-4a8e-9d1e-2b7c5a9e1f01';

  for (final screen in [
    Routes.students,
    Routes.student(id),
    Routes.messages,
    Routes.newChat,
    Routes.wallet,
    Routes.invite,
    Routes.lesson(id),
    Routes.groupClass(id),
    Routes.setup,
    Routes.settingsRates,
    Routes.settingsPackages,
    Routes.settingsBankAccount,
    Routes.settingsIdCheck,
    Routes.settingsNotifications,
    Routes.settingsReviews,
    Routes.settingsCloseAccount,
    Routes.notices,
  ]) {
    testWidgets('$screen says it failed off the edge, over its button', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 844);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      var down = false;
      final app = TestApp(
        token: 'tok',
        now: DateTime.utc(2026, 12, 12, 0, 45),
        reply: (o) => down
            ? errorReply(500, 'server_error')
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
      down = true;
      app.container.read(routerProvider).go(screen);
      await t.pumpAndSettle();

      final line = find.textContaining("Couldn't load").first;
      final words = t.getRect(line);
      expect(words.left, greaterThanOrEqualTo(20));
      expect(words.right, lessThanOrEqualTo(300));
      final button = t.getRect(find.text('Try again').first);
      if ((button.center.dx - 160).abs() < 2) {
        expect(t.widget<Text>(line).textAlign, TextAlign.center);
      }
    });
  }
}
