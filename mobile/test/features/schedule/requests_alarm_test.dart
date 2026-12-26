import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/features/schedule/schedule_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/back_swipe.dart';
import '../../support/fake_api.dart';
import '../../support/focus_ring.dart';
import '../../support/slow_answer.dart';
import '../../support/word_split.dart';
import '../students/students_screen_test.dart' show loadAppFonts;
import 'schedule_support.dart';

const snoozePath = '/api/v1/coach/requests/snooze';
const until = '2026-12-12T09:15:00+08:00';

final alarm = find.byKey(const ValueKey('requests-alarm'));

Finder inAlarm(Finder what) => find.descendant(of: alarm, matching: what);

/// The example's requests, cut down to the first [count].
Map<String, dynamic> waiting(int count, {String? snoozedUntil}) {
  final body = example('coach_requests');
  body['requests'] = (body['requests'] as List).take(count).toList();
  body['snoozed_until'] = snoozedUntil;
  return body;
}

/// A signed-in coach with the alarm on. [requests] is asked for the body of
/// each read of the requests; [post] answers a snooze or an answer. [clock]
/// is the app's "now".
TestApp alarmApp({
  required Map<String, dynamic> Function() requests,
  Map<String, dynamic>? home,
  ResponseBody Function(RequestOptions)? post,
  DateTime Function()? clock,
  bool web = false,
}) => TestApp(
  token: 'tok',
  web: web,
  alarm: true,
  clock: clock ?? () => saturdayMorning,
  reply: (o) => switch (o.path) {
    '/api/v1/me' => jsonReply(200, {'user': userJson()}),
    '/api/v1/coach/home' => jsonReply(200, home ?? example('coach_home')),
    '/api/v1/coach/schedule' => jsonReply(200, example('coach_schedule')),
    '/api/v1/coach/requests' => jsonReply(200, requests()),
    _ when o.method == 'POST' && post != null => post(o),
    _ => errorReply(404, 'not_found'),
  },
);

/// What Android is told before Back is pressed: whether the app has something
/// to go back to. If not, a newer Android leaves the app without asking.
List<bool> backToldToAndroid(WidgetTester t) {
  final told = <bool>[];
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        told.add(call.arguments as bool);
      }
      return null;
    },
  );
  // Flutter says it only once the app is in front.
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  return told;
}

void main() {
  testPhone('requests waiting cover the app when it opens, with Accept, '
      'Decline and Snooze', (t) async {
    final app = alarmApp(requests: () => waiting(4));
    await app.pump(t);
    expect(alarm, findsOneWidget);
    expect(
      inAlarm(find.text('4 requests are waiting for your answer')),
      findsOneWidget,
    );
    expect(inAlarm(find.text('James Wu')), findsOneWidget);
    expect(
      inAlarm(find.widgetWithText(OutlinedButton, 'Accept')),
      findsWidgets,
    );
    expect(inAlarm(find.text('Snooze for 30 minutes')), findsOneWidget);
    // A card in the alarm doesn't open its lesson: the alarm would cover it.
    // So it isn't read as a button either.
    final card = inAlarm(find.bySemanticsLabel(RegExp(r'request from James')));
    expect(card, findsOneWidget);
    expect(t.getSemantics(card), isNot(isSemantics(isButton: true)));
    await t.tap(inAlarm(find.text('James Wu')));
    await t.pumpAndSettle();
    expect(
      app.adapter.requests.where(
        (r) => r.path.startsWith('/api/v1/coach/lessons/'),
      ),
      isEmpty,
    );
    expect(alarm, findsOneWidget);
  });

  // Coach screens audit, finding 7: at 200% the title and Snooze left the
  // requests less than one card's height.
  testWidgets('at 200% text the title scrolls away with the requests', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await alarmApp(requests: () => waiting(4)).pump(t);
    final title = inAlarm(find.text('4 requests are waiting for your answer'));
    final top = t.getTopLeft(alarm).dy;
    expect(t.getTopLeft(title).dy, greaterThanOrEqualTo(top));
    await t.drag(title, const Offset(0, -400));
    await t.pumpAndSettle();
    expect(t.getBottomLeft(title).dy, lessThan(top));
    expect(t.takeException(), isNull);
  });

  // The pop-up is narrower than the Requests tab: on a small phone "Decline"
  // read "Declin / e".
  for (final (width, text, stacked) in [
    (320.0, 1.0, true),
    (320.0, 1.3, true),
    (390.0, 1.0, false),
  ]) {
    testWidgets('no answer breaks in the middle, ${width.toInt()} wide, text '
        'at ${text * 100}%', (t) async {
      t.view.physicalSize = Size(width, 700);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.runAsync(loadAppFonts);
      await alarmApp(requests: () => waiting(4)).pump(t);
      final decline = t.getRect(inAlarm(find.text('Decline')).first);
      final accept = t.getRect(inAlarm(find.text('Accept')).first);
      expect(accept.bottom <= decline.top, stacked);
      expect(brokenWords(t), isEmpty);
    });
  }

  testPhone('at normal size the title stays while the requests scroll', (
    t,
  ) async {
    await alarmApp(requests: () => waiting(4)).pump(t);
    final title = inAlarm(find.text('4 requests are waiting for your answer'));
    final before = t.getTopLeft(title).dy;
    await t.drag(inAlarm(find.text('James Wu')), const Offset(0, -200));
    await t.pumpAndSettle();
    expect(t.getTopLeft(title).dy, before);
  });

  // Spec, "A custom time, 11 Dec 2026".
  testPhone('a custom time outside the weekly hours says so in the pop-up', (
    t,
  ) async {
    await alarmApp(
      requests: () {
        final body = waiting(1);
        (body['requests'] as List).first['outside_hours_line'] =
            'Outside your weekly hours';
        return body;
      },
    ).pump(t);
    expect(inAlarm(find.text('Outside your weekly hours')), findsOneWidget);
  });

  testPhone('one request reads "1 request is waiting for your answer"', (
    t,
  ) async {
    await alarmApp(requests: () => waiting(1)).pump(t);
    expect(
      inAlarm(find.text('1 request is waiting for your answer')),
      findsOneWidget,
    );
  });

  testPhone('nothing waiting, or a snooze still running: no alarm', (t) async {
    await alarmApp(requests: () => waiting(0)).pump(t);
    expect(alarm, findsNothing);
    await alarmApp(requests: () => waiting(4, snoozedUntil: until)).pump(t);
    expect(alarm, findsNothing);
  });

  testPhone("a coach who is on the student side doesn't get the pop-up", (
    t,
  ) async {
    final app = TestApp(
      token: 'tok',
      alarm: true,
      clock: () => saturdayMorning,
      lastSide: InMemoryTokenStore()..write('student'),
      reply: (o) => switch (o.path) {
        '/api/v1/me' => jsonReply(200, {
          'user': userJson(sides: ['coach', 'student']),
        }),
        '/api/v1/student/home' => jsonReply(200, example('student_home')),
        '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
        '/api/v1/coach/requests' => jsonReply(200, waiting(4)),
        _ => errorReply(404, 'not_found'),
      },
    );
    await app.pump(t);
    expect(alarm, findsNothing);
    app.container.read(sessionControllerProvider.notifier).useSide(Side.coach);
    await t.pumpAndSettle();
    expect(alarm, findsOneWidget);
  });

  testPhone("a disagreement, which HiCoach decides, doesn't ring", (t) async {
    final only = waiting(0)
      ..['disagreements'] = [
        {
          'id': 'disagreement-1',
          'lesson': example('coach_lesson')['lesson'],
          'learner_photo_url': null,
          'line': 'Lisa disagrees about this lesson.',
          'text': 'We left after 30 minutes.',
        },
      ];
    final app = alarmApp(requests: () => only);
    await app.pump(t);
    expect(app.container.read(requestsProvider).value, hasLength(1));
    expect(alarm, findsNothing);
  });

  testPhone('Snooze hides the alarm, and it is back once the 30 minutes are '
      'over', (t) async {
    var now = saturdayMorning;
    String? snoozed;
    final app = alarmApp(
      requests: () => waiting(4, snoozedUntil: snoozed),
      clock: () => now,
      post: (o) {
        snoozed = until;
        return jsonReply(200, {'snoozed_until': until});
      },
    );
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('alarm-snooze')));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', snoozePath).length, 1);
    expect(alarm, findsNothing);
    // A minute later the app asks again: still snoozed.
    now = saturdayMorning.add(const Duration(minutes: 1));
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
    // 9:15 am has passed.
    now = saturdayMorning.add(const Duration(minutes: 31));
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(alarm, findsOneWidget);
  });

  testPhone('a snooze that fails says so and the alarm stays', (t) async {
    final app = alarmApp(
      requests: () => waiting(4),
      post: (o) => errorReply(503, 'unavailable'),
    );
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('alarm-snooze')));
    await t.pumpAndSettle();
    // The page under the alarm has the message too, but only one is drawn.
    final messages = find.text('test message for unavailable');
    Iterable<Element> drawn() => messages.evaluate().where(
      (e) => DefaultTextStyle.of(e).style.color!.a > 0,
    );
    expect(messages, findsNWidgets(2));
    expect(drawn(), hasLength(1));
    expect(alarm, findsOneWidget);
    // Closed while the message is up, the page shows it.
    await t.tap(find.byKey(const ValueKey('alarm-close')));
    await t.pump();
    expect(alarm, findsNothing);
    expect(drawn(), hasLength(1));
  });

  testPhone('Snooze pressed twice at once is sent once', (t) async {
    final app = alarmApp(
      requests: () => waiting(4),
      post: (o) => jsonReply(200, {'snoozed_until': until}),
    );
    await app.pump(t);
    final snooze = find.byKey(const ValueKey('alarm-snooze'));
    // No frame between the two: the button still looks ready.
    await t.tap(snooze);
    await t.tap(snooze);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', snoozePath), hasLength(1));
  });

  testPhone('Snooze once the sign-in has ended: the sign-in screen, with no '
      'error over it', (t) async {
    final app = alarmApp(
      requests: () => waiting(4),
      post: (o) => errorReply(401, 'unauthorized'),
    );
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('alarm-snooze')));
    await t.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testPhone('answering the last request closes the alarm and says what '
      'happened', (t) async {
    var left = 1;
    final app = alarmApp(
      requests: () => waiting(left),
      post: (o) {
        left = 0;
        return jsonReply(200, {
          'requests': <Object>[],
          'requests_waiting': 0,
          'declined_names': <String>[],
        });
      },
    );
    await app.pump(t);
    await t.tap(inAlarm(find.widgetWithText(OutlinedButton, 'Accept')).first);
    await t.pumpAndSettle();
    // James's time was asked for by Priya too, so the alarm asks first.
    expect(find.text('Accept James Wu?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('same-time-accept')));
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
    expect(find.textContaining('Lesson confirmed.'), findsWidgets);
    expect(
      app.adapter.requests.where(
        (r) => r.method == 'POST' && r.path.endsWith('/accept'),
      ),
      hasLength(1),
    );
  });

  testPhone('a request that arrives while the app is open brings the alarm '
      'up within a minute', (t) async {
    var count = 0;
    await alarmApp(requests: () => waiting(count)).pump(t);
    expect(alarm, findsNothing);
    count = 2;
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(
      inAlarm(find.text('2 requests are waiting for your answer')),
      findsOneWidget,
    );
  });

  testPhone('a request that arrives while the app is open is on Home and on '
      'the Schedule tab once the alarm is closed', (t) async {
    var count = 0;
    final home = example('coach_home')..['requests_waiting'] = 0;
    await alarmApp(home: home, requests: () => waiting(count)).pump(t);
    final row = find.byKey(const ValueKey('home-requests-row'));
    expect(row, findsNothing);
    // Home is read again as well, and counts it too.
    home['requests_waiting'] = count = 1;
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    await t.tap(inAlarm(find.byTooltip('Close for now')));
    await t.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Schedule, 1 request waiting')),
      findsOneWidget,
    );
  });

  testPhone('the cross closes the alarm without answering, and a new '
      'request brings it back', (t) async {
    var count = 2;
    final app = alarmApp(requests: () => waiting(count));
    await app.pump(t);
    await t.tap(inAlarm(find.byTooltip('Close for now')));
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
    expect(app.requestsTo('POST', snoozePath), isEmpty);
    // A minute later the same two still wait: it stays closed.
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
    // A third arrives.
    count = 3;
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(
      inAlarm(find.text('3 requests are waiting for your answer')),
      findsOneWidget,
    );
  });

  testPhone('a screen reader finds nothing of the app under the alarm', (
    t,
  ) async {
    await alarmApp(requests: () => waiting(2)).pump(t);
    // All that is read out, in order.
    List<String> read() => [
      for (final node in t.semantics.simulatedAccessibilityTraversal())
        '${node.label} ${node.tooltip}'.trim(),
    ];
    final under = read();
    expect(under.first, contains('2 requests are waiting for your answer'));
    expect(under.where((said) => said.startsWith('Schedule')), isEmpty);
    await t.tap(inAlarm(find.byTooltip('Close for now')));
    await t.pumpAndSettle();
    final app = read();
    expect(app.where((said) => said.startsWith('Schedule')), hasLength(1));
    expect(app.toSet().intersection(under.toSet()), isEmpty);
  });

  testPhone('a tap beside the alarm, or Escape, closes it', (t) async {
    await alarmApp(requests: () => waiting(4)).pump(t);
    await t.tapAt(const Offset(4, 4));
    await t.pumpAndSettle();
    expect(alarm, findsNothing);

    await alarmApp(requests: () => waiting(4)).pump(t);
    expect(alarm, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
  });

  testPhone('a closed alarm is back when the app is opened again, not after '
      "a question of the phone's own over it", (t) async {
    await alarmApp(requests: () => waiting(4)).pump(t);
    await t.tap(find.byKey(const ValueKey('alarm-close')));
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
    Future<void> away(List<AppLifecycleState> states) async {
      states.forEach(t.binding.handleAppLifecycleStateChanged);
      await t.pumpAndSettle();
    }

    await away([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(alarm, findsNothing);
    await away([
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(alarm, findsOneWidget);
  });

  testPhone('in a browser a closed alarm is back when the window comes to the '
      'front', (t) async {
    await alarmApp(requests: () => waiting(4), web: true).pump(t);
    await t.tap(find.byKey(const ValueKey('alarm-close')));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(alarm, findsOneWidget);
  });

  // Coach screens audit, finding 8.
  testWidgets('Tab goes through every request before Snooze, each stop in '
      'sight with the ring', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await alarmApp(requests: () => waiting(4)).pump(t);
    await t.pumpAndSettle();

    final panel = t.getRect(alarm);
    final seen = <String>[];
    FocusNode? first;
    for (var i = 0; i < 40; i++) {
      final focused = await pressTab(t);
      if (focused == first) break;
      first ??= focused;
      final words = focusedWords();
      seen.add(words);
      expect(
        panel.contains(focused.rect.center),
        isTrue,
        reason: '"$words" is out of sight at ${focused.rect}',
      );
      expect(await wearsFocusRing(t), isTrue, reason: 'no ring on "$words"');
    }
    expect(seen.last, 'Snooze for 30 minutes');
    expect(
      seen.where((words) => words.startsWith('Accept')).length,
      greaterThan(1),
      reason: '$seen',
    );
  });

  testWidgets('after Escape the next Tab carries on in the app', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await alarmApp(requests: () => waiting(4)).pump(t);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
    // Something in the app has the keyboard, so a browser leaves Tab to it
    // rather than go to its own buttons.
    expect(
      FocusManager.instance.primaryFocus,
      isNot(FocusManager.instance.rootScope),
    );
    await pressTab(t);
    expect(FocusManager.instance.primaryFocus!.rect.isEmpty, isFalse);
    expect(await wearsFocusRing(t), isTrue);
  });

  testPhone(
    "Android's Back closes the alarm, not the app or the page under it, "
    'and works as before once it is gone',
    (t) async {
      final toAndroid = backToldToAndroid(t);
      var count = 0;
      final app = alarmApp(requests: () => waiting(count));
      await app.pump(t);
      await t.tap(find.byKey(const ValueKey('home-profile')));
      await t.pumpAndSettle();
      final router = app.container.read(routerProvider);
      expect(router.canPop(), isTrue);
      count = 4;
      app.container.invalidate(requestsProvider);
      await t.pumpAndSettle();
      expect(alarm, findsOneWidget);
      expect(toAndroid.last, isTrue);

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(alarm, findsNothing);
      expect(router.canPop(), isTrue, reason: 'the page under it stays');
      expect(toAndroid.last, isTrue);

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(router.canPop(), isFalse);
      expect(toAndroid.last, isFalse, reason: 'on Home, Back leaves the app');
    },
  );

  // The page under the alarm is the top one of its own navigator, so it took
  // the swipe: it went back unseen and the alarm stayed (24 Dec 2026).
  testPhone("Android's Back as a swipe closes the alarm, not the page under "
      'it', (t) async {
    var count = 0;
    final app = alarmApp(requests: () => waiting(count));
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('home-profile')));
    await t.pumpAndSettle();
    final router = app.container.read(routerProvider);
    count = 4;
    app.container.invalidate(requestsProvider);
    await t.pumpAndSettle();
    expect(alarm, findsOneWidget);

    await backSwipe(t);
    expect(alarm, findsNothing);
    expect(router.canPop(), isTrue, reason: 'the page under it stays');

    await backSwipe(t);
    expect(router.canPop(), isFalse);
  });

  testPhone('on Home, Back closes the alarm and the next one leaves the app', (
    t,
  ) async {
    final toAndroid = backToldToAndroid(t);
    await alarmApp(requests: () => waiting(4)).pump(t);
    expect(toAndroid.last, isTrue);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
    expect(toAndroid.last, isFalse);
  });

  testPhone('Back on the question over the alarm closes only the question', (
    t,
  ) async {
    await alarmApp(requests: () => waiting(4)).pump(t);
    await t.ensureVisible(
      inAlarm(find.widgetWithText(OutlinedButton, 'Accept')).first,
    );
    await t.tap(inAlarm(find.widgetWithText(OutlinedButton, 'Accept')).first);
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(alarm, findsOneWidget);
  });

  // First week in the browser, 24 Dec 2026: Accept turns off while it sends
  // and the focus goes to the button before it, which Enter then pressed.
  testPhone('Enter pressed twice or held on Accept presses nothing else', (
    t,
  ) async {
    final app = alarmApp(
      requests: () {
        final body = waiting(1);
        // Nobody else asked for this time, so Accept sends at once.
        ((body['requests'] as List).single as Map)['same_time'] = null;
        return body;
      },
      post: (o) => jsonReply(200, example('coach_requests')),
    );
    await app.pump(t);
    // Past it to Snooze and back, so Snooze had the focus before it.
    for (var i = 0; i < 12 && focusedWords() != 'Snooze for 30 minutes'; i++) {
      await pressTab(t);
    }
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await pressTab(t);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(focusedWords(), 'Accept');
    final answer = slow(app);
    await t.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await t.pump();
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await t.pump();
    await t.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    answer();
    await t.pumpAndSettle();
    final sent = app.adapter.requests.where((r) => r.method == 'POST');
    expect(sent.map((r) => r.path), [endsWith('/accept')]);
  });
}
