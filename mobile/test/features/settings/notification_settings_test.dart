import 'dart:async';
import 'dart:ui' show AppLifecycleState, Tristate;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/api/api_error.dart' show unreadableAnswer;
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/push/push_phone.dart';
import 'package:hi_coach/core/widgets/page_band.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/fake_push.dart';
import '../../support/older_read.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';

// The Notifications screen (slice 8, piece 10): what this phone allows, the
// coach's alarm and daily briefing switch, and the line for what can't be
// turned off. The phone is FakePushPhone; the server is the fake API.

const _path = '/api/v1/me/notifications';
const _coachAlways =
    "Notifications about anything waiting for your answer can't be turned off.";
const _studentAlways =
    'Lesson reminders, and notifications about anything waiting for your '
    "answer, can't be turned off.";
const _webLine =
    'Notifications come through the HiCoach app on your phone. Open this '
    'screen in the app to check them.';

/// A signed-in login. [settings] answers the GET and [patch] the PATCH; by
/// default the briefing is on and a PATCH saves what was sent.
TestApp _app({
  PushPhone? phone,
  List<String> sides = const ['coach'],
  bool web = false,
  FutureOr<ResponseBody> Function()? settings,
  FutureOr<ResponseBody> Function()? patch,
  FutureOr<ResponseBody> Function()? account,
}) => TestApp(
  token: 'tok',
  web: web,
  // Home asks nothing: the phone has been asked already.
  fullScreenAsked: InMemoryTokenStore()..write('asked'),
  overrides: [
    pushPhoneProvider.overrideWithValue(
      phone ?? FakePushPhone(asked: true, notifications: true),
    ),
  ],
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson(sides: sides)}),
    ('POST', '/api/v1/devices') => jsonReply(200, {'device': {}}),
    ('GET', '/api/v1/coach/home') => jsonReply(200, readExample('coach_home')),
    ('GET', '/api/v1/coach/requests') => jsonReply(200, {
      'requests': <Object?>[],
    }),
    ('GET', '/api/v1/student/home') => jsonReply(
      200,
      readExample('student_home'),
    ),
    ('GET', '/api/v1/student/account') =>
      account?.call() ?? jsonReply(200, readExample('student_account')),
    ('GET', _path) =>
      settings?.call() ??
          jsonReply(200, {
            'coach': true,
            'daily_briefing': true,
            'review_notices': true,
          }),
    ('PATCH', _path) =>
      patch?.call() ??
          jsonReply(200, {
            'coach': true,
            'daily_briefing': (o.data as Map)['daily_briefing'] ?? true,
            'review_notices': (o.data as Map)['review_notices'] ?? true,
          }),
    _ => errorReply(404, 'not_found'),
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

/// Opens the screen from the coach's Settings, as its row does.
Future<void> _openAsCoach(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.settings);
  await t.pumpAndSettle();
  await t.tap(find.byKey(const ValueKey('settings-notifications')));
  await t.pumpAndSettle();
}

/// Opens the screen from the student's Account tab, as its row does.
Future<void> _openAsStudent(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).go(Routes.studentAccount);
  await t.pumpAndSettle();
  await t.tap(find.byKey(const ValueKey('account-notifications')));
  await t.pumpAndSettle();
}

Finder get _switch => find.byKey(const ValueKey('briefing-switch'));
Finder get _reviewsSwitch =>
    find.byKey(const ValueKey('review-notices-switch'));

bool _switchOn(WidgetTester t) => t.widget<SwitchListTile>(_switch).value;

/// The words of the row keyed [key], joined: its title and line.
String _row(String key) => find
    .descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Text))
    .evaluate()
    .map((e) => (e.widget as Text).data)
    .join(' / ');

Future<void> _backToTheFront(WidgetTester t) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpAndSettle();
}

ResponseBody _failed() => jsonReply(500, {
  'error': {'code': 'server_error', 'message': 'Something went wrong.'},
});

void main() {
  group('a coach', () {
    testPhone('sees this phone, the alarm, the briefing switch and the line', (
      t,
    ) async {
      await _openAsCoach(t, _app());
      expect(_row('phone-notifications'), 'Notifications / On');
      expect(
        _row('phone-alarm'),
        'Alarm for lesson requests / Opens over the lock screen',
      );
      expect(find.text('Daily briefing at 8 pm'), findsOneWidget);
      expect(_switchOn(t), isTrue);
      expect(find.text(_coachAlways), findsOneWidget);
      // Everything allowed: no button to the phone's settings.
      expect(find.byKey(const ValueKey('phone-settings')), findsNothing);
    });

    testPhone('turns the briefing off and on, saved each time', (t) async {
      final app = _app();
      await _openAsCoach(t, app);

      await t.tap(_switch);
      await t.pumpAndSettle();
      expect(_switchOn(t), isFalse);
      await t.tap(_switch);
      await t.pumpAndSettle();
      expect(_switchOn(t), isTrue);
      expect(
        [for (final r in app.requestsTo('PATCH', _path)) r.data],
        [
          {'daily_briefing': false},
          {'daily_briefing': true},
        ],
      );
    });

    testPhone('switched off while the app reads it again, it stays off', (
      t,
    ) async {
      final app = _app();
      await _openAsCoach(t, app);
      await olderReadLands(
        t,
        app,
        path: _path,
        after: {'coach': true, 'daily_briefing': false, 'review_notices': true},
        press: () => t.tap(_switch),
        shows: () => expect(_switchOn(t), isFalse),
      );
    });

    testPhone('a save that fails puts the switch back and says why', (t) async {
      final answer = Completer<ResponseBody>();
      final app = _app(patch: () => answer.future);
      await _openAsCoach(t, app);

      await t.tap(_switch);
      await t.pump();
      // It moves at once while the save is on its way, and waits for it.
      expect(_switchOn(t), isFalse);
      await t.tap(_switch);

      answer.complete(_failed());
      await t.pumpAndSettle();
      expect(_switchOn(t), isTrue);
      expect(app.requestsTo('PATCH', _path), hasLength(1));
      expect(find.text('Something went wrong.'), findsOneWidget);
    });

    testPhone('a save whose answer is lost shows what HiCoach has', (t) async {
      var on = true;
      await _openAsCoach(
        t,
        _app(
          settings: () => jsonReply(200, {'coach': true, 'daily_briefing': on}),
          patch: () {
            on = false;
            return noAnswer(RequestOptions(path: _path));
          },
        ),
      );
      await t.tap(_switch);
      await t.pumpAndSettle();
      expect(_switchOn(t), isFalse);
      expect(find.textContaining("HiCoach's answer didn't"), findsOneWidget);
    });

    testPhone('loading, then failed with Try again, then the switch', (
      t,
    ) async {
      final first = Completer<ResponseBody>();
      var reads = 0;
      final app = _app(
        settings: () => ++reads == 1
            ? first.future
            : jsonReply(200, {'coach': true, 'daily_briefing': false}),
      );
      await app.pump(t);
      app.container.read(routerProvider).push(Routes.settingsNotifications);
      await t.pump();
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(_switch, findsNothing);

      first.complete(_failed());
      await t.pumpAndSettle();
      expect(
        find.text("Couldn't load your notification settings."),
        findsOneWidget,
      );

      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(_switchOn(t), isFalse);
    });

    testPhone('Android without full-screen: Open settings asks for it', (
      t,
    ) async {
      final phone = FakePushPhone(
        asked: true,
        notifications: true,
        fullScreen: false,
      );
      await _openAsCoach(t, _app(phone: phone));
      expect(
        _row('phone-alarm'),
        'Alarm for lesson requests / Comes as an ordinary notification',
      );

      await t.tap(find.text('Open settings'));
      await t.pumpAndSettle();
      expect(phone.fullScreenAsks, 1);
      expect(phone.settingsOpens, 0);
      expect(
        _row('phone-alarm'),
        'Alarm for lesson requests / Opens over the lock screen',
      );
    });

    testPhone('iPhone without time-sensitive: Open settings opens the '
        "phone's notification settings", (t) async {
      final phone = FakePushPhone(
        asked: true,
        notifications: true,
        fullScreen: false,
        platform: 'ios',
      );
      await _openAsCoach(t, _app(phone: phone));
      expect(
        _row('phone-alarm'),
        'Alarm for lesson requests / Stopped by Focus',
      );

      await t.tap(find.text('Open settings'));
      await t.pumpAndSettle();
      expect(phone.settingsOpens, 1);
      expect(phone.fullScreenAsks, 0);
    });
  });

  group('this phone', () {
    testPhone('notifications off: Open settings, and back from the phone '
        'the screen reads it again', (t) async {
      final phone = FakePushPhone(asked: true, notifications: false);
      final app = _app(phone: phone);
      await _openAsCoach(t, app);
      expect(_row('phone-notifications'), 'Notifications / Off');
      expect(
        _row('phone-alarm'),
        'Alarm for lesson requests / Needs notifications on',
      );

      await t.tap(find.text('Open settings'));
      await t.pumpAndSettle();
      expect(phone.settingsOpens, 1);

      // Turned on in the phone's settings, then back to the app.
      phone.notifications = true;
      await _backToTheFront(t);
      expect(_row('phone-notifications'), 'Notifications / On');
      expect(find.text('Open settings'), findsNothing);
      // AppFrame tells the server at the same moment (piece 8).
      expect(
        app.requestsTo('POST', '/api/v1/devices').last.data,
        containsPair('allows_notifications', true),
      );
    });

    testPhone("never asked: the button shows the phone's own question", (
      t,
    ) async {
      final phone = FakePushPhone(asked: true, notifications: false);
      final app = _app(phone: phone, sides: ['student']);
      await app.pump(t);
      // A phone that has never asked (Home's question is tested with
      // PushDevices).
      phone.asked = false;
      app.container.read(routerProvider).push(Routes.studentNotifications);
      await t.pumpAndSettle();

      await t.tap(find.text('Turn on notifications'));
      await t.pumpAndSettle();
      expect(phone.asks, 1);
      expect(phone.settingsOpens, 0);
      expect(_row('phone-notifications'), 'Notifications / On');
    });
  });

  testPhone('a student sees this phone and the line, with no alarm and no '
      'switch', (t) async {
    final app = _app(sides: ['student']);
    await _openAsStudent(t, app);
    // The Ink band of every Account page.
    expect(find.byType(HcPageBand), findsOneWidget);
    expect(_row('phone-notifications'), 'Notifications / On');
    expect(find.byKey(const ValueKey('phone-alarm')), findsNothing);
    expect(_switch, findsNothing);
    expect(find.text('Daily briefing at 8 pm'), findsNothing);
    expect(find.text(_studentAlways), findsOneWidget);
    // A student has nothing to switch, so the server isn't asked.
    expect(app.requestsTo('GET', _path), isEmpty);
  });

  testPhone('a coach login with no profile yet sees neither the alarm row nor '
      'the switch', (t) async {
    final app = _app(
      phone: FakePushPhone(asked: true, notifications: true, fullScreen: false),
      settings: () => jsonReply(200, {'coach': false, 'daily_briefing': null}),
    );
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.settingsNotifications);
    await t.pumpAndSettle();
    expect(_row('phone-notifications'), 'Notifications / On');
    expect(find.byKey(const ValueKey('phone-alarm')), findsNothing);
    expect(_switch, findsNothing);
    // Nor the alarm's button.
    expect(find.byKey(const ValueKey('phone-settings')), findsNothing);
  });

  testPhone('the alarm row waits for the server', (t) async {
    final answer = Completer<ResponseBody>();
    final app = _app(settings: () => answer.future);
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.settingsNotifications);
    await t.pump();
    await t.pump();
    expect(_row('phone-notifications'), 'Notifications / On');
    expect(find.byKey(const ValueKey('phone-alarm')), findsNothing);

    answer.complete(jsonReply(200, {'coach': true, 'daily_briefing': true}));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('phone-alarm')), findsOneWidget);
  });

  group('a login that is both coach and parent', () {
    testPhone('finds Notifications in the coach settings', (t) async {
      final app = _app(sides: ['coach', 'student']);
      await _openAsCoach(t, app);
      expect(find.byKey(const ValueKey('phone-alarm')), findsOneWidget);
      expect(_switch, findsOneWidget);
    });

    testPhone('on the student side sees this phone and the line only', (
      t,
    ) async {
      final app = _app(sides: ['coach', 'student']);
      await app.pump(t);
      app.container
          .read(sessionControllerProvider.notifier)
          .useSide(Side.student);
      await t.pumpAndSettle();
      app.container.read(routerProvider).go(Routes.studentAccount);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('account-notifications')));
      await t.pumpAndSettle();
      expect(_row('phone-notifications'), 'Notifications / On');
      expect(find.byKey(const ValueKey('phone-alarm')), findsNothing);
      expect(_switch, findsNothing);
      expect(find.text(_studentAlways), findsOneWidget);
      expect(app.requestsTo('GET', _path), isEmpty);
    });
  });

  group("the student's Account row", () {
    testPhone('is there while the account is loading', (t) async {
      final never = Completer<ResponseBody>();
      final app = _app(sides: ['student'], account: () => never.future);
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentAccount);
      await t.pump();
      await t.pump();
      await t.tap(find.byKey(const ValueKey('account-notifications')));
      await t.pumpAndSettle();
      expect(find.text(_studentAlways), findsOneWidget);
    });

    testPhone('is there when the account failed to load', (t) async {
      final app = _app(
        sides: ['student'],
        account: () => errorReply(500, 'server_error'),
      );
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentAccount);
      await t.pumpAndSettle();
      expect(find.text("Couldn't load your account."), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('account-notifications')));
      await t.pumpAndSettle();
      expect(find.text(_studentAlways), findsOneWidget);
    });
  });

  testPhone('a save whose answer can\'t be read doesn\'t blame the connection, '
      'and puts the switch back', (t) async {
    // An answer the app can't read: not an ApiError.
    await _openAsCoach(t, _app(patch: () => jsonReply(200, {'coach': 'yes'})));
    await t.tap(_switch);
    await t.pumpAndSettle();
    expect(_switchOn(t), isTrue);
    expect(find.text(unreadableAnswer), findsOneWidget);
  });

  testPhone('back at the front after leaving the app, the screen reads the '
      'phone again with no tap', (t) async {
    final phone = FakePushPhone(asked: true, notifications: false);
    await _openAsCoach(t, _app(phone: phone));
    expect(_row('phone-notifications'), 'Notifications / Off');

    phone.notifications = true;
    // The steps the phone reports on the way out and back (the test binding
    // doesn't fill them in, and AppLifecycleListener asserts on a jump).
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pump();
    expect(_row('phone-notifications'), 'Notifications / Off');
    for (final state in const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
    expect(_row('phone-notifications'), 'Notifications / On');
  });

  group('when the phone', () {
    testPhone("can't say what it allows: a short line with Try again", (
      t,
    ) async {
      final phone = FakePushPhone(asked: true, notifications: true)
        ..permissionFails = true;
      await _openAsCoach(t, _app(phone: phone));
      expect(
        find.text("Couldn't read this phone's notification settings."),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('phone-notifications')), findsNothing);

      phone.permissionFails = false;
      await t.tap(find.byKey(const ValueKey('phone-try-again')));
      await t.pumpAndSettle();
      expect(_row('phone-notifications'), 'Notifications / On');
    });

    testPhone('build has no push: no "This phone" part and no failed line', (
      t,
    ) async {
      await _openAsCoach(t, _app(phone: const NoPushPhone()));
      expect(find.text('This phone'), findsNothing);
      expect(find.byKey(const ValueKey('phone-failed')), findsNothing);
      expect(_switch, findsOneWidget);
    });
  });

  testPhone('in the browser the screen says notices come through the phone '
      'app, and a coach has only the new reviews switch', (t) async {
    final app = _app(web: true);
    await _openAsCoach(t, app);
    expect(find.text(_webLine), findsOneWidget);
    expect(find.text(_coachAlways), findsOneWidget);
    expect(find.byKey(const ValueKey('phone-notifications')), findsNothing);
    expect(_switch, findsNothing);
    expect(_reviewsSwitch, findsOneWidget);
  });

  group('the new reviews switch', () {
    testPhone('is under the daily briefing, with its words', (t) async {
      await _openAsCoach(t, _app());
      expect(
        t.getTopLeft(_reviewsSwitch).dy,
        greaterThan(t.getTopLeft(_switch).dy),
      );
      expect(
        _row('review-notices-switch'),
        'New reviews / When a student '
        'rates you.',
      );
      expect(t.widget<SwitchListTile>(_reviewsSwitch).value, isTrue);
    });

    testPhone('turning it off sends review_notices and shows what the '
        'server saved', (t) async {
      // The first answer keeps it on: the switch shows the server's answer,
      // not what was tapped.
      var keptOn = true;
      final app = _app(
        patch: () => jsonReply(200, {
          'coach': true,
          'daily_briefing': true,
          'review_notices': keptOn,
        }),
      );
      await _openAsCoach(t, app);
      await t.tap(_reviewsSwitch);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(_reviewsSwitch).value, isTrue);

      keptOn = false;
      await t.tap(_reviewsSwitch);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(_reviewsSwitch).value, isFalse);
      expect(_switchOn(t), isTrue);
      expect(
        [for (final r in app.requestsTo('PATCH', _path)) r.data],
        [
          {'review_notices': false},
          {'review_notices': false},
        ],
      );
    });

    testPhone('a save that fails puts it back and says why', (t) async {
      await _openAsCoach(t, _app(patch: _failed));
      await t.tap(_reviewsSwitch);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(_reviewsSwitch).value, isTrue);
      expect(find.text('Something went wrong.'), findsOneWidget);
    });

    testPhone('a server without the switch shows none', (t) async {
      await _openAsCoach(
        t,
        _app(
          settings: () =>
              jsonReply(200, {'coach': true, 'daily_briefing': true}),
        ),
      );
      expect(_switch, findsOneWidget);
      expect(_reviewsSwitch, findsNothing);
    });
  });

  testPhone('at twice the text size it fits, and the switch is a labelled '
      'toggle', (t) async {
    final semantics = t.ensureSemantics();
    final app = _app(
      phone: FakePushPhone(asked: true, notifications: true, fullScreen: false),
    );
    await app.pump(t);
    // The screen alone (go, not push), so only it is laid out at 2x.
    app.container.read(routerProvider).go(Routes.settingsNotifications);
    await t.pumpAndSettle();
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    final data = t.getSemantics(_switch).getSemanticsData();
    expect(data.label, contains('Daily briefing at 8 pm'));
    // A toggle (none would mean no on/off state at all), and on.
    expect(data.flagsCollection.isToggled, Tristate.isTrue);
    expect(
      t.getSize(find.byKey(const ValueKey('phone-settings'))).height,
      greaterThanOrEqualTo(48),
    );
    semantics.dispose();
  });

  group('leaving before the answer', () {
    testPhone('a switch refused is told', (t) async {
      final app = _app(patch: () => errorReply(422, 'refused'));
      await _openAsCoach(t, app);
      await answeredAfter(t, app, _switch, () => goTo(t, app, Routes.home));
      expect(find.text('test message for refused'), findsOneWidget);
    });
  });
}
