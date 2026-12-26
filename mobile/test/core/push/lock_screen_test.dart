import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/push/lock_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/schedule/requests_alarm_test.dart'
    show alarm, inAlarm, snoozePath, until, waiting;
import '../../features/schedule/schedule_support.dart';
import '../../support/back_swipe.dart';
import '../../support/fake_api.dart';

// Over the lock screen, only the alarm (slice 8, piece 8). The alarm can open
// the app over the phone's lock screen; there the app shows only the alarm
// pop-up. Snooze and Close work as they are; answering, or opening the app
// from the cover, asks the phone to unlock first. The phone is a stand-in
// for MainActivity's channel.

const _cover = 'Unlock your phone to use HiCoach.';

/// The phone's lock screen: locked unless [isLocked] is false; an unlock
/// succeeds while [lets], and [asked] counts them.
class FakeLockScreen implements LockScreen {
  FakeLockScreen({this.isLocked = true});

  bool isLocked;
  bool lets = true;
  int asked = 0;

  @override
  Future<bool> locked() async => isLocked;

  @override
  Future<bool> unlock() async {
    asked++;
    if (lets) isLocked = false;
    return lets;
  }
}

TestApp _app(FakeLockScreen phone, {required int Function() left}) => TestApp(
  token: 'tok',
  alarm: true,
  now: saturdayMorning,
  overrides: [lockScreenProvider.overrideWithValue(phone)],
  reply: (o) => switch ((o.method, o.path)) {
    (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
    (_, '/api/v1/coach/home') => jsonReply(200, example('coach_home')),
    (_, '/api/v1/coach/schedule') => jsonReply(200, example('coach_schedule')),
    (_, '/api/v1/coach/requests') => jsonReply(200, waiting(left())),
    ('POST', snoozePath) => jsonReply(200, {'snoozed_until': until}),
    ('POST', _) => jsonReply(200, {
      'requests': <Object>[],
      'requests_waiting': 0,
      'declined_names': <String>[],
    }),
    _ => errorReply(404, 'not_found'),
  },
);

Iterable<RequestOptions> _answers(TestApp app) => app.adapter.requests.where(
  (r) => r.method == 'POST' && r.path.endsWith('/accept'),
);

Finder get _accept =>
    inAlarm(find.widgetWithText(OutlinedButton, 'Accept')).first;

void main() {
  testWidgets(
    'a phone that cannot say whether it is locked is not covered, and '
    'one that cannot unlock stays locked',
    (t) async {
      // Nothing answers MainActivity's channel here. The answer to that comes
      // in real time, so the test waits in real time.
      const phone = AndroidLockScreen();
      expect(await t.runAsync(phone.locked), isFalse);
      expect(await t.runAsync(phone.unlock), isFalse);
    },
  );

  testPhone('locked, the app shows only the alarm over a cover', (t) async {
    final phone = FakeLockScreen();
    await _app(phone, left: () => 2).pump(t);
    expect(alarm, findsOneWidget);
    expect(find.text(_cover), findsOneWidget);
    // Flutter underlines words in yellow that have no page around them.
    expect(
      t.renderObject<RenderParagraph>(find.text(_cover)).text.style?.decoration,
      isNot(TextDecoration.underline),
    );
    // The app itself is not drawn, tapped or read out.
    expect(find.text('Schedule'), findsNothing);
    expect(phone.asked, 0);
  });

  testPhone('locked, the alarm says first names; unlocked, whole names', (
    t,
  ) async {
    final phone = FakeLockScreen();
    final app = _app(phone, left: () => 1);
    await app.pump(t);
    expect(inAlarm(find.text('James')), findsOneWidget);
    expect(
      inAlarm(find.textContaining('Priya also asked for this time.')),
      findsOneWidget,
    );
    expect(find.textContaining('James Wu'), findsNothing);
    expect(find.textContaining('Priya Lim'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('James Wu')), findsNothing);

    phone.isLocked = false;
    await app.container.read(overLockScreenProvider.notifier).check();
    await t.pumpAndSettle();
    expect(inAlarm(find.text('James Wu')), findsOneWidget);
  });

  testPhone('locked, a stack of requests for one time says first names too', (
    t,
  ) async {
    final phone = FakeLockScreen();
    await _app(phone, left: () => 3).pump(t);
    expect(find.bySemanticsLabel('Show James'), findsOneWidget);
    expect(find.bySemanticsLabel('Show Priya'), findsOneWidget);
    expect(find.textContaining('James Wu'), findsNothing);
    expect(find.textContaining('Priya Lim'), findsNothing);
  });

  testPhone('Close and Snooze work without unlocking, and leave the cover', (
    t,
  ) async {
    final phone = FakeLockScreen();
    final app = _app(phone, left: () => 2);
    await app.pump(t);
    await t.tap(inAlarm(find.byTooltip('Close for now')));
    await t.pumpAndSettle();
    expect(alarm, findsNothing);
    expect(find.text(_cover), findsOneWidget);

    // Opening it again, after the screen went off, brings the alarm back; this
    // time, Snooze.
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(t.binding.handleAppLifecycleStateChanged);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('alarm-snooze')));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', snoozePath), hasLength(1));
    expect(find.text(_cover), findsOneWidget);
    expect(phone.asked, 0);
  });

  testPhone('answering asks the phone to unlock first, and goes on only once '
      'it is unlocked; cancelled, nothing is sent', (t) async {
    final phone = FakeLockScreen()..lets = false;
    var left = 1;
    final app = _app(phone, left: () => left);
    await app.pump(t);

    await t.tap(_accept);
    await t.pumpAndSettle();
    expect(phone.asked, 1);
    expect(_answers(app), isEmpty);
    // Still locked: not even the same-time question is asked.
    expect(find.text('Accept James Wu?'), findsNothing);
    expect(alarm, findsOneWidget);
    expect(find.text(_cover), findsOneWidget);

    phone.lets = true;
    left = 0;
    await t.tap(_accept);
    await t.pumpAndSettle();
    // Unlocked, then asked: Priya asked for James's time too.
    await t.tap(find.byKey(const ValueKey('same-time-accept')));
    await t.pumpAndSettle();
    expect(phone.asked, 2);
    expect(_answers(app), hasLength(1));
    expect(alarm, findsNothing);
    expect(find.text(_cover), findsNothing);
  });

  testPhone("Back on the cover leaves the app, not the page kept under it", (
    t,
  ) async {
    var left = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') left++;
        return null;
      },
    );
    final app = _app(FakeLockScreen(), left: () => 0);
    await app.pump(t);
    final router = app.container.read(routerProvider);
    router.push(Routes.settings);
    await t.pumpAndSettle();
    expect(find.text(_cover), findsOneWidget);

    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(router.canPop(), isTrue);
    expect(left, 1);

    await backSwipe(t);
    expect(router.canPop(), isTrue);
    expect(left, 2);
  });

  testPhone("the cover's button asks the phone to unlock, then shows the app", (
    t,
  ) async {
    final phone = FakeLockScreen();
    await _app(phone, left: () => 0).pump(t);
    expect(find.text(_cover), findsOneWidget);
    await t.tap(find.text('Unlock'));
    await t.pumpAndSettle();
    expect(phone.asked, 1);
    expect(find.text(_cover), findsNothing);
  });

  testPhone('unlocked, nothing changes: no cover, and an answer goes at once', (
    t,
  ) async {
    final phone = FakeLockScreen(isLocked: false);
    final app = _app(phone, left: () => 1);
    await app.pump(t);
    expect(find.text(_cover), findsNothing);
    await t.tap(_accept);
    await t.pumpAndSettle();
    // Priya asked for James's time too, so Accept asks first.
    await t.tap(find.byKey(const ValueKey('same-time-accept')));
    await t.pumpAndSettle();
    expect(phone.asked, 0);
    expect(_answers(app), hasLength(1));
  });

  testPhone('the phone unlocked while the app was away: back at the front, '
      'the cover goes', (t) async {
    final phone = FakeLockScreen();
    await _app(phone, left: () => 0).pump(t);
    expect(find.text(_cover), findsOneWidget);
    phone.isLocked = false;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(_cover), findsNothing);
    expect(find.text('Schedule'), findsWidgets);
  });
}
