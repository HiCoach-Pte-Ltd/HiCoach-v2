import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show UncontrolledProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/calendar/calendar_controller.dart'
    show openGoogleProvider;
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../links/links_test.dart' show FakeSharing;

// "Google Calendar" in the app (piece A9, 5), on the API's example answers
// (docs/api/examples/student_calendar.json, student_calendar_disconnected.json
// and student_calendar_off.json). Lisa has connected lisa.moh@gmail.example.
// The app shows the server's words, and sends back the result Google's return
// opened it with.

const _path = '/api/v1/student/calendar';
const _google = 'https://accounts.google.com/o/oauth2/v2/auth?state=s';

/// The server's words for each result (`Student::CalendarPage::RESULTS`).
const _results = {
  'connected':
      'Google Calendar connected. Your lessons appear in it within a minute.',
  'connected_left':
      'Google Calendar connected, but your coming lessons may still be in the '
      'Google account you used before too. To remove them, delete the calendar '
      "called HiCoach in that account's Google Calendar.",
  'cancelled': 'Nothing was connected. You can connect any time.',
};

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

Map<String, dynamic> get _connected => _example('calendar');

Map<String, dynamic> get _notConnected =>
    _example('calendar_disconnected')['screen'] as Map<String, dynamic>;

Map<String, dynamic> get _off => _example('calendar_off');

const _lost =
    "Google stopped HiCoach's access to your calendar. Connect again to keep "
    'your lessons in it.';

Map<String, dynamic> get _accessLost => {
  ..._notConnected,
  'state': 'access_lost',
  'status_line': 'Access lost. Connect again',
  'connect': {'lost_line': _lost, 'button': 'Connect Google Calendar'},
};

/// [screen] as the server answers it for `?calendar=` in [o].
Map<String, dynamic> _answer(Map<String, dynamic> screen, RequestOptions o) => {
  ...screen,
  'result_line': _results[o.queryParameters['calendar']],
};

/// Lisa's phone (or the browser build, [web]), signed in on the student side.
/// [reply] answers first; [screen] is what the calendar screen reads each
/// time; Google's page opens into [opened], or doesn't ([opens] false).
TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  Map<String, dynamic> Function()? screen,
  List<Uri>? opened,
  Sharing? sharing,
  bool web = false,
  bool opens = true,
  List<String> sides = const ['student'],
}) => TestApp(
  token: 'tok',
  web: web,
  overrides: [
    openGoogleProvider.overrideWithValue((uri) async {
      opened?.add(uri);
      return opens;
    }),
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
  ],
  reply: (o) =>
      reply?.call(o) ??
      switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: sides),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
        ('GET', '/api/v1/student/lessons') => jsonReply(
          200,
          _example('lessons'),
        ),
        ('GET', '/api/v1/student/account') => jsonReply(
          200,
          _example('account'),
        ),
        ('GET', _path) => jsonReply(
          200,
          _answer(screen?.call() ?? _connected, o),
        ),
        ('POST', '$_path/connect') => jsonReply(200, {'url': _google}),
        ('DELETE', _path) => jsonReply(200, _example('calendar_disconnected')),
        ('GET', '/api/v1/coach/home') => jsonReply(
          200,
          readExample('coach_home'),
        ),
        ('GET', '/api/v1/coach/requests') => jsonReply(200, {
          'requests': <Object?>[],
        }),
        ('GET', '/api/v1/coach/calendar') => jsonReply(
          200,
          readExample('coach_calendar'),
        ),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  Size size = const Size(390, 2400),
}) => testWidgets(name, (t) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

GoRouter _router(TestApp app) => app.container.read(routerProvider);

String _at(TestApp app) => _router(app).state.uri.toString();

/// Google Calendar opened over Account as its row does, at [query].
Future<TestApp> _onCalendar(
  WidgetTester t,
  TestApp app, [
  String query = '',
]) async {
  await app.pump(t);
  _router(app).go(Routes.studentAccount);
  await t.pumpAndSettle();
  _router(app).push('${Routes.studentCalendar}$query');
  await t.pumpAndSettle();
  return app;
}

/// The phone opens the app from an address and brings it back to the front,
/// as after Google's page.
Future<void> _openAppLink(WidgetTester t, TestApp app, String path) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await _router(app).routeInformationProvider.didPushRouteInformation(
    RouteInformation(uri: Uri.parse('$appLinkScheme://app/$path')),
  );
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpAndSettle();
}

/// Scrolls [f] into view; large text pushes it past what the list has built.
Future<void> _show(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await t.ensureVisible(f);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await _show(t, f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder get _connect => find.byKey(const ValueKey('calendar-connect'));

Finder get _disconnect => find.byKey(const ValueKey('calendar-disconnect'));

Finder get _sheet => find.byType(BottomSheet);

Finder _inSheet(Finder f) => find.descendant(of: _sheet, matching: f);

/// The sheet's Disconnect, the Danger button.
Finder get _sure => _inSheet(find.widgetWithText(OutlinedButton, 'Disconnect'));

/// What the screen read, by its `?calendar=` (null: none).
List<String?> _reads(TestApp app) => [
  for (final r in app.requestsTo('GET', _path))
    r.queryParameters['calendar'] as String?,
];

void main() {
  testPhone('connected: the account, the lessons line, Apple Calendar and '
      'Disconnect, in the server\'s words', (t) async {
    final sharing = FakeSharing();
    final app = await _onCalendar(t, _app(sharing: sharing));
    final part = _connected['connected'] as Map<String, dynamic>;
    for (final text in [
      'Google Calendar',
      _connected['intro'] as String,
      part['line'] as String,
      part['keep_line'] as String,
      part['apple_line'] as String,
      part['disconnect_line'] as String,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(_disconnect, findsOneWidget);
    expect(_connect, findsNothing);
    // Opened from Account, there is no result to say.
    expect(find.byKey(const ValueKey('calendar-result')), findsNothing);
    expect(_reads(app), [null]);

    await _tap(t, find.text("Open Google's page"));
    expect(sharing.opened, [Uri.parse(part['apple_url'] as String)]);
    expect(t.takeException(), isNull);
  });

  testPhone('back from Google, the screen sends the result and says what '
      'happened', (t) async {
    final app = await _onCalendar(t, _app(), '?calendar=connected');
    expect(_reads(app), ['connected']);
    expect(find.text(_results['connected']!), findsOneWidget);
  });

  testPhone('another Google account with lessons still in the first: opened '
      'from Google\'s return, the screen says so', (t) async {
    final app = await _onCalendar(t, _app());
    await _openAppLink(t, app, 'my/account/calendar?calendar=connected_left');
    expect(_reads(app).last, 'connected_left');
    expect(find.text(_results['connected_left']!), findsOneWidget);
  });

  testPhone('nothing connected: the status as the heading and the connect '
      'button', (t) async {
    await _onCalendar(t, _app(screen: () => _notConnected));
    expect(find.text('Not connected'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Connect Google Calendar'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('calendar-lost')), findsNothing);
    expect(_disconnect, findsNothing);
  });

  testPhone('access lost: the alert over the connect button', (t) async {
    await _onCalendar(t, _app(screen: () => _accessLost));
    expect(find.text('Access lost. Connect again'), findsOneWidget);
    expect(find.text(_lost), findsOneWidget);
    expect(
      t.getTopLeft(find.text(_lost)).dy,
      lessThan(t.getTopLeft(_connect).dy),
    );
  });

  testPhone('switched off: the two lines, and "See your lessons" opens the '
      'Lessons tab', (t) async {
    final app = await _onCalendar(t, _app(screen: () => _off));
    final off = _off['off'] as Map<String, dynamic>;
    expect(find.text(off['line'] as String), findsOneWidget);
    expect(find.text(off['next_line'] as String), findsOneWidget);
    expect(_connect, findsNothing);
    await _tap(t, find.text('See your lessons'));
    expect(_at(app), Routes.studentLessons);
  });

  for (final (web, body) in [
    (false, {'from': 'phone', 'finishes': true}),
    (true, {'finishes': true}),
  ]) {
    testPhone('connecting asks for Google\'s page and opens it '
        '(${web ? 'the browser build' : 'a phone'})', (t) async {
      final opened = <Uri>[];
      final app = await _onCalendar(
        t,
        _app(screen: () => _notConnected, opened: opened, web: web),
      );
      await _tap(t, _connect);
      expect(app.requestsTo('POST', '$_path/connect').single.data, body);
      expect(opened, [Uri.parse(_google)]);
    });
  }

  testPhone('connecting while switched off says the server\'s sentence', (
    t,
  ) async {
    const said = "Google Calendar can't be connected here yet.";
    final opened = <Uri>[];
    var screen = _notConnected;
    await _onCalendar(
      t,
      _app(
        screen: () => screen,
        opened: opened,
        reply: (o) {
          if (o.method != 'POST') return null;
          screen = _off;
          return jsonReply(503, {
            'error': {'code': 'calendar_off', 'message': said},
          });
        },
      ),
    );
    await _tap(t, _connect);
    expect(opened, isEmpty);
    // Read again: the "off" part says it in its words, with its way to the
    // lessons, in place of the button and its refusal.
    expect(_connect, findsNothing);
    expect(find.text(said), findsNothing);
    expect(
      find.text("Connecting Google Calendar isn't available yet"),
      findsOneWidget,
    );
    expect(find.text('See your lessons'), findsOneWidget);
  });

  testPhone('the phone app opened again by Google\'s return shows the '
      'calendar as it is now, with the result', (t) async {
    var screen = _notConnected;
    final app = await _onCalendar(t, _app(screen: () => screen));
    expect(_connect, findsOneWidget);

    screen = _connected;
    await _openAppLink(t, app, 'my/account/calendar?calendar=connected');
    expect(_at(app), '${Routes.studentCalendar}?calendar=connected');
    expect(find.text(_results['connected']!), findsOneWidget);
    expect(_disconnect, findsOneWidget);
  });

  testPhone('Disconnect asks first; "Keep it" changes nothing; then the '
      'notice and the screen it answers', (t) async {
    var screen = _connected;
    final app = await _onCalendar(
      t,
      _app(
        screen: () => screen,
        reply: (o) {
          if (o.method == 'DELETE') screen = _notConnected;
          return null;
        },
      ),
      '?calendar=connected',
    );
    int account() => app.requestsTo('GET', '/api/v1/student/account').length;
    final reads = account();
    await _tap(t, _disconnect);
    expect(_inSheet(find.text('Disconnect Google Calendar?')), findsOneWidget);
    expect(
      _inSheet(
        find.text(
          'Disconnecting takes your coming lessons out of Google Calendar.',
        ),
      ),
      findsOneWidget,
    );
    await _tap(t, _inSheet(find.text('Keep it')));
    expect(app.requestsTo('DELETE', _path), isEmpty);
    expect(_disconnect, findsOneWidget);

    await _tap(t, _disconnect);
    await _tap(t, _sure);
    expect(app.requestsTo('DELETE', _path), hasLength(1));
    expect(find.text('Google Calendar disconnected.'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
    expect(_connect, findsOneWidget);
    // "Connected" goes.
    expect(find.text(_results['connected']!), findsNothing);

    // Read again (back in front), the result stays unsaid while nothing is
    // connected.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(_reads(app), ['connected', 'connected']);
    expect(find.text(_results['connected']!), findsNothing);
    expect(_connect, findsOneWidget);

    // Back on Account, its line is read again.
    await _tap(t, find.byTooltip('Back'));
    expect(account(), greaterThan(reads));
  });

  testPhone('disconnected with lessons still in Google Calendar: it stays '
      'on the screen, not in passing', (t) async {
    const said = 'Your lessons may still be in it. Delete the calendar.';
    var screen = _connected;
    await _onCalendar(
      t,
      _app(
        screen: () => screen,
        reply: (o) {
          if (o.method != 'DELETE') return null;
          screen = _notConnected;
          return jsonReply(200, {
            'notice': said,
            'lessons_left': true,
            'screen': _notConnected,
          });
        },
      ),
    );
    await _tap(t, _disconnect);
    await _tap(t, _sure);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byKey(const ValueKey('lessons-left')), findsOneWidget);
    expect(find.text(said), findsOneWidget);
  });

  testPhone('disconnected: the server\'s own notice, and what was said about '
      'the Google account used before goes', (t) async {
    const said = 'Your lessons left it.';
    var screen = _connected;
    await _onCalendar(
      t,
      _app(
        screen: () => screen,
        reply: (o) {
          if (o.method != 'DELETE') return null;
          screen = _notConnected;
          return jsonReply(200, {
            'notice': said,
            'lessons_left': false,
            'screen': _answer(_notConnected, o),
          });
        },
      ),
      '?calendar=connected_left',
    );
    expect(find.text(_results['connected_left']!), findsOneWidget);
    await _tap(t, _disconnect);
    await _tap(t, _sure);
    expect(find.widgetWithText(SnackBar, said), findsOneWidget);

    // Read again at the same address, the server says it again.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(_results['connected_left']!), findsNothing);
  });

  testPhone('a refused connect says why under the button', (t) async {
    await _onCalendar(
      t,
      _app(
        screen: () => _notConnected,
        reply: (o) => o.method == 'POST' ? errorReply(422, 'refused') : null,
      ),
    );
    await _tap(t, _connect);
    expect(find.text('test message for refused'), findsOneWidget);
    expect(_connect, findsOneWidget);
  });

  testPhone('says so when Google\'s page doesn\'t open', (t) async {
    await _onCalendar(t, _app(screen: () => _notConnected, opens: false));
    await _tap(t, _connect);
    expect(find.text("Google's page couldn't be opened."), findsOneWidget);
  });

  testPhone('a refused disconnect says why under the button', (t) async {
    const said = 'Something went wrong.';
    await _onCalendar(
      t,
      _app(
        reply: (o) => o.method == 'DELETE'
            ? jsonReply(500, {
                'error': {'code': 'server_error', 'message': said},
              })
            : null,
      ),
    );
    await _tap(t, _disconnect);
    await _tap(t, _sure);
    expect(find.text(said), findsOneWidget);
    expect(_disconnect, findsOneWidget);
  });

  testPhone('a double tap connects once', (t) async {
    final answer = Completer<void>();
    final opened = <Uri>[];
    final app = await _onCalendar(
      t,
      _app(screen: () => _notConnected, opened: opened),
    );
    app.adapter.hold = answer.future;
    await t.tap(_connect);
    await t.tap(_connect, warnIfMissed: false);
    await t.pump();
    await t.tap(_connect, warnIfMissed: false);
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/connect'), hasLength(1));
    expect(opened, hasLength(1));
  });

  testPhone('a double tap disconnects once', (t) async {
    final answer = Completer<void>();
    final app = await _onCalendar(t, _app());
    await t.tap(_disconnect);
    await t.tap(_disconnect, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(_sheet, findsOneWidget);
    app.adapter.hold = answer.future;
    await t.tap(_sure);
    await t.pump();
    await t.tap(_sure, warnIfMissed: false);
    await t.tap(_disconnect, warnIfMissed: false);
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', _path), hasLength(1));
    expect(_at(app), Routes.studentCalendar);
  });

  testPhone('with reduce motion, a double tap in the question closes only it', (
    t,
  ) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final app = await _onCalendar(t, _app());
    await _tap(t, _disconnect);
    final keep = _inSheet(find.text('Keep it'));
    await t.tap(keep);
    await t.tap(keep, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(_sheet, findsNothing);
    expect(_at(app), Routes.studentCalendar);
    expect(app.requestsTo('DELETE', _path), isEmpty);
  });

  testPhone('shows the wait, then the screen', (t) async {
    final answer = Completer<void>();
    final app = _app();
    await app.pump(t);
    _router(app).go(Routes.studentAccount);
    await t.pumpAndSettle();
    app.adapter.hold = answer.future;
    _router(app).push(Routes.studentCalendar);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(_disconnect, findsOneWidget);
  });

  testPhone('says when it could not load, and tries again', (t) async {
    var fail = true;
    final app = await _onCalendar(
      t,
      _app(
        reply: (o) => o.method == 'GET' && o.path == _path && fail
            ? errorReply(500, 'server_error')
            : null,
      ),
    );
    expect(find.text("Couldn't load your calendar."), findsOneWidget);
    fail = false;
    await _tap(t, find.text('Try again'));
    expect(find.text("Couldn't load your calendar."), findsNothing);
    expect(_disconnect, findsOneWidget);
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  testPhone('signed out meanwhile, it goes to Sign in without a failure', (
    t,
  ) async {
    await _onCalendar(
      t,
      _app(
        reply: (o) => o.method == 'GET' && o.path == _path
            ? errorReply(401, 'unauthorized')
            : null,
      ),
    );
    expect(find.text("Couldn't load your calendar."), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  for (final (part, screen, labels) in [
    ('connected', () => _connected, ["Open Google's page", 'Disconnect']),
    ('connect', () => _accessLost, ['Connect Google Calendar']),
    ('off', () => _off, ['See your lessons']),
  ]) {
    testPhone('a screen reader hears each button of "$part" by its label', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await _onCalendar(t, _app(screen: screen));
      for (final label in labels) {
        final node = find.semantics.byLabel(label).evaluate().single;
        expect(node.flagsCollection.isButton, isTrue, reason: label);
      }
      semantics.dispose();
    });
  }

  testPhone(
    'fits a phone at 200% text, with the question',
    size: const Size(390, 844),
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _onCalendar(t, _app(), '?calendar=connected');
      expect(t.takeException(), isNull);
      final part = _connected['connected'] as Map<String, dynamic>;
      for (final text in [
        _connected['intro'] as String,
        _results['connected']!,
        part['keep_line'] as String,
        part['apple_line'] as String,
      ]) {
        final f = find.text(text);
        await _show(t, f);
        expect(
          t.renderObject<RenderParagraph>(f).didExceedMaxLines,
          isFalse,
          reason: text,
        );
      }
      await _tap(t, _disconnect);
      expect(t.takeException(), isNull);
      await _tap(t, _sure);
      expect(t.takeException(), isNull);
      await _show(t, _connect);
      expect(t.takeException(), isNull);
    },
  );

  group('an address from outside the app', () {
    testPhone('opens the student\'s screen with its result', (t) async {
      final app = _app();
      await app.pump(t);
      await _openAppLink(t, app, 'my/account/calendar?calendar=cancelled');
      expect(_at(app), '${Routes.studentCalendar}?calendar=cancelled');
      expect(_reads(app), ['cancelled']);
      expect(find.text(_results['cancelled']!), findsOneWidget);
    });

    testPhone('with Google\'s answer finishes connecting, then opens the '
        'student\'s screen', (t) async {
      const finish = '/api/v1/calendar/google/finish';
      final app = _app(
        reply: (o) =>
            o.path == finish ? jsonReply(200, {'result': 'connected'}) : null,
      );
      await app.pump(t);
      await _openAppLink(t, app, 'my/account/calendar?finish_code=sealed');
      expect(app.requestsTo('POST', finish).single.data, {
        'finish_code': 'sealed',
      });
      expect(_at(app), '${Routes.studentCalendar}?calendar=connected');
      expect(find.text(_results['connected']!), findsOneWidget);
    });

    testPhone('drops a result the server never sends', (t) async {
      final app = _app();
      await app.pump(t);
      await _openAppLink(t, app, 'my/account/calendar?calendar=%3Cb%3Ehi');
      expect(_at(app), Routes.studentCalendar);
      expect(_reads(app), [null]);
    });

    testPhone('to any other screen of the student side opens Home', (t) async {
      final app = _app();
      await app.pump(t);
      await _openAppLink(t, app, 'my/account/holidays');
      expect(_at(app), Routes.studentHome);
    });

    testPhone('to the coach\'s screen opens a student\'s Home', (t) async {
      final app = _app();
      await app.pump(t);
      await _openAppLink(t, app, 'settings/calendar?calendar=connected');
      expect(_at(app), Routes.studentHome);
    });

    testPhone('to the student\'s screen opens a coach\'s Home', (t) async {
      final app = _app(sides: ['coach']);
      await app.pump(t);
      await _openAppLink(t, app, 'my/account/calendar?calendar=connected');
      expect(_at(app), Routes.home);
      expect(app.requestsTo('GET', _path), isEmpty);
    });

    testPhone('to the coach\'s screen still opens it for a coach', (t) async {
      final app = _app(sides: ['coach']);
      await app.pump(t);
      await _openAppLink(t, app, 'settings/calendar?calendar=connected');
      expect(_at(app), '${Routes.settingsCalendar}?calendar=connected');
      expect(find.text('Google Calendar connected.'), findsOneWidget);
    });

    testPhone('opens the student\'s screen once the app has signed back in', (
      t,
    ) async {
      final answer = Completer<void>();
      final app = _app();
      app.adapter.hold = answer.future;
      addTearDown(app.container.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: app.container,
          child: const HiCoachApp(),
        ),
      );
      await t.pump();
      await _router(app).routeInformationProvider.didPushRouteInformation(
        RouteInformation(
          uri: Uri.parse(
            '$appLinkScheme://app/my/account/calendar'
            '?calendar=connected',
          ),
        ),
      );
      await t.pump();
      answer.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(_at(app), '${Routes.studentCalendar}?calendar=connected');
      expect(find.text(_results['connected']!), findsOneWidget);
    });
  });

  group('leaving before the answer', () {
    testPhone('Google\'s page doesn\'t open over the page gone to', (t) async {
      final opened = <Uri>[];
      final app = _app(screen: () => _notConnected, opened: opened);
      await _onCalendar(t, app);
      // Still sliding away when the answer lands.
      await answeredAfter(t, app, _connect, () async {
        _router(app).pop();
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
      });
      expect(app.requestsTo('POST', '$_path/connect'), hasLength(1));
      expect(opened, isEmpty);
    });

    testPhone('lessons that may still be in Google Calendar are told', (
      t,
    ) async {
      const said = 'Your lessons may still be in it. Delete the calendar.';
      final app = _app(
        reply: (o) => o.method == 'DELETE'
            ? jsonReply(200, {
                'notice': said,
                'lessons_left': true,
                'screen': _notConnected,
              })
            : null,
      );
      await _onCalendar(t, app);
      await _tap(t, _disconnect);
      await answeredAfter(
        t,
        app,
        _sure,
        () => goTo(t, app, Routes.studentHome),
      );
      expect(find.text(said), findsOneWidget);
    });

    testPhone('Disconnect refused is told', (t) async {
      final app = _app(
        reply: (o) => o.method == 'DELETE' ? errorReply(422, 'refused') : null,
      );
      await _onCalendar(t, app);
      await _tap(t, _disconnect);
      await answeredAfter(
        t,
        app,
        _sure,
        () => goTo(t, app, Routes.studentHome),
      );
      expect(find.text('test message for refused'), findsOneWidget);
    });
  });
}
