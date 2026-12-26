import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/calendar/calendar_controller.dart';
import 'package:hi_coach/features/calendar/calendar_screen.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppLifecycleState,
        Checkbox,
        RouteInformation,
        Size,
        SnackBar,
        ValueKey;

import '../../support/can_press.dart';
import '../../support/fake_api.dart';
import '../../support/older_read.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

const _main = 'daniel.reyes@gmail.example';
const _family = 'family@group.calendar.example';

/// Records the links opened outside the app.
class _OpenedLinks implements Sharing {
  @override
  dynamic noSuchMethod(Invocation _) => throw UnimplementedError();

  final opened = <Uri>[];

  @override
  Future<void> copy(String text) async {}

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }

  @override
  Future<void> share(
    String text, {
    required Object origin,
    String? subject,
  }) async {}
}

Map<String, dynamic> _calendar({
  bool available = true,
  bool connected = true,
  bool accessLost = false,
}) {
  final json = readExample('coach_calendar')! as Map<String, dynamic>;
  json['available'] = available;
  json['connected'] = connected;
  json['access_lost'] = accessLost;
  if (!connected) {
    json['google_account'] = null;
    json['calendars'] = <Object?>[];
  }
  return json;
}

/// A signed-in coach; the calendar screen answers [calendar], and changes
/// answer with [after].
TestApp _app(
  Map<String, dynamic> calendar, {
  Map<String, dynamic>? after,
  List<Uri>? opened,
  Sharing? sharing,
  bool web = false,
  ResponseBody Function()? finish,
  bool changeRefused = false,
}) => TestApp(
  token: 'tok',
  web: web,
  now: _saturdayMorning,
  overrides: [
    openGoogleProvider.overrideWithValue((uri) async {
      opened?.add(uri);
      return true;
    }),
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
  ],
  reply: (o) => switch ((o.method, o.path)) {
    (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
    ('GET', '/api/v1/coach/home') => jsonReply(200, readExample('coach_home')),
    ('GET', '/api/v1/coach/requests') => jsonReply(200, {
      'requests': <Object?>[],
    }),
    ('GET', '/api/v1/coach/settings') => jsonReply(
      200,
      readExample('coach_settings'),
    ),
    ('GET', '/api/v1/coach/calendar') => jsonReply(200, calendar),
    ('POST', '/api/v1/coach/calendar/connect') => jsonReply(200, {
      'url': 'https://accounts.google.com/o/oauth2/v2/auth?state=s',
    }),
    ('POST', _finishPath) when finish != null => finish(),
    ('PATCH' || 'DELETE', '/api/v1/coach/calendar') when changeRefused =>
      errorReply(422, 'refused'),
    ('PATCH', '/api/v1/coach/calendar') ||
    ('DELETE', '/api/v1/coach/calendar') => jsonReply(200, after ?? calendar),
    _ => errorReply(404, 'not_found'),
  },
);

const _finishPath = '/api/v1/calendar/google/finish';

Future<void> _open(WidgetTester t, TestApp app, [String query = '']) async {
  await app.pump(t);
  app.container.read(routerProvider).go('${Routes.settingsCalendar}$query');
  await t.pumpAndSettle();
}

/// The phone opens the app from an address and brings it back to the front,
/// as after Google's page.
Future<void> _openAppLink(WidgetTester t, TestApp app, String path) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await app.container
      .read(routerProvider)
      .routeInformationProvider
      .didPushRouteInformation(
        RouteInformation(uri: Uri.parse('$appLinkScheme://app/$path')),
      );
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpAndSettle();
}

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

void main() {
  for (final (what, press, after) in [
    (
      'a calendar unticked while the page is read again stays unticked',
      (WidgetTester t) => t.tap(find.byKey(const ValueKey('calendar-$_main'))),
      () {
        final json = _calendar();
        for (final c in json['calendars'] as List) {
          (c as Map)['blocks'] = false;
        }
        return json;
      },
    ),
    (
      'disconnected while the page is read again, it stays so',
      (WidgetTester t) async {
        await t.tap(find.text('Disconnect'));
        await t.pumpAndSettle();
        await t.tap(find.text('Disconnect').last);
      },
      () => _calendar(connected: false),
    ),
  ]) {
    testPhone(what, (t) async {
      final app = _app(_calendar(), after: after());
      await _open(t, app);
      await olderReadLands(
        t,
        app,
        path: '/api/v1/coach/calendar',
        after: after(),
        press: () => press(t),
        shows: () {
          if (after()['connected'] == false) {
            expect(find.text('Disconnect'), findsNothing);
          } else {
            final box = find.descendant(
              of: find.byKey(const ValueKey('calendar-$_main')),
              matching: find.byType(Checkbox),
            );
            expect(t.widget<Checkbox>(box).value, isFalse);
          }
        },
      );
    });
  }

  for (final connected in [true, false]) {
    testPhone('its ${connected ? 'calendars' : 'button'} can be pressed once '
        'until the answer comes', (t) async {
      final app = _app(_calendar(connected: connected));
      await _open(t, app);
      final one = find.byKey(
        ValueKey('calendar-${connected ? _main : 'connect'}'),
      );
      expect(canPress(t, one), isTrue);
      final answer = slow(app);
      await t.tap(one);
      await t.pump();
      expect(canPress(t, one), isFalse);
      answer();
      await t.pumpAndSettle();
      expect(canPress(t, one), isTrue);
    });
  }

  testPhone('Settings has a Google Calendar row that opens the screen', (
    t,
  ) async {
    final app = _app(_calendar(connected: false));
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('home-profile')));
    await t.pumpAndSettle();

    expect(find.text('Busy times block lesson times'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('settings-calendar')));
    await t.pumpAndSettle();
    expect(find.text('Google Calendar'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-connect')), findsOneWidget);
  });

  testPhone('Settings leaves the row out while Google Calendar is off', (
    t,
  ) async {
    final app = _app(_calendar(available: false, connected: false));
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('home-profile')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-calendar')), findsNothing);
  });

  testPhone('Connect asks the server for Google\'s page and opens it', (
    t,
  ) async {
    final opened = <Uri>[];
    final app = _app(_calendar(connected: false), opened: opened);
    await _open(t, app);

    await t.tap(find.byKey(const ValueKey('calendar-connect')));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '/api/v1/coach/calendar/connect'),
      hasLength(1),
    );
    expect(opened.single.host, 'accounts.google.com');
  });

  for (final (web, from) in [(true, 'web'), (false, 'phone')]) {
    testPhone('connecting tells the server it started in the $from app', (
      t,
    ) async {
      final app = _app(_calendar(connected: false), web: web);
      await _open(t, app);
      await t.tap(find.byKey(const ValueKey('calendar-connect')));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('POST', '/api/v1/coach/calendar/connect').single.data,
        {'from': from, 'finishes': true},
      );
    });
  }

  testPhone('the phone app opened again after Google shows the calendar as it '
      'is now', (t) async {
    final calendar = _calendar(connected: false);
    final app = _app(calendar);
    await _open(t, app);
    expect(find.byKey(const ValueKey('calendar-connect')), findsOneWidget);

    calendar.addAll(_calendar());
    await _openAppLink(t, app, 'settings/calendar?calendar=connected');
    expect(find.text('Google Calendar connected.'), findsOneWidget);
    expect(find.text('Connected as $_main'), findsOneWidget);
  });

  testPhone('back from Google with an answer, the app finishes with its own '
      'sign-in and shows what happened', (t) async {
    final calendar = _calendar(connected: false);
    final app = _app(
      calendar,
      finish: () {
        calendar.addAll(_calendar());
        return jsonReply(200, {'result': 'connected'});
      },
    );
    await _open(t, app);
    await _openAppLink(t, app, 'settings/calendar?finish_code=sealed');
    expect(app.requestsTo('POST', _finishPath).single.data, {
      'finish_code': 'sealed',
    });
    expect(
      app.container.read(routerProvider).state.uri.toString(),
      '${Routes.settingsCalendar}?calendar=connected',
    );
    expect(find.text('Google Calendar connected.'), findsOneWidget);
    expect(find.text('Connected as $_main'), findsOneWidget);
  });

  for (final (result, line) in [
    (
      'connected_left',
      'Google Calendar connected, but your coming lessons may still be in '
          'the Google account you used before too. To remove them, delete the '
          "calendar called HiCoach in that account's Google Calendar.",
    ),
    (
      'connected_soon',
      'Google Calendar connected. Your coming lessons are also still in the '
          'Google account you used before. HiCoach takes them out once Google '
          'answers.',
    ),
  ]) {
    testPhone('another Google account with lessons still in the first '
        '($result): the screen says so until the coach disconnects', (t) async {
      final calendar = _calendar();
      final app = _app(
        calendar,
        finish: () => jsonReply(200, {'result': result}),
      );
      await _open(t, app, '?finish_code=sealed');
      expect(find.text(line), findsOneWidget);

      calendar.addAll(_calendar(connected: false));
      app.container.invalidate(calendarProvider);
      await t.pumpAndSettle();
      expect(find.text(line), findsNothing);
    });
  }

  testPhone('an answer someone else asked for connects nothing, and says so', (
    t,
  ) async {
    final app = _app(
      _calendar(connected: false),
      finish: () => jsonReply(200, {'result': 'other_login'}),
    );
    await _open(t, app, '?finish_code=sealed');
    expect(
      find.text(
        'That was started from a different sign-in, so nothing was connected. '
        'Connect again here.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('calendar-connect')), findsOneWidget);
  });

  testPhone('finishing that fails can be tried again, or left', (t) async {
    var fails = 2;
    final app = _app(
      _calendar(connected: false),
      finish: () => fails-- > 0
          ? errorReply(500, 'server_error')
          : jsonReply(200, {'result': 'not_allowed'}),
    );
    await _open(t, app, '?finish_code=sealed');
    expect(
      find.text("Couldn't finish connecting Google Calendar."),
      findsOneWidget,
    );
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    final answer = slow(app);
    await t.tap(find.text('Try again'));
    await t.pump();
    // Said to be going on, and not to be pressed again meanwhile.
    expect(find.text('Connecting Google Calendar…'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    answer();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('calendar-result')), findsOneWidget);

    fails = 1;
    app.container
        .read(routerProvider)
        .go('${Routes.settingsCalendar}?finish_code=another');
    await t.pumpAndSettle();
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('calendar-connect')), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-result')), findsNothing);
  });

  testPhone('connecting again after disconnecting shows the calendar', (
    t,
  ) async {
    final app = _app(_calendar(), after: _calendar(connected: false));
    await _open(t, app);
    await _openAppLink(t, app, 'settings/calendar?calendar=connected');
    await t.tap(find.byKey(const ValueKey('calendar-disconnect')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('calendar-disconnect-sure')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('calendar-connect')), findsOneWidget);
    expect(find.text('Google Calendar connected.'), findsNothing);

    await _openAppLink(t, app, 'settings/calendar?calendar=connected');
    expect(find.text('Connected as $_main'), findsOneWidget);
  });

  testPhone('an address from outside the app opens no other screen', (t) async {
    final app = _app(_calendar());
    await _open(t, app);
    await _openAppLink(t, app, 'settings/bank-account');
    expect(
      app.container.read(routerProvider).state.uri.toString(),
      Routes.home,
    );
  });

  testPhone('back from Google, the screen says what happened', (t) async {
    final app = _app(_calendar(connected: false));
    await _open(t, app, '?calendar=not_allowed');
    expect(
      find.text(
        'HiCoach needs every box ticked on Google\'s page. Connect again and '
        'leave them all ticked.',
      ),
      findsOneWidget,
    );
  });

  testPhone('connected: the account, and ticking a calendar makes it block '
      'lesson times', (t) async {
    final after = _calendar();
    (after['calendars'] as List<dynamic>).cast<Map<String, dynamic>>().forEach(
      (c) => c['blocks'] = true,
    );
    final app = _app(_calendar(), after: after);
    await _open(t, app, '?calendar=connected');

    expect(find.text('Google Calendar connected.'), findsOneWidget);
    expect(find.text('Connected as $_main'), findsOneWidget);
    expect(find.text('Your main calendar'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('calendar-$_family')));
    await t.pumpAndSettle();
    final sent =
        app.requestsTo('PATCH', '/api/v1/coach/calendar').single.data
            as Map<String, dynamic>;
    expect(sent['blocking_ids'], [_main, _family]);
    expect(sent['changed'], [_family]);
  });

  // Coach screens audit, finding 19: no heading over an empty list.
  testPhone(
    'an account with no calendars of its own says so, under no heading',
    (t) async {
      final calendar = _calendar()..['calendars'] = <Object?>[];
      await _open(t, _app(calendar));
      expect(find.text('Connected as $_main'), findsOneWidget);
      expect(
        find.text(
          'This Google account has no calendars of its own, so no busy times '
          'block lesson times.',
        ),
        findsOneWidget,
      );
      expect(find.text('Calendars that block lesson times'), findsNothing);
      expect(
        find.text('Busy times are checked every 15 minutes.'),
        findsNothing,
      );
    },
  );

  testPhone('Disconnect asks first, then disconnects', (t) async {
    final app = _app(_calendar(), after: _calendar(connected: false));
    await _open(t, app);

    await t.tap(find.byKey(const ValueKey('calendar-disconnect')));
    await t.pumpAndSettle();
    expect(find.text('Disconnect Google Calendar?'), findsOneWidget);
    expect(
      find.textContaining('Your coming lessons leave Google Calendar'),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('calendar-disconnect-sure')));
    await t.pumpAndSettle();

    expect(app.requestsTo('DELETE', '/api/v1/coach/calendar'), hasLength(1));
    expect(find.byKey(const ValueKey('calendar-connect')), findsOneWidget);
    expect(find.byKey(const ValueKey('lessons-left')), findsNothing);
  });

  testPhone('disconnected with lessons still in Google Calendar, the coach is '
      'told', (t) async {
    const said = 'Your lessons may still be in it. Delete the calendar.';
    final after = _calendar(connected: false)
      ..['notice'] = said
      ..['lessons_left'] = true;
    await _open(t, _app(_calendar(), after: after));
    await t.tap(find.byKey(const ValueKey('calendar-disconnect')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('calendar-disconnect-sure')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('lessons-left')), findsOneWidget);
    expect(find.text(said), findsOneWidget);
  });

  testPhone('when Google stopped HiCoach\'s access, the coach is asked to '
      'connect again', (t) async {
    final app = _app(_calendar(accessLost: true));
    await _open(t, app);
    expect(find.byKey(const ValueKey('calendar-access-lost')), findsOneWidget);
    expect(find.text('Connect again'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-$_main')), findsNothing);

    await t.tap(find.byKey(const ValueKey('calendar-disconnect')));
    await t.pumpAndSettle();
    expect(
      find.textContaining('lessons already in this Google Calendar stay there'),
      findsOneWidget,
    );
    await t.tap(find.text('Keep it'));
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', '/api/v1/coach/calendar'), isEmpty);
  });

  testPhone('a change that is refused shows why on the screen', (t) async {
    await _open(t, _app(_calendar(), changeRefused: true));
    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    expect(find.text('test message for refused'), findsOneWidget);
  });

  testPhone('once lessons are written, the screen says where they go and '
      'how to show them on an iPhone', (t) async {
    final sharing = _OpenedLinks();
    final app = _app(_calendar(), sharing: sharing);
    await _open(t, app);

    expect(
      find.text(
        'Your lessons and group classes go into a calendar called HiCoach in '
        'your Google Calendar. Move or cancel them here in HiCoach: a lesson '
        'deleted or moved there is put back.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        "Using Apple's Calendar app on an iPhone? Switch the HiCoach calendar "
        "on once, on Google's page.",
      ),
      findsOneWidget,
    );
    await t.ensureVisible(find.byKey(const ValueKey('calendar-apple')));
    await t.tap(find.byKey(const ValueKey('calendar-apple')));
    await t.pumpAndSettle();
    expect(sharing.opened.single, appleSync);
  });

  group('leaving before the answer', () {
    testPhone('a calendar ticked but refused is told', (t) async {
      final app = _app(_calendar(), changeRefused: true);
      await _open(t, app);
      await answeredAfter(
        t,
        app,
        find.byType(Checkbox).first,
        () => goTo(t, app, Routes.home),
      );
      expect(find.text('test message for refused'), findsOneWidget);
    });

    testPhone('Disconnect refused is told', (t) async {
      final app = _app(_calendar(), changeRefused: true);
      await _open(t, app);
      await t.tap(find.byKey(const ValueKey('calendar-disconnect')));
      await t.pumpAndSettle();
      await answeredAfter(
        t,
        app,
        find.byKey(const ValueKey('calendar-disconnect-sure')),
        () => goTo(t, app, Routes.home),
      );
      expect(find.text('test message for refused'), findsOneWidget);
    });

    testPhone("Google's page doesn't open over another page", (t) async {
      final opened = <Uri>[];
      final app = _app(_calendar(connected: false), opened: opened);
      await _open(t, app);
      await answeredAfter(
        t,
        app,
        find.byKey(const ValueKey('calendar-connect')),
        () => goTo(t, app, Routes.home),
      );
      expect(opened, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
