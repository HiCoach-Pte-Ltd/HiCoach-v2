import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/calendar/apple_calendar_widgets.dart'
    show openAppSettingsProvider;
import 'package:hi_coach/core/calendar/phone_calendar.dart';
import 'package:hi_coach/core/calendar/phone_calendar_sync.dart';
import 'package:hi_coach/features/calendar/calendar_controller.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppLifecycleState,
        ButtonStyleButton,
        Checkbox,
        CircularProgressIndicator,
        Scrollable,
        Size,
        ValueKey;

import '../../support/can_press.dart';
import '../../support/fake_api.dart';
import '../../support/fake_phone_calendar.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';

// Apple Calendar on the coach's calendar screen (slice 9, piece 5; spec,
// "Slice 9's choices"). The iPhone's calendars are FakePhoneCalendar and the
// server a fake that keeps whether Google Calendar is connected and Apple
// Calendar on: EventKit and the network are never reached.

/// Sat 12 Dec 2026, 9:00 am in Singapore.
final _now = DateTime.utc(2026, 12, 12, 1);

DateTime _sg(int day, int hour) => DateTime.utc(2026, 12, day, hour - 8);

const _phoneId = 'phone-id-of-this-iphone';

const _busyLine =
    'Busy times last sent from your iPhone on Sat 12 Dec, 9:00 am.';

/// The sheet before Apple Calendar leaves the other iPhone.
const _useHere = {
  'title': 'Use this iPhone instead?',
  'line':
      'Using this iPhone turns Apple Calendar off on your other iPhone, and '
      'the HiCoach calendar leaves it.',
  'confirm_label': 'Use this iPhone',
  'keep_label': 'Keep the other iPhone',
};

/// The test server: Google Calendar connected when [google] (connectable
/// when [googleOn]); Apple Calendar on for this sign-in when [here], for
/// another iPhone of the login when [elsewhere].
class _Server {
  _Server({
    this.google = false,
    this.googleOn = true,
    this.here = false,
    this.elsewhere = false,
  });

  bool google;
  bool googleOn;
  bool here;
  bool elsewhere;

  /// What turning it on in place of Google Calendar says, when lessons are left
  /// there.
  String? notice;

  /// `GET /api/v1/coach/calendar` fails while this is set.
  bool fails = false;

  Map<String, dynamic> page() {
    final json = readExample('coach_calendar')! as Map<String, dynamic>;
    final apple = json['apple'] as Map<String, dynamic>;
    final on = here || elsewhere;
    return {
      ...json,
      'available': googleOn,
      'connected': google,
      'google_account': google ? json['google_account'] : null,
      'calendars': google ? json['calendars'] : <Object?>[],
      'calendar_label': google
          ? 'Google Calendar connected'
          : on
          ? 'Apple Calendar connected'
          : null,
      'apple': {
        ...apple,
        'on': on,
        'on_this_iphone': here,
        'busy_read_at': on ? _now.toIso8601String() : null,
        'busy_line': on ? _busyLine : null,
        'other_iphone': elsewhere && !here
            ? {
                'line': 'Apple Calendar is on, on another iPhone.',
                'button': 'Use this iPhone',
                'replace': _useHere,
              }
            : null,
      },
    };
  }

  /// The signed-in login's id.
  String login = 'u1';

  /// While set, `POST /api/v1/calendar/phone/sync` waits for it (a run in
  /// flight), then answers [syncAnswer].
  Completer<void>? syncHold;
  Map<String, dynamic>? syncAnswer;

  Future<ResponseBody> reply(RequestOptions o) async {
    switch ((o.method, o.path)) {
      case (_, '/api/v1/me'):
        return jsonReply(200, {
          'user': {...userJson(), 'id': login},
        });
      case ('GET', '/api/v1/coach/home'):
        return jsonReply(200, readExample('coach_home'));
      case ('GET', '/api/v1/coach/requests'):
        return jsonReply(200, {'requests': <Object?>[]});
      case ('GET', '/api/v1/coach/settings'):
        return jsonReply(200, readExample('coach_settings'));
      case ('GET', '/api/v1/coach/calendar'):
        if (fails) return errorReply(500, 'server_error');
        return jsonReply(200, page());
      case ('POST', '/api/v1/coach/calendar/connect'):
        return jsonReply(200, {
          'url': 'https://accounts.google.com/o/oauth2/v2/auth?state=s',
        });
      case ('PUT', '/api/v1/calendar/phone'):
        final body = o.data as Map<String, dynamic>;
        if ((google || elsewhere) && body['replace'] != true) {
          return errorReply(409, 'calendar_other_on');
        }
        google = false;
        elsewhere = false;
        here = true;
        return jsonReply(200, {
          'phone_calendar': {'busy_read_at': null},
          'notice': notice,
        });
      case ('DELETE', '/api/v1/calendar/phone'):
        if (!here && !elsewhere) return errorReply(404, 'not_found');
        here = elsewhere = false;
        return ResponseBody.fromString('', 204);
      case ('GET', '/api/v1/student/calendar'):
        final screen = readExample('student_calendar')! as Map<String, dynamic>;
        return jsonReply(200, {
          ...screen,
          'apple': {
            ...screen['apple'] as Map<String, dynamic>,
            'on': here || elsewhere,
            'on_this_iphone': here,
          },
        });
      case ('PUT', '/api/v1/calendar/phone/busy'):
        if (!here) return errorReply(404, 'not_found');
        return jsonReply(200, {
          'phone_calendar': {'busy_read_at': _now.toIso8601String()},
        });
      case ('POST', '/api/v1/calendar/phone/sync'):
        final hold = syncHold;
        if (hold != null) {
          // Answered as the server saw it when the request came in.
          syncHold = null;
          await hold.future;
          return jsonReply(200, syncAnswer);
        }
        if (!here) return errorReply(404, 'not_found');
        return jsonReply(200, {
          'make_calendar': false,
          'put': <Object?>[],
          'remove': <Object?>[],
        });
      default:
        return errorReply(404, 'not_found');
    }
  }
}

/// This iPhone: its calendars, with a Home (default) and a Work calendar and
/// one busy hour in each; what it keeps (the phone's id, whether Apple
/// Calendar is on, the ticks); and how often its Settings page was opened.
class _Phone {
  _Phone({FakePhoneCalendar? calendar, String? ticks, bool on = false})
    : calendar =
          calendar ??
          FakePhoneCalendar(
            calendars: _calendars,
            events: _events,
            hicoach: {},
          ) {
    ids.write(_phoneId);
    if (ticks != null) this.ticks.write(ticks);
    if (on) memo.write(appleCalendarOn);
  }

  final FakePhoneCalendar calendar;
  final ids = InMemoryTokenStore();
  final memo = InMemoryTokenStore();
  int settingsOpened = 0;

  /// The ticks kept for each login, by its id.
  final ticksByLogin = <String, TokenStore>{};
  TokenStore ticksOf(String login) =>
      ticksByLogin.putIfAbsent(login, InMemoryTokenStore.new);

  /// The ticks of the signed-in coach of [_Server] ('u1' unless changed).
  TokenStore get ticks => ticksOf('u1');
}

const _calendars = [
  PhoneCalendarInfo(id: 'home', title: 'Home', isDefault: true),
  PhoneCalendarInfo(id: 'work', title: 'Work'),
];

final _events = [
  PhoneEvent(calendarId: 'home', startsAt: _sg(14, 9), endsAt: _sg(14, 10)),
  PhoneEvent(calendarId: 'work', startsAt: _sg(15, 9), endsAt: _sg(15, 10)),
];

/// A signed-in coach. Without [phone] the app runs as the browser build
/// ([web]) or an Android phone, whose calendars are never reached.
TestApp _app(
  _Server server, {
  _Phone? phone,
  bool web = false,
  List<Uri>? opened,
}) => TestApp(
  token: 'tok',
  now: _now,
  web: web,
  android: phone == null && !web,
  reply: server.reply,
  overrides: [
    if (phone != null) ...[
      phoneCalendarProvider.overrideWithValue(phone.calendar),
      openAppSettingsProvider.overrideWithValue(() async {
        phone.settingsOpened++;
        return true;
      }),
    ],
    phoneIdStoreProvider.overrideWithValue(phone?.ids ?? InMemoryTokenStore()),
    appleCalendarMemoProvider.overrideWithValue(
      phone?.memo ?? InMemoryTokenStore(),
    ),
    appleCalendarTicksProvider.overrideWithValue(
      (login) => phone?.ticksOf(login) ?? InMemoryTokenStore(),
    ),
    openGoogleProvider.overrideWithValue((uri) async {
      opened?.add(uri);
      return true;
    }),
  ],
);

Future<void> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).go(Routes.settingsCalendar);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(ValueKey(key)));
  await t.tap(find.byKey(ValueKey(key)));
  await t.pumpAndSettle();
}

List<Map<String, dynamic>> _sent(TestApp app, String method, String path) => [
  for (final r in app.requestsTo(method, path)) r.data as Map<String, dynamic>,
];

List<Map<String, dynamic>> _turnOns(TestApp app) =>
    _sent(app, 'PUT', '/api/v1/calendar/phone');

/// The busy times sent last, as Singapore hours ("14 9" for Mon 14 Dec at
/// 9:00 am).
List<String> _lastBusy(TestApp app) => [
  for (final s
      in _sent(app, 'PUT', '/api/v1/calendar/phone/busy').last['spans'] as List)
    () {
      final at = DateTime.parse((s as Map)['starts_at'] as String)
          .add(const Duration(hours: 8));
      return '${at.day} ${at.hour}';
    }(),
];

Finder _text(String text) => find.text(text);

/// A kept list that counts its writes, or fails them.
class _CountingStore extends InMemoryTokenStore {
  _CountingStore({this.failWrites = false});

  final bool failWrites;
  int writes = 0;

  @override
  Future<void> write(String token) {
    writes++;
    if (failWrites) return Future.error(StateError('Keychain refused'));
    return super.write(token);
  }
}

/// Whether the tick of the phone's calendar [id] is on.
bool? _ticked(WidgetTester t, String id) => t
    .widget<Checkbox>(
      find.descendant(
        of: find.byKey(ValueKey('apple-calendar-$id')),
        matching: find.byType(Checkbox),
      ),
    )
    .value;

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

void main() {
  final apple = (readExample('coach_calendar')! as Map)['apple'] as Map;
  final useLabel = apple['use_label'] as String;
  final permission = apple['permission'] as Map;
  final turnOff = apple['turn_off'] as Map;
  final replaceGoogle = apple['replace_google'] as Map;
  final replaceApple = apple['replace_apple'] as Map;

  group('on an iPhone', () {
    testPhone('Settings shows the Calendar row while Google Calendar is off '
        'on the server, with the connected calendar as its line', (t) async {
      final server = _Server(googleOn: false, here: true);
      final app = _app(server, phone: _Phone(on: true));
      await app.pump(t);
      await t.tap(find.byKey(const ValueKey('home-profile')));
      await t.pumpAndSettle();

      expect(_text('Calendar'), findsOneWidget);
      expect(_text('Apple Calendar connected'), findsOneWidget);
      expect(_text('Google Calendar'), findsNothing);
      await _tap(t, 'settings-calendar');
      expect(_text(apple['title'] as String), findsOneWidget);
    });

    testPhone('off: Apple Calendar alone while Google Calendar is off on the '
        'server, with Use Apple Calendar', (t) async {
      final app = _app(_Server(googleOn: false), phone: _Phone());
      await _open(t, app);

      expect(_text('Calendar'), findsOneWidget);
      expect(_text(apple['line'] as String), findsOneWidget);
      expect(_text(apple['changes_line'] as String), findsOneWidget);
      expect(_text(useLabel), findsOneWidget);
      expect(_text('Connect Google Calendar'), findsNothing);
      expect(
        _text('Google Calendar can\'t be connected here yet.'),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('apple-turn-off')), findsNothing);
    });

    testPhone('Google Calendar on the server: its part, then Apple\'s', (
      t,
    ) async {
      final app = _app(_Server(), phone: _Phone());
      await _open(t, app);
      expect(_text('Connect Google Calendar'), findsOneWidget);
      expect(_text(useLabel), findsOneWidget);
    });

    testPhone(
      'Use Apple Calendar asks iOS once, turns it on for this phone and '
      'sends the busy times at once',
      (t) async {
        final phone = _Phone(
          calendar: FakePhoneCalendar(
            allows: CalendarAccess.notAsked,
            calendars: _calendars,
            events: _events,
          ),
        );
        final app = _app(_Server(), phone: phone);
        await _open(t, app);
        await _tap(t, 'apple-use');

        expect(phone.calendar.calls.where((c) => c == 'ask'), hasLength(1));
        expect(_turnOns(app), [
          {'phone_id': _phoneId, 'replace': false},
        ]);
        // The default calendar only, to start.
        expect(_lastBusy(app), ['14 9']);
        expect(
          app.requestsTo('POST', '/api/v1/calendar/phone/sync'),
          isNotEmpty,
        );
        // On here: when busy times were sent, the ticks and Turn off.
        expect(_text(_busyLine), findsOneWidget);
        expect(
          find.byKey(const ValueKey('apple-calendar-home')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('apple-turn-off')), findsOneWidget);
        expect(find.byKey(const ValueKey('apple-use')), findsNothing);
      },
    );

    testPhone('while iOS asks, the button waits and nothing is turned on', (
      t,
    ) async {
      final calendar = FakePhoneCalendar(allows: CalendarAccess.notAsked)
        ..askHold = Completer<void>();
      final app = _app(_Server(), phone: _Phone(calendar: calendar));
      await _open(t, app);
      await t.ensureVisible(find.byKey(const ValueKey('apple-use')));
      await t.tap(find.byKey(const ValueKey('apple-use')));
      await t.pump();

      expect(find.byKey(const ValueKey('apple-asking')), findsOneWidget);
      final button = t.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('apple-use')),
      );
      expect(button.onPressed, isNull);
      expect(_turnOns(app), isEmpty);

      calendar.askHold!.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('apple-asking')), findsNothing);
      expect(_turnOns(app), hasLength(1));
    });

    testPhone('refused: the sentence and Open Settings, which opens the app\'s '
        'settings; nothing is turned on', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(
          allows: CalendarAccess.notAsked,
          answerWhenAsked: CalendarAccess.refused,
        ),
      );
      final app = _app(_Server(), phone: phone);
      await _open(t, app);
      await _tap(t, 'apple-use');

      expect(_text(permission['refused_line'] as String), findsOneWidget);
      expect(find.byKey(const ValueKey('apple-use')), findsNothing);
      expect(_turnOns(app), isEmpty);
      await _tap(t, 'apple-settings');
      expect(_text(permission['settings_label'] as String), findsOneWidget);
      expect(phone.settingsOpened, 1);
    });

    testPhone('refused before: the sentence shows at once, and coming back '
        'from Settings with full access offers Use Apple Calendar', (t) async {
      final calendar = FakePhoneCalendar(allows: CalendarAccess.refused);
      final app = _app(_Server(), phone: _Phone(calendar: calendar));
      await _open(t, app);
      expect(_text(permission['refused_line'] as String), findsOneWidget);

      calendar.allows = CalendarAccess.full;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(_text(permission['refused_line'] as String), findsNothing);
      expect(find.byKey(const ValueKey('apple-use')), findsOneWidget);
    });

    testPhone('"Add events only": its sentence, and nothing is turned on', (
      t,
    ) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(
          allows: CalendarAccess.notAsked,
          answerWhenAsked: CalendarAccess.addOnly,
        ),
      );
      final app = _app(_Server(), phone: phone);
      await _open(t, app);
      await _tap(t, 'apple-use');
      expect(_text(permission['add_only_line'] as String), findsOneWidget);
      expect(find.byKey(const ValueKey('apple-settings')), findsOneWidget);
      expect(_turnOns(app), isEmpty);
    });

    testPhone('on another iPhone: its line, and Use this iPhone turns it on '
        'here in its place', (t) async {
      final app = _app(_Server(elsewhere: true), phone: _Phone());
      await _open(t, app);
      expect(_text('Apple Calendar is on, on another iPhone.'), findsOneWidget);
      expect(find.byKey(const ValueKey('apple-use')), findsNothing);

      // This phone can't look into the other one's HiCoach calendar.
      await _tap(t, 'apple-use-here');
      expect(
        _text('${_useHere['line']} ${apple['own_events_line']}'),
        findsOneWidget,
      );
      await _tap(t, 'calendar-sheet-keep');
      expect(_turnOns(app), isEmpty);

      await _tap(t, 'apple-use-here');
      await _tap(t, 'calendar-sheet-confirm');
      expect(_turnOns(app), [
        {'phone_id': _phoneId, 'replace': true},
      ]);
      expect(find.byKey(const ValueKey('apple-turn-off')), findsOneWidget);
    });

    testPhone('with Google Calendar connected, Use Apple Calendar asks first; '
        'Keep changes nothing, Use replaces it', (t) async {
      final server = _Server(google: true);
      final app = _app(server, phone: _Phone());
      await _open(t, app);
      await _tap(t, 'apple-use');
      expect(_text(replaceGoogle['title'] as String), findsOneWidget);
      expect(_text(replaceGoogle['line'] as String), findsOneWidget);
      await _tap(t, 'calendar-sheet-keep');
      expect(_turnOns(app), isEmpty);
      expect(server.google, isTrue);

      await _tap(t, 'apple-use');
      await _tap(t, 'calendar-sheet-confirm');
      expect(_turnOns(app), [
        {'phone_id': _phoneId, 'replace': true},
      ]);
      expect(server.google, isFalse);
      expect(_text('Connect Google Calendar'), findsOneWidget);
      expect(find.byKey(const ValueKey('apple-turn-off')), findsOneWidget);
    });

    testPhone('with Apple Calendar on, connecting Google Calendar asks first', (
      t,
    ) async {
      final opened = <Uri>[];
      final app = _app(
        _Server(here: true),
        phone: _Phone(on: true),
        opened: opened,
      );
      await _open(t, app);
      await _tap(t, 'calendar-connect');
      expect(_text(replaceApple['title'] as String), findsOneWidget);
      expect(_text(replaceApple['line'] as String), findsOneWidget);
      await _tap(t, 'calendar-sheet-keep');
      expect(app.requestsTo('POST', '/api/v1/coach/calendar/connect'), isEmpty);

      await _tap(t, 'calendar-connect');
      await _tap(t, 'calendar-sheet-confirm');
      expect(
        app.requestsTo('POST', '/api/v1/coach/calendar/connect'),
        hasLength(1),
      );
      expect(opened.single.host, 'accounts.google.com');
    });

    testPhone('Turn off asks first; then it is off here, the HiCoach calendar '
        'leaves the phone, and the screen says so', (t) async {
      final phone = _Phone(on: true);
      final app = _app(_Server(here: true), phone: phone);
      await _open(t, app);
      await _tap(t, 'apple-turn-off');
      expect(_text(turnOff['title'] as String), findsOneWidget);
      expect(_text(turnOff['line'] as String), findsOneWidget);
      await _tap(t, 'calendar-sheet-keep');
      expect(app.requestsTo('DELETE', '/api/v1/calendar/phone'), isEmpty);

      await _tap(t, 'apple-turn-off');
      await _tap(t, 'calendar-sheet-confirm');
      expect(app.requestsTo('DELETE', '/api/v1/calendar/phone'), hasLength(1));
      expect(phone.calendar.hicoach, isNull);
      expect(await phone.memo.read(), isNull);
      expect(_text(turnOff['done_line'] as String), findsOneWidget);
      expect(find.byKey(const ValueKey('apple-use')), findsOneWidget);
    });

    for (final (own, says) in [(true, true), (null, true), (false, false)]) {
      testPhone('Turn off ${says ? 'says' : "doesn't say"} the person\'s own '
          'events go, when the phone answers $own', (t) async {
        final phone = _Phone(on: true)..calendar.ownEvents = own;
        await _open(t, _app(_Server(here: true), phone: phone));
        await _tap(t, 'apple-turn-off');
        expect(
          find.textContaining(apple['own_events_line'] as String),
          says ? findsOneWidget : findsNothing,
        );
      });
    }

    testPhone('Google Calendar replaced while its lessons stay there: the '
        'screen says so', (t) async {
      final server = _Server(google: true)
        ..notice = 'Lessons may still be in Google Calendar.';
      await _open(t, _app(server, phone: _Phone()));
      await _tap(t, 'apple-use');
      await _tap(t, 'calendar-sheet-confirm');
      expect(find.byKey(const ValueKey('lessons-left')), findsOneWidget);
      expect(_text(server.notice!), findsOneWidget);
    });

    testPhone(
      'the ticks: the default calendar to start, never HiCoach\'s; a '
      'tick is kept on the phone, never sent, and its busy times go at once',
      (t) async {
        final phone = _Phone(on: true);
        final app = _app(_Server(here: true), phone: phone);
        await _open(t, app);
        final handle = t.ensureSemantics();

        expect(
          t.getSemantics(find.byKey(const ValueKey('apple-calendar-home'))),
          isSemantics(
            label: 'Home',
            isChecked: true,
            hasCheckedState: true,
            hasTapAction: true,
          ),
        );
        expect(
          find.byKey(const ValueKey('apple-calendar-hicoach')),
          findsNothing,
        );
        expect(_lastBusy(app), ['14 9']);

        await _tap(t, 'apple-calendar-work');
        expect(jsonDecode((await phone.ticks.read())!), ['home', 'work']);
        expect(_lastBusy(app), ['14 9', '15 9']);
        expect(phone.calendar.busyAskedFor, {'home', 'work'});
        for (final r in app.adapter.requests) {
          expect('${r.data}', isNot(contains('work')), reason: r.path);
        }
        handle.dispose();
      },
    );

    testPhone('ticks kept on the phone are what block, on the screen and in '
        'the busy times sent', (t) async {
      final phone = _Phone(on: true, ticks: '["work"]');
      final app = _app(_Server(here: true), phone: phone);
      await _open(t, app);
      expect(_ticked(t, 'home'), isFalse);
      expect(_ticked(t, 'work'), isTrue);
      expect(_lastBusy(app), ['15 9']);
      expect(phone.calendar.busyAskedFor, {'work'});
    });

    testPhone('a calendar added on the phone meanwhile can be ticked once the '
        'coach is back in the app', (t) async {
      final calendars = [..._calendars];
      final phone = _Phone(
        on: true,
        calendar: FakePhoneCalendar(
          calendars: calendars,
          events: _events,
          hicoach: {},
        ),
      );
      final app = _app(_Server(here: true), phone: phone);
      await _open(t, app);
      expect(_text('Club'), findsNothing);

      calendars.add(const PhoneCalendarInfo(id: 'club', title: 'Club'));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(_text('Club'), findsOneWidget);
    });

    testPhone('failed to load: the line and Try again, which loads it', (
      t,
    ) async {
      final server = _Server()..fails = true;
      final app = _app(server, phone: _Phone());
      await _open(t, app);
      expect(_text('Couldn\'t load your calendar.'), findsOneWidget);
      server.fails = false;
      // At once: a screen left failed is read again by itself later.
      const path = '/api/v1/coach/calendar';
      final reads = app.requestsTo('GET', path).length;
      await t.tap(find.byKey(const ValueKey('calendar-retry')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1));
      expect(app.requestsTo('GET', path), hasLength(reads + 1));
      await t.pumpAndSettle();
      expect(_text(useLabel), findsOneWidget);
    });

    testPhone('loading: a spinner until the server answers', (t) async {
      final server = _Server();
      final app = _app(server, phone: _Phone());
      final wait = Completer<void>();
      await app.pump(t);
      app.adapter.hold = wait.future;
      app.container.read(routerProvider).go(Routes.settingsCalendar);
      await t.pump();
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      wait.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(_text(useLabel), findsOneWidget);
    });

    testPhone('two quick taps on Use Apple Calendar open one sheet, ask iOS '
        'once and send one turn-on', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(
          allows: CalendarAccess.notAsked,
          calendars: _calendars,
          events: _events,
        ),
      );
      final app = _app(_Server(google: true), phone: phone);
      await _open(t, app);
      await t.ensureVisible(find.byKey(const ValueKey('apple-use')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('apple-use')));
      await t.tap(find.byKey(const ValueKey('apple-use')), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(_text(replaceGoogle['title'] as String), findsOneWidget);

      await _tap(t, 'calendar-sheet-confirm');
      expect(_text(replaceGoogle['title'] as String), findsNothing);
      expect(phone.calendar.calls.where((c) => c == 'ask'), hasLength(1));
      expect(_turnOns(app), hasLength(1));
    });

    for (final (what, key) in [
      ('a calendar is ticked', 'apple-calendar-work'),
      ('it is turned off', 'apple-turn-off'),
    ]) {
      testPhone('while $what nothing on it can be pressed', (t) async {
        final app = _app(_Server(here: true), phone: _Phone(on: true));
        await _open(t, app);
        const parts = ['apple-calendar-work', 'apple-turn-off'];
        for (final part in parts) {
          expect(canPress(t, find.byKey(ValueKey(part))), isTrue);
        }
        if (key == 'apple-turn-off') await _tap(t, key);
        final answer = slow(app);
        await t.tap(
          find.byKey(
            ValueKey(key == 'apple-turn-off' ? 'calendar-sheet-confirm' : key),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (final part in parts) {
          expect(canPress(t, find.byKey(ValueKey(part))), isFalse);
        }
        answer();
        await t.pumpAndSettle();
      });
    }

    testPhone('two quick taps on a calendar tick it once', (t) async {
      final phone = _Phone(on: true);
      final ticks = _CountingStore();
      phone.ticksByLogin['u1'] = ticks;
      final app = _app(_Server(here: true), phone: phone);
      await _open(t, app);
      await t.ensureVisible(find.byKey(const ValueKey('apple-calendar-work')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('apple-calendar-work')));
      await t.tap(
        find.byKey(const ValueKey('apple-calendar-work')),
        warnIfMissed: false,
      );
      await t.pumpAndSettle();
      expect(ticks.writes, 1);
      expect(_ticked(t, 'work'), isTrue);
    });

    testPhone('a tick the phone can\'t keep: the failed line with Try again, '
        'and the screen read again from the server', (t) async {
      final phone = _Phone(on: true);
      phone.ticksByLogin['u1'] = _CountingStore(failWrites: true);
      final app = _app(_Server(here: true), phone: phone);
      await _open(t, app);
      final reads = app.requestsTo('GET', '/api/v1/coach/calendar').length;
      await _tap(t, 'apple-calendar-work');

      expect(_text('Couldn\'t load your calendar.'), findsOneWidget);
      expect(
        app.requestsTo('GET', '/api/v1/coach/calendar').length,
        greaterThan(reads),
      );
      await _tap(t, 'calendar-retry');
      expect(_text('Couldn\'t load your calendar.'), findsNothing);
      expect(find.byKey(const ValueKey('apple-turn-off')), findsOneWidget);
    });

    testPhone('Turn off waits for a run still going, so the run can\'t make '
        'the HiCoach calendar again after it is taken away', (t) async {
      final phone = _Phone(on: true);
      final server = _Server(here: true);
      final app = _app(server, phone: phone);
      await _open(t, app);
      final hold = Completer<void>();
      server
        ..syncAnswer = {
          'make_calendar': true,
          'put': [
            {
              'key': 'k1',
              'title': '[HiCoach] Tennis Lesson with Chloe',
              'location': 'Farrer Park Tennis Centre',
              'notes': 'See the lesson in HiCoach',
              'starts_at': _sg(15, 9).toIso8601String(),
              'ends_at': _sg(15, 10).toIso8601String(),
            },
          ],
          'remove': <Object?>[],
        }
        ..syncHold = hold;
      final syncs = app.requestsTo('POST', '/api/v1/calendar/phone/sync');
      final before = syncs.length;
      unawaited(app.container.read(phoneCalendarSyncProvider).run());
      await t.pumpAndSettle();
      // The run's sync is on its way.
      expect(
        app.requestsTo('POST', '/api/v1/calendar/phone/sync').length,
        before + 1,
      );

      await _tap(t, 'apple-turn-off');
      await _tap(t, 'calendar-sheet-confirm');
      expect(app.requestsTo('DELETE', '/api/v1/calendar/phone'), hasLength(1));
      hold.complete();
      await t.pumpAndSettle();

      expect(phone.calendar.hicoach, isNull);
      expect(_text(turnOff['done_line'] as String), findsOneWidget);
    });

    testPhone('another login on the same iPhone starts from the default '
        'calendar', (t) async {
      final phone = _Phone(on: true, ticks: '["work"]');
      final app = _app(_Server(here: true)..login = 'u2', phone: phone);
      await _open(t, app);
      expect(_ticked(t, 'home'), isTrue);
      expect(_ticked(t, 'work'), isFalse);
      expect(_lastBusy(app), ['14 9']);
    });

    testPhone('Turn off clears the ticks', (t) async {
      final phone = _Phone(on: true, ticks: '["work"]');
      final app = _app(_Server(here: true), phone: phone);
      await _open(t, app);
      await _tap(t, 'apple-turn-off');
      await _tap(t, 'calendar-sheet-confirm');
      expect(await phone.ticks.read(), isNull);
    });

    for (final (what, kept) in [
      ('calendars no longer on the phone', '["gone"]'),
      ('a kept list that isn\'t one', 'not json'),
      ('a kept list of the wrong shape', '{"home": true}'),
    ]) {
      testPhone('$what: the default calendar blocks', (t) async {
        final phone = _Phone(on: true, ticks: kept);
        final app = _app(_Server(here: true), phone: phone);
        await _open(t, app);
        expect(_ticked(t, 'home'), isTrue);
        expect(_ticked(t, 'work'), isFalse);
        expect(_lastBusy(app), ['14 9']);
      });
    }

    testPhone('everything unticked: nothing blocks', (t) async {
      final phone = _Phone(on: true, ticks: '[]');
      final app = _app(_Server(here: true), phone: phone);
      await _open(t, app);
      expect(_ticked(t, 'home'), isFalse);
      expect(_ticked(t, 'work'), isFalse);
      expect(_lastBusy(app), isEmpty);
    });

    testPhone('at twice the text size it fits, with 48px tap targets and '
        'labelled controls, on here and in the sheet', (t) async {
      final handle = t.ensureSemantics();
      final app = _app(_Server(here: true), phone: _Phone(on: true));
      await _open(t, app);
      await t.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));

      // Down to the ticks and Turn off.
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('apple-turn-off')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('apple-calendar-work')), findsOneWidget);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));

      await _tap(t, 'apple-turn-off');
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));
      expect(t.takeException(), isNull);
      handle.dispose();
    });
  });

  for (final (where, web) in [('the browser', true), ('Android', false)]) {
    group('in $where', () {
      testPhone('the screen has no Apple part, even with it on another '
          'iPhone', (t) async {
        final app = _app(_Server(elsewhere: true), web: web);
        await _open(t, app);
        expect(_text('Google Calendar'), findsOneWidget);
        expect(_text('Connect Google Calendar'), findsOneWidget);
        expect(_text(apple['title'] as String), findsNothing);
        expect(_text(useLabel), findsNothing);
        expect(_text('Apple Calendar is on, on another iPhone.'), findsNothing);
      });

      testPhone('Settings has the Google Calendar row as before, and none '
          'while Google Calendar is off', (t) async {
        final app = _app(_Server(here: true), web: web);
        await app.pump(t);
        await t.tap(find.byKey(const ValueKey('home-profile')));
        await t.pumpAndSettle();
        expect(_text('Google Calendar'), findsOneWidget);
        expect(_text('Busy times block lesson times'), findsOneWidget);
      });

      testPhone('no Settings row while Google Calendar is off on the server', (
        t,
      ) async {
        final app = _app(_Server(googleOn: false, here: true), web: web);
        await app.pump(t);
        await t.tap(find.byKey(const ValueKey('home-profile')));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('settings-calendar')), findsNothing);
      });
    });
  }

  group('leaving before the answer', () {
    testPhone('Apple Calendar allowed is turned on', (t) async {
      final server = _Server();
      final phone = _Phone(
        calendar: FakePhoneCalendar(
          allows: CalendarAccess.notAsked,
          calendars: _calendars,
          events: _events,
        ),
      );
      final app = _app(server, phone: phone);
      await _open(t, app);
      final asked = phone.calendar.askHold = Completer<void>();
      await t.tap(find.byKey(const ValueKey('apple-use')));
      await t.pump();
      await goTo(t, app, Routes.home);
      asked.complete();
      await t.pumpAndSettle();
      expect(_turnOns(app), hasLength(1));
      expect(server.here, isTrue);
      expect(t.takeException(), isNull);
    });

    testPhone('Apple Calendar not turned on is told', (t) async {
      // On another iPhone since the page was read.
      final server = _Server();
      final app = _app(server, phone: _Phone());
      await _open(t, app);
      server.elsewhere = true;
      await answeredAfter(
        t,
        app,
        find.byKey(const ValueKey('apple-use')),
        () => goTo(t, app, Routes.home),
      );
      expect(find.text('test message for calendar_other_on'), findsOneWidget);
    });

    testPhone('Apple Calendar turned off is told', (t) async {
      final server = _Server(here: true);
      final app = _app(server, phone: _Phone(on: true));
      await _open(t, app);
      await _tap(t, 'apple-turn-off');
      await answeredAfter(
        t,
        app,
        find.byKey(const ValueKey('calendar-sheet-confirm')),
        () => goTo(t, app, Routes.home),
      );
      expect(server.here, isFalse);
      expect(find.text(turnOff['done_line'] as String), findsOneWidget);
    });
  });
}
