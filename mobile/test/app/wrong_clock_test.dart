import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';

import '../features/schedule/schedule_support.dart' show example;
import '../support/fake_api.dart';

/// A phone whose clock is set wrong shows the days as they are.
void main() {
  // Saturday 12 Dec 2026, 8:45 am in Singapore.
  final server = DateTime.utc(2026, 12, 12, 0, 45);

  ResponseBody dated(ResponseBody body) =>
      body..headers['date'] = ['Sat, 12 Dec 2026 00:45:00 GMT'];

  for (final (name, wrong) in const [
    ('right', Duration.zero),
    ('a day ahead', Duration(days: 1)),
    ('a day behind', Duration(days: -1)),
  ]) {
    testWidgets("today is today with the phone's clock $name", (t) async {
      final app = TestApp(
        token: 'tok',
        now: server.add(wrong),
        reply: (o) => switch (o.path) {
          '/api/v1/me' => dated(jsonReply(200, {'user': userJson()})),
          '/api/v1/coach/home' => dated(jsonReply(200, example('coach_home'))),
          '/api/v1/coach/schedule' => dated(
            jsonReply(200, example('coach_schedule')),
          ),
          _ => errorReply(404, 'not_found'),
        },
      );
      await app.pump(t);
      expect(app.container.read(clockProvider)(), server);
      app.container.read(routerProvider).go(Routes.schedule);
      await t.pumpAndSettle();
      await t.tap(find.text('Day'));
      await t.pumpAndSettle();
      expect(find.text('Today · Sat 12 Dec'), findsOneWidget);
    });
  }

  test('a clock minutes out is left alone, and one put right is believed', () {
    var phone = server;
    final app = TestApp(reply: (_) => errorReply(404, 'x'), clock: () => phone);
    addTearDown(app.container.dispose);
    final drift = app.container.read(clockDriftProvider.notifier);
    DateTime now() => app.container.read(clockProvider)();

    drift.heard(server.subtract(const Duration(minutes: 4)));
    expect(now(), server);

    phone = server.add(const Duration(hours: 24));
    drift.heard(server);
    expect(now(), server);

    phone = server;
    drift.heard(server);
    expect(now(), server);
  });
}
