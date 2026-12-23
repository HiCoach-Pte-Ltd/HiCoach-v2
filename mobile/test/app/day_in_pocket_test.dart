import 'package:dio/dio.dart' show DioException, RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/widgets/last_updated_strip.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart';

// An app left open for a day (docs/requirements.md, "What is on screen
// follows"): what it shows stays true over midnight, over the start of a
// lesson and with no signal, and it asks nothing in the background.

const _lesson = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';

/// Friday 11 December, 11:50 pm in Singapore.
final _evening = DateTime.utc(2026, 12, 11, 15, 50);

void main() {
  late bool offline;

  setUp(() => offline = false);

  /// The app on [side]'s [address], with a clock that runs. The student's
  /// lesson of Saturday is "Tomorrow" until midnight.
  Future<TestApp> open(WidgetTester t, String side, String address) async {
    final start = t.binding.clock.now();
    DateTime now() => _evening.add(t.binding.clock.now().difference(start));
    Map<String, Object?> example(String name) =>
        readExample(name)! as Map<String, Object?>;
    ResponseBody answer(RequestOptions o) {
      if (offline) {
        throw DioException.connectionError(requestOptions: o, reason: 'none');
      }
      return switch (o.path) {
        '/api/v1/me' => jsonReply(200, {
          'user': userJson(sides: [side]),
        }),
        '/api/v1/student/lessons/l1' => jsonReply(200, {
          ...example('student_lesson'),
          'when': now().toUtc().day == 11 && now().toUtc().hour < 16
              ? 'Tomorrow, 11:00 am'
              : 'Today, 11:00 am',
        }),
        '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
        '/api/v1/coach/requests' => jsonReply(200, example('coach_requests')),
        '/api/v1/coach/lessons/$_lesson' => jsonReply(
          200,
          example('coach_lesson'),
        ),
        '/api/v1/notifications/unread' => jsonReply(200, {'unread': 0}),
        _ => errorReply(404, 'not_found'),
      };
    }

    final app = TestApp(
      token: 'saved',
      alarm: side == 'coach',
      lastSide: InMemoryTokenStore()..write(side),
      reply: answer,
      overrides: [clockProvider.overrideWithValue(now)],
    );
    await app.pump(t);
    app.container.read(routerProvider).go(address);
    await t.pumpAndSettle();
    return app;
  }

  void states(WidgetTester t, List<AppLifecycleState> states) =>
      states.forEach(t.binding.handleAppLifecycleStateChanged);
  void hide(WidgetTester t) => states(t, const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]);
  Future<void> comeBack(WidgetTester t) async {
    states(t, const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await t.pumpAndSettle();
  }

  Future<void> minutes(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(minutes: 1));
    }
    await t.pumpAndSettle();
  }

  for (final (side, address) in [
    ('coach', Routes.home),
    ('coach', Routes.lesson(_lesson)),
    ('student', Routes.studentLesson('l1')),
  ]) {
    testWidgets('$address asks nothing in the background', (t) async {
      final app = await open(t, side, address);
      hide(t);
      app.adapter.requests.clear();
      await minutes(t, 12 * 60);
      expect(app.adapter.requests, isEmpty);
      await comeBack(t);
      expect(app.adapter.requests, isNotEmpty);
    });
  }

  testWidgets('in view, "Tomorrow" becomes "Today" at midnight', (t) async {
    final app = await open(t, 'student', Routes.studentLesson('l1'));
    expect(find.textContaining('Tomorrow, 11:00 am'), findsWidgets);
    app.adapter.requests.clear();
    await minutes(t, 11);
    expect(find.textContaining('Today, 11:00 am'), findsWidgets);
    expect(find.textContaining('Tomorrow, 11:00 am'), findsNothing);
    // Four times an hour: the lesson, and the bell's number.
    await minutes(t, 49);
    expect(app.adapter.requests, hasLength(8));
  });

  testWidgets('back with no signal the page says how old it is, and is read '
      'again once there is one', (t) async {
    final app = await open(t, 'student', Routes.studentLesson('l1'));
    hide(t);
    await minutes(t, 9 * 60);
    offline = true;
    await comeBack(t);
    expect(find.textContaining('Tomorrow, 11:00 am'), findsWidgets);
    expect(find.text('Last updated Fri 11 Dec, 11:50 pm'), findsOneWidget);
    await minutes(t, 5);
    expect(find.byType(LastUpdatedStrip), findsOneWidget);

    offline = false;
    await t.pump(const Duration(seconds: 20));
    await t.pumpAndSettle();
    expect(find.byType(LastUpdatedStrip), findsNothing);
    expect(find.textContaining('Today, 11:00 am'), findsWidgets);
    app.adapter.requests.clear();
    await t.pump(const Duration(minutes: 2));
    expect(app.adapter.requests, isEmpty, reason: 'it is up to date');
  });

  testWidgets('without signal in the background nothing is tried', (t) async {
    final app = await open(t, 'student', Routes.studentLesson('l1'));
    offline = true;
    hide(t);
    await comeBack(t);
    hide(t);
    app.adapter.requests.clear();
    await minutes(t, 60);
    expect(app.adapter.requests, isEmpty);
  });

  testWidgets("a coach's lesson page says it too", (t) async {
    await open(t, 'coach', Routes.lesson(_lesson));
    hide(t);
    offline = true;
    await comeBack(t);
    expect(find.text('Last updated 11:50 pm'), findsOneWidget);
  });
}
