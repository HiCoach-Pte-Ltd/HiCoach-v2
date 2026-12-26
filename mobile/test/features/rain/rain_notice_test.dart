import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/features/home/home_screen.dart';
import 'package:hi_coach/features/rain/rain_notice.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../home/home_screen_test.dart' show saturdayMorning;
import '../lesson/lesson_support.dart' show testPhone;
import '../schedule/schedule_support.dart' show example;

const _rained = 'Rain near Farrer Park Tennis Centre in the last hour';
const _ask = 'Ask Marcus about the court';

final _notice = find.byKey(const ValueKey('rain-notice'));

Map<String, dynamic> _class() => example('rain_notice')
  ..['id'] = 'a-class-notice'
  ..['line'] = 'Before your 9:15 am class, Saturday beginners.'
  ..['lesson_id'] = null
  ..['group_class_id'] = 'a-class'
  ..['ask'] = null;

/// A signed-in coach on Home whose requests answer carries [notices], read
/// again every minute. [waiting] adds requests, which bring up the alarm.
TestApp _app(
  List<Map<String, dynamic>> Function() notices, {
  bool waiting = false,
}) => TestApp(
  token: 'tok',
  now: saturdayMorning,
  alarm: true,
  reply: (o) => switch (o.path) {
    '/api/v1/me' => jsonReply(200, {'user': userJson()}),
    '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
    '/api/v1/coach/requests' => jsonReply(
      200,
      example('coach_requests')
        ..['rain_notices'] = notices()
        ..addAll({if (!waiting) 'requests': <Object>[]}),
    ),
    _ => errorReply(404, 'not_found'),
  },
);

Iterable<String> _read(TestApp app) => [
  for (final r in app.adapter.requests)
    if (r.path.contains('/rain_notices/')) r.path,
];

void main() {
  testPhone("the next coach to sign in on the phone doesn't get the last "
      "one's rain notice", (t) async {
    // Their own requests can't be read yet.
    var next = false;
    final app = TestApp(
      token: 'tok',
      now: saturdayMorning,
      alarm: true,
      reply: (o) => switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': userJson()}),
        '/api/v1/sessions' => () {
          next = true;
          return jsonReply(201, {
            'token': 'theirs',
            'user': {...userJson(), 'id': 'u2', 'name': 'Ben Ong'},
          });
        }(),
        '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
        '/api/v1/coach/requests' when !next => jsonReply(
          200,
          example('coach_requests')
            ..['requests'] = <Object>[]
            ..['rain_notices'] = [example('rain_notice')],
        ),
        _ => errorReply(404, 'not_found'),
      },
    );
    await app.pump(t);
    expect(_notice, findsOneWidget);
    final session = app.container.read(sessionControllerProvider.notifier);
    unawaited(session.signOut());
    await t.pumpAndSettle();
    unawaited(session.signInWithEmail('ben@example.sg', 'a password'));
    await t.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(_notice, findsNothing);
  });

  testPhone('rain arrives within a minute over any screen, and the screen '
      'under it stays as it was', (t) async {
    var rained = false;
    final app = _app(() => [if (rained) example('rain_notice')]);
    await app.pump(t);
    expect(_notice, findsNothing);
    final home = t.state(find.byType(Navigator).first);

    app.container.read(routerProvider).go(Routes.messages);
    await t.pumpAndSettle();
    rained = true;
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(find.text(_rained), findsOneWidget);
    expect(
      find.text('Before your 9:00 am lesson with Marcus.'),
      findsOneWidget,
    );
    expect(t.state(find.byType(Navigator).first), same(home));
  });

  testPhone('closing it tells the server, and the next one shows', (t) async {
    final app = _app(() => [example('rain_notice'), _class()]);
    await app.pump(t);
    expect(_notice, findsOneWidget);
    expect(find.text(_ask), findsOneWidget);

    await t.tap(find.bySemanticsLabel('Close the rain notice'));
    await t.pumpAndSettle();
    expect(_read(app), [
      '/api/v1/coach/rain_notices/${example('rain_notice')['id']}/read',
    ]);
    expect(find.textContaining('Saturday beginners'), findsOneWidget);
    expect(
      find.descendant(of: _notice, matching: find.byType(FilledButton)),
      findsNothing,
      reason: 'a class has no one student to ask',
    );

    // The server couldn't be told (404 here): it stays closed on this device.
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(find.textContaining('Marcus Tan.'), findsNothing);
  });

  testPhone('asking the student opens the chat with the question as a draft, '
      'and closes the notice', (t) async {
    final app = _app(() => [example('rain_notice')]);
    await app.pump(t);
    await t.tap(find.text(_ask));
    await t.pumpAndSettle();
    expect(_notice, findsNothing);
    expect(_read(app), hasLength(1));
    final uri = app.container.read(routerProvider).state.uri.path;
    expect(uri, startsWith('/messages/'));
    expect(find.byType(HomeScreen), findsNothing);
  });

  testPhone('the alarm for waiting requests comes first', (t) async {
    final app = _app(() => [example('rain_notice')], waiting: true);
    await app.pump(t);
    expect(find.byKey(const ValueKey('requests-alarm')), findsOneWidget);
    await t.tap(find.byTooltip('Close for now'));
    await t.pumpAndSettle();
    expect(_notice, findsOneWidget);
    expect(_read(app), isEmpty);
  });

  testPhone('a server that sends no rain notices is fine', (t) async {
    final app = TestApp(
      token: 'tok',
      now: saturdayMorning,
      alarm: true,
      reply: (o) => switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': userJson()}),
        '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
        '/api/v1/coach/requests' => jsonReply(
          200,
          example('coach_requests')..remove('rain_notices'),
        ),
        _ => errorReply(404, 'not_found'),
      },
    );
    await app.pump(t);
    expect(find.byKey(const ValueKey('requests-alarm')), findsOneWidget);
    expect(_notice, findsNothing);
  });

  testWidgets('it fits a narrow phone with large text, and a computer', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 740);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final container = ProviderContainer(
      overrides: [tokenStoreProvider.overrideWithValue(InMemoryTokenStore())],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildHiCoachTheme(),
          home: const RainNoticeFrame(active: true, child: SizedBox.expand()),
        ),
      ),
    );
    container.read(rainNoticesProvider.notifier).set([
      RainNotice.fromJson(example('rain_notice')),
    ]);
    await t.pumpAndSettle();
    expect(t.getSize(_notice).width, 360 - 24);
    expect(find.text(_ask).hitTestable(), findsOneWidget);

    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize = const Size(1280, 800);
    await t.pumpAndSettle();
    expect(t.getRect(_notice).right, 1280 - 12);
    expect(t.getSize(_notice).width, 420);
    expect(t.getSize(_notice).height, lessThan(300));
  });
}
