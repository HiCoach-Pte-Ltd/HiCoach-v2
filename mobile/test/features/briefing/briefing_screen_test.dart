import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show SemanticsAction;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/push/lock_screen.dart';
import 'package:hi_coach/core/push/push_phone.dart';
import 'package:hi_coach/features/briefing/briefing_screen.dart'
    show briefingDate;
import 'package:material_ui/material_ui.dart';

import '../../core/push/lock_screen_test.dart' show FakeLockScreen;
import '../../support/fake_api.dart';
import '../../support/fake_push.dart';
import '../schedule/schedule_support.dart';

// The daily briefing screen (slice 8, piece 9), on the API's example answer
// (docs/api/examples/coach_briefing.json): Daniel's two lessons. The 8 pm push
// opens it at /briefing?date=…, with the push's own words. The app shows the
// server's words only.

const _path = '/api/v1/coach/briefing';
const _date = '2026-12-13';
const _pushLine = 'Tomorrow: 2 lessons, the first at 7:30 am';
const _priya = '8c220c7a-bca5-5234-a39b-3259e3e0fd95';
const _cover = 'Unlock your phone to use HiCoach.';

/// A coach on Home; the briefing answers with [briefing] (the example when
/// null), or through [answer] when given.
TestApp _app({
  Map<String, dynamic>? briefing,
  ResponseBody Function(RequestOptions)? answer,
  FakeLockScreen? phone,
  FakePushPhone? push,
  bool web = false,
}) => TestApp(
  token: 'tok',
  now: saturdayMorning,
  web: web,
  overrides: [
    if (phone != null) lockScreenProvider.overrideWithValue(phone),
    if (push != null) pushPhoneProvider.overrideWithValue(push),
  ],
  reply: (o) => switch ((o.method, o.path)) {
    (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
    (_, '/api/v1/coach/home') => jsonReply(200, example('coach_home')),
    (_, '/api/v1/coach/schedule') => jsonReply(200, example('coach_schedule')),
    (_, '/api/v1/coach/requests') => jsonReply(200, {'requests': <Object>[]}),
    ('POST', '/api/v1/devices') => jsonReply(200, {
      'device': {'platform': 'android'},
    }),
    ('DELETE', '/api/v1/devices' || '/api/v1/session') =>
      ResponseBody.fromString('', 204),
    ('POST', '/api/v1/sessions') => jsonReply(201, sessionJson()),
    (_, _path) =>
      answer?.call(o) ?? jsonReply(200, briefing ?? example('coach_briefing')),
    _ => errorReply(404, 'not_found'),
  },
);

GoRouter _router(TestApp app) => app.container.read(routerProvider);

String _at(TestApp app) => _router(app).state.uri.path;

/// Opens the briefing as the push does: its address, and its words.
Future<TestApp> _open(
  WidgetTester t,
  TestApp app, {
  String address = '${Routes.briefing}?date=$_date',
  String? line = _pushLine,
}) async {
  await app.pump(t);
  _router(app).go(address, extra: line);
  await t.pumpAndSettle();
  return app;
}

Iterable<RequestOptions> _asked(TestApp app) => app.requestsTo('GET', _path);

Finder get _done => find.byKey(const ValueKey('briefing-done'));
Finder get _line => find.byKey(const ValueKey('briefing-line'));
Finder _item(String id) => find.byKey(ValueKey('briefing-$id'));

PushNotice _briefingNotice({String? login = 'u1'}) => PushNotice(
  kind: 'briefing',
  address: '${Routes.briefing}?date=$_date',
  alarm: true,
  channel: 'reminders',
  login: login,
  body: _pushLine,
);

/// A locked phone that answers "is it locked?" only once [gate] opens, as on
/// a cold start before the cover's first check is back.
class _SlowLock extends FakeLockScreen {
  final gate = Completer<void>();

  @override
  Future<bool> locked() async {
    await gate.future;
    return isLocked;
  }
}

Map<String, dynamic> get _empty => {
  'date': _date,
  'line': 'Tomorrow: nothing booked',
  'items': <Object>[],
};

void main() {
  testPhone("lists the day in the server's words, in its order", (t) async {
    final app = await _open(t, _app());
    expect(_asked(app).single.queryParameters, {'date': _date});
    expect(find.text('Daily briefing'), findsOneWidget);
    // The server's line replaces the push's once the list is in.
    expect(find.text('Tomorrow: 2 lessons, the first at 8:00 am'), findsOne);
    expect(find.text(_pushLine), findsNothing);
    final rows = [
      ('8:00 to 9:00 am', 'Priya Lim', 'Kallang Tennis Centre'),
      ('10:00 to 11:00 am', 'Alex Tan', 'Farrer Park Tennis Centre'),
    ];
    double? above;
    for (final (time, name, place) in rows) {
      for (final words in [time, name, place]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      final top = t.getTopLeft(find.text(time)).dy;
      if (above != null) expect(top, greaterThan(above));
      above = top;
    }
    // A full-screen alarm of its own: no side menu, request pop-up or tabs.
    expect(find.text('Schedule'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testPhone('a group class says so under its title', (t) async {
    final briefing = example('coach_briefing');
    (briefing['items'] as List).add({
      'kind': 'group_class',
      'id': 'c1',
      'starts_at': '2026-12-13T15:00:00+08:00',
      'ends_at': '2026-12-13T16:30:00+08:00',
      'time': '3:00 to 4:30 pm',
      'name': "Beginners' clinic",
      'place': 'Kallang Tennis Centre',
    });
    final app = await _open(t, _app(briefing: briefing));
    expect(
      find.descendant(of: _item('c1'), matching: find.text('Group class')),
      findsOneWidget,
    );
    await t.tap(_item('c1'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.groupClass('c1'));
  });

  testPhone('a lesson opens its page, and Back returns to the briefing', (
    t,
  ) async {
    final app = await _open(t, _app());
    await t.tap(_item(_priya));
    await t.pumpAndSettle();
    expect(_at(app), Routes.lesson(_priya));
    _router(app).pop();
    await t.pumpAndSettle();
    expect(_at(app), Routes.briefing);
  });

  testPhone("while loading, shows the push's words and the wait", (t) async {
    final answer = Completer<void>();
    final app = _app();
    await app.pump(t);
    app.adapter.hold = answer.future;
    _router(app).go('${Routes.briefing}?date=$_date', extra: _pushLine);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    expect(find.text(_pushLine), findsOneWidget);
    expect(_done, findsOneWidget);
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(find.text('Priya Lim'), findsOneWidget);
  });

  testPhone("offline, shows the push's words and tries again", (t) async {
    var down = true;
    final app = await _open(
      t,
      _app(
        answer: (o) =>
            down ? offline(o) : jsonReply(200, example('coach_briefing')),
      ),
    );
    expect(_line, findsOneWidget);
    expect(find.text(_pushLine), findsOneWidget);
    expect(find.textContaining("Couldn't load your briefing."), findsOne);
    down = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Priya Lim'), findsOneWidget);
    expect(find.textContaining("Couldn't load"), findsNothing);
    expect(_asked(app), hasLength(2));
  });

  testPhone('failed without the words, says only that it failed', (t) async {
    await _open(t, _app(answer: offline), line: null);
    expect(_line, findsNothing);
    expect(find.text('Daily briefing'), findsOneWidget);
    expect(find.textContaining("Couldn't load your briefing."), findsOne);
    expect(find.text('Try again'), findsOneWidget);
  });

  testPhone('a day emptied since the push says nothing is booked', (t) async {
    await _open(t, _app(briefing: _empty));
    expect(find.text('Tomorrow: nothing booked'), findsOneWidget);
    expect(find.byKey(const ValueKey('briefing-empty')), findsOneWidget);
    expect(find.text('Nothing is booked for this day any more.'), findsOne);
  });

  group('dismissing', () {
    testPhone('Done shows Home', (t) async {
      final app = await _open(t, _app());
      await t.tap(_done);
      await t.pumpAndSettle();
      expect(_at(app), Routes.home);
    });

    testPhone('a swipe up shows Home', (t) async {
      final app = await _open(t, _app());
      await t.drag(find.text('Daily briefing'), const Offset(0, -800));
      await t.pumpAndSettle();
      expect(_at(app), Routes.home);
    });

    testPhone('a short pull, or a pull down, leaves it', (t) async {
      final app = await _open(t, _app());
      await t.timedDrag(
        find.text('Daily briefing'),
        const Offset(0, -100),
        const Duration(seconds: 1),
      );
      await t.pumpAndSettle();
      await t.drag(find.text('Daily briefing'), const Offset(0, 600));
      await t.pumpAndSettle();
      expect(_at(app), Routes.briefing);
      expect(find.text('Priya Lim'), findsOneWidget);
    });

    testPhone('Escape shows Home', (t) async {
      final app = await _open(t, _app());
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(_at(app), Routes.home);
    });
  });

  group('a bad date asks for tomorrow', () {
    for (final address in [
      '${Routes.briefing}?date=2026-02-30',
      '${Routes.briefing}?date=tomorrow',
      '${Routes.briefing}?date=%202026-12-13',
      '${Routes.briefing}?date=2026-12-13%20',
      '${Routes.briefing}?date=2026-12-13T08:00:00%2B08:00',
      Routes.briefing,
    ]) {
      testPhone(address, (t) async {
        final app = await _open(t, _app(), address: address);
        expect(_asked(app).single.queryParameters, isEmpty);
        expect(find.text('Priya Lim'), findsOneWidget);
      });
    }

    test('only a real YYYY-MM-DD day is kept', () {
      expect(briefingDate('2026-12-14'), '2026-12-14');
      expect(briefingDate('2028-02-29'), '2028-02-29');
      for (final bad in [null, '', '2026-02-30', '2026-13-01', '14/12/2026']) {
        expect(briefingDate(bad), isNull, reason: bad);
      }
    });
  });

  group('over the lock screen', () {
    testPhone('it says first names, and whole names for two students who '
        'share one; unlocked, whole names', (t) async {
      final day = example('coach_briefing');
      final items = day['items'] as List;
      items.add({...items.first as Map, 'id': 'l3', 'name': 'Priya Nair'});
      final phone = FakeLockScreen();
      final app = await _open(t, _app(phone: phone, briefing: day));
      expect(find.text('Alex'), findsOneWidget);
      expect(find.text('Priya Lim'), findsOneWidget);
      expect(find.text('Priya Nair'), findsOneWidget);
      expect(find.text('Alex Tan'), findsNothing);

      phone.isLocked = false;
      await app.container.read(overLockScreenProvider.notifier).check();
      await t.pumpAndSettle();
      expect(find.text('Alex Tan'), findsOneWidget);
    });

    testPhone('it shows, and a lesson asks the phone to unlock first; '
        'cancelled, nothing opens', (t) async {
      final phone = FakeLockScreen()..lets = false;
      final app = await _open(t, _app(phone: phone));
      expect(find.text(_cover), findsNothing);
      expect(find.text('Priya'), findsOneWidget);

      await t.tap(_item(_priya));
      await t.pumpAndSettle();
      expect(phone.asked, 1);
      expect(_at(app), Routes.briefing);

      phone.lets = true;
      await t.tap(_item(_priya));
      await t.pumpAndSettle();
      expect(phone.asked, 2);
      expect(_at(app), Routes.lesson(_priya));
      expect(find.text(_cover), findsNothing);
    });

    testPhone('Done works without unlocking, and leaves the cover', (t) async {
      final phone = FakeLockScreen();
      final app = await _open(t, _app(phone: phone));
      await t.tap(_done);
      await t.pumpAndSettle();
      expect(phone.asked, 0);
      expect(_at(app), Routes.home);
      expect(find.text(_cover), findsOneWidget);
    });

    testPhone('a swipe works without unlocking too', (t) async {
      final phone = FakeLockScreen();
      await _open(t, _app(phone: phone));
      await t.drag(find.text('Daily briefing'), const Offset(0, -800));
      await t.pumpAndSettle();
      expect(phone.asked, 0);
      expect(find.text(_cover), findsOneWidget);
    });
  });

  testPhone('the browser has no briefing: it shows Home', (t) async {
    final app = await _open(t, _app(web: true));
    expect(_at(app), Routes.home);
    expect(_asked(app), isEmpty);
  });

  testPhone("the push opens it with the notice's words", (t) async {
    final push = FakePushPhone(asked: true);
    final app = _app(push: push, answer: offline);
    await app.pump(t);
    push.tap(
      const PushNotice(
        kind: 'briefing',
        address: '${Routes.briefing}?date=$_date',
        alarm: true,
        channel: 'reminders',
        login: 'u1',
        body: _pushLine,
      ),
    );
    await t.pumpAndSettle();
    expect(_at(app), Routes.briefing);
    expect(_asked(app).single.queryParameters, {'date': _date});
    expect(find.text(_pushLine), findsOneWidget);
  });

  testPhone("a cold start from the briefing's notice carries its words", (
    t,
  ) async {
    final push = FakePushPhone(asked: true, openedBy: _briefingNotice());
    final app = _app(push: push, answer: offline);
    await app.pump(t);
    expect(_at(app), Routes.briefing);
    expect(find.text(_pushLine), findsOneWidget);
  });

  testPhone("a briefing for another login opens Home, without the words", (
    t,
  ) async {
    final push = FakePushPhone(asked: true);
    final app = _app(push: push);
    await app.pump(t);
    push.tap(_briefingNotice(login: 'u2'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.home);
    expect(_router(app).state.extra, isNull);
    expect(_asked(app), isEmpty);
  });

  testPhone('a briefing that names no login and waited for a sign-in opens '
      'Home, without the words', (t) async {
    final push = FakePushPhone(asked: true);
    final app = _app(push: push);
    await app.pump(t);
    unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
    await t.pumpAndSettle();
    push.tap(_briefingNotice(login: null));
    await t.pumpAndSettle();
    unawaited(
      app.container
          .read(sessionControllerProvider.notifier)
          .signInWithEmail('mei@example.com', 'a password'),
    );
    await t.pumpAndSettle();
    expect(_at(app), Routes.home);
    expect(_router(app).state.extra, isNull);
    expect(_asked(app), isEmpty);
  });

  testPhone("another screen's push never gets the words as its extra", (
    t,
  ) async {
    final push = FakePushPhone(asked: true);
    final app = _app(push: push);
    await app.pump(t);
    push.tap(
      const PushNotice(
        kind: 'booking_requested',
        address: Routes.scheduleRequests,
        channel: 'requests',
        login: 'u1',
        body: 'Marcus Tan asked for a lesson.',
      ),
    );
    await t.pumpAndSettle();
    expect(_router(app).state.uri.toString(), Routes.scheduleRequests);
    expect(_router(app).state.extra, isNull);
  });

  testPhone("Android's Back dismisses it to Home, as Done does", (t) async {
    final app = await _open(t, _app());
    final handled = await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(handled, isTrue);
    expect(_at(app), Routes.home);
  });

  testPhone('Back from a lesson reads the list again, so a lesson cancelled '
      'there leaves it', (t) async {
    var briefing = example('coach_briefing');
    final app = await _open(t, _app(answer: (_) => jsonReply(200, briefing)));
    expect(find.text('Priya Lim'), findsOneWidget);
    await t.tap(_item(_priya));
    await t.pumpAndSettle();
    expect(_at(app), Routes.lesson(_priya));
    // Cancelled on its page.
    briefing = example('coach_briefing');
    (briefing['items'] as List).removeAt(0);
    _router(app).pop();
    await t.pumpAndSettle();
    expect(_at(app), Routes.briefing);
    expect(_asked(app), hasLength(2));
    expect(find.text('Priya Lim'), findsNothing);
    expect(find.text('Alex Tan'), findsOneWidget);
  });

  testPhone('a tap before the first lock check has answered still asks the '
      'phone, and waits for it', (t) async {
    final phone = _SlowLock()..lets = false;
    final app = await _open(t, _app(phone: phone));
    // The cover's first check hasn't answered: the app thinks it is unlocked.
    await t.tap(_item(_priya));
    await t.pump();
    expect(_at(app), Routes.briefing);
    expect(phone.asked, 0);
    phone.gate.complete();
    await t.pumpAndSettle();
    expect(phone.asked, 1);
    expect(_at(app), Routes.briefing);
  });

  testPhone('fits a small phone at twice the text size', (t) async {
    final briefing = example('coach_briefing');
    final items = briefing['items'] as List;
    items.addAll([
      for (var i = 0; i < 4; i++) {...items.first as Map, 'id': 'more-$i'},
    ]);
    // Opened on a tall phone, then made small with large text: only the
    // briefing is measured, not Home under it.
    await _open(t, _app(briefing: briefing));
    t.view.physicalSize = const Size(320, 640);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    // Done stays on the screen; the list scrolls to its last lesson.
    expect(t.getRect(_done).bottom, lessThanOrEqualTo(640));
    await t.scrollUntilVisible(_item('more-3'), 100);
    expect(t.takeException(), isNull);
  });

  testPhone('screen readers hear the swipe, can dismiss, and hear each row '
      'as one button', (t) async {
    final handle = t.ensureSemantics();
    final app = await _open(t, _app());
    final screen = find.bySemanticsLabel('Daily briefing').first;
    final node = t.getSemantics(screen);
    expect(node.hint, 'Swipe up to dismiss');
    expect(node.getSemanticsData().hasAction(SemanticsAction.dismiss), isTrue);
    expect(
      t.getSemantics(_item(_priya)),
      matchesSemantics(
        label: '8:00 to 9:00 am\nPriya Lim\nKallang Tennis Centre',
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    expect(
      t.getSemantics(_done),
      matchesSemantics(
        label: 'Done',
        isButton: true,
        hasTapAction: true,
        isEnabled: true,
        hasEnabledState: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    node.owner!.performAction(node.id, SemanticsAction.dismiss);
    await t.pumpAndSettle();
    expect(_at(app), Routes.home);
    handle.dispose();
  });

  test(
    'a push carries its words: the alarm in data, others in notification',
    () {
      expect(
        PushNotice.fromData({
          'address': '/briefing?date=$_date',
          'body': _pushLine,
        }, body: 'other')!.body,
        _pushLine,
      );
      expect(
        PushNotice.fromData({
          'address': '/briefing?date=$_date',
        }, body: _pushLine)!.body,
        _pushLine,
      );
      expect(PushNotice.fromData({'address': '/home'})!.body, isNull);
    },
  );
}
