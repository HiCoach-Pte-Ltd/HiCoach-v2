import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/calendar/apple_calendar_widgets.dart'
    show openAppSettingsProvider;
import 'package:hi_coach/core/calendar/phone_calendar.dart';
import 'package:hi_coach/core/calendar/phone_calendar_sync.dart';
import 'package:hi_coach/features/calendar/calendar_controller.dart'
    show openGoogleProvider;
import 'package:material_ui/material_ui.dart'
    show
        AppLifecycleState,
        ButtonStyleButton,
        Scrollable,
        Semantics,
        Size,
        ValueKey;

import '../../support/fake_api.dart';
import '../../support/fake_phone_calendar.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';

// Apple Calendar on the student's calendar screen (slice 9, piece 6; spec,
// "Slice 9's choices"). The iPhone's calendars are FakePhoneCalendar and the
// server a fake that keeps whether Google Calendar is connected and Apple
// Calendar on, on the API's example answers: EventKit and the network are
// never reached. Lisa is the login 'u2'; 'u1' is a coach who used the same
// iPhone before her.

/// Sat 12 Dec 2026, 9:00 am in Singapore.
final _now = DateTime.utc(2026, 12, 12, 1);

DateTime _sg(int day, int hour) => DateTime.utc(2026, 12, day, hour - 8);

const _phoneId = 'phone-id-of-this-iphone';

const _busyLine =
    'Busy times last sent from your iPhone on Sat 12 Dec, 9:00 am.';

const _path = '/api/v1/student/calendar';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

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

  /// Google stopped HiCoach's access to the Google Calendar connected.
  bool lost = false;

  /// `GET /api/v1/student/calendar` fails while this is set.
  bool fails = false;

  bool get _on => here || elsewhere;

  Map<String, dynamic> screen() {
    final base = google && !lost
        ? _example('calendar')
        : googleOn
        ? _example('calendar_disconnected')['screen'] as Map<String, dynamic>
        : _example('calendar_off');
    final apple = base['apple'] as Map<String, dynamic>;
    return {
      ...base,
      'available': googleOn,
      'state': google
          ? (lost ? 'access_lost' : 'connected')
          : _on
          ? 'apple'
          : 'not_connected',
      'status_line': google
          ? base['status_line']
          : _on
          ? 'Apple Calendar on'
          : 'Not connected',
      'apple': {
        ...apple,
        'on': _on,
        'on_this_iphone': here,
        'busy_read_at': _on ? _now.toIso8601String() : null,
        'busy_line': _on ? _busyLine : null,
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

  /// The Account tab, its calendar row as `Student::App::AccountScreen`
  /// writes it.
  Map<String, dynamic> account() {
    final json = _example('account');
    final label = google && lost
        ? null
        : google
        ? 'Google Calendar connected'
        : _on
        ? 'Apple Calendar connected'
        : null;
    return {
      ...json,
      'google_calendar': !googleOn && !_on && !google
          ? null
          : {
              ...json['google_calendar'] as Map<String, dynamic>,
              'state': lost
                  ? 'access_lost'
                  : google || _on
                  ? 'connected'
                  : 'not_connected',
              'line': lost
                  ? 'Access lost. Connect again'
                  : google
                  ? 'Connected to lisa.moh@gmail.example'
                  : _on
                  ? 'Apple Calendar connected'
                  : 'Not connected',
              'calendar_label': label,
            },
    };
  }

  /// While set, `POST /api/v1/calendar/phone/sync` waits for it (a run in
  /// flight), then answers [syncAnswer].
  Completer<void>? syncHold;
  Map<String, dynamic>? syncAnswer;

  Future<ResponseBody> reply(RequestOptions o) async {
    switch ((o.method, o.path)) {
      case (_, '/api/v1/me'):
        return jsonReply(200, {
          'user': {
            ...userJson(sides: ['student']),
            'id': 'u2',
          },
        });
      case ('GET', '/api/v1/student/home'):
        return jsonReply(200, _example('home'));
      case ('GET', '/api/v1/student/lessons'):
        return jsonReply(200, _example('lessons'));
      case ('GET', '/api/v1/student/account'):
        return jsonReply(200, account());
      case ('GET', _path):
        if (fails) return errorReply(500, 'server_error');
        return jsonReply(200, screen());
      case ('POST', '$_path/connect'):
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
        });
      case ('DELETE', '/api/v1/calendar/phone'):
        if (!_on) return errorReply(404, 'not_found');
        here = elsewhere = false;
        return ResponseBody.fromString('', 204);
      case ('PUT', '/api/v1/calendar/phone/busy'):
        if (!here) return errorReply(404, 'not_found');
        return jsonReply(200, {
          'phone_calendar': {'busy_read_at': _now.toIso8601String()},
        });
      case ('POST', '/api/v1/calendar/phone/sync'):
        final hold = syncHold;
        if (hold != null) {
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

const _calendars = [
  PhoneCalendarInfo(id: 'home', title: 'Home', isDefault: true),
  PhoneCalendarInfo(id: 'work', title: 'Work'),
];

final _events = [
  PhoneEvent(calendarId: 'home', startsAt: _sg(14, 9), endsAt: _sg(14, 10)),
  PhoneEvent(calendarId: 'work', startsAt: _sg(15, 9), endsAt: _sg(15, 10)),
];

/// This iPhone: a Home (default) and a Work calendar with one busy hour in
/// each; what it keeps (the phone's id, whether Apple Calendar is on, the
/// ticks of each login); and how often its Settings page was opened.
class _Phone {
  _Phone({FakePhoneCalendar? calendar, bool on = false})
    : calendar =
          calendar ??
          FakePhoneCalendar(
            calendars: _calendars,
            events: _events,
            hicoach: {},
          ) {
    ids.write(_phoneId);
    if (on) memo.write(appleCalendarOn);
  }

  final FakePhoneCalendar calendar;
  final ids = InMemoryTokenStore();
  final memo = InMemoryTokenStore();
  int settingsOpened = 0;

  final ticksByLogin = <String, InMemoryTokenStore>{};
  InMemoryTokenStore ticksOf(String login) =>
      ticksByLogin.putIfAbsent(login, InMemoryTokenStore.new);
}

/// Lisa signed in on the student side. Without [phone] the app runs as the
/// browser build ([web]) or an Android phone, whose calendars are never
/// reached.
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

GoRouter _router(TestApp app) => app.container.read(routerProvider);

Future<void> _onAccount(WidgetTester t, TestApp app) async {
  await app.pump(t);
  _router(app).go(Routes.studentAccount);
  await t.pumpAndSettle();
}

/// The calendar screen, opened over Account as its row does.
Future<void> _open(WidgetTester t, TestApp app) async {
  await _onAccount(t, app);
  _router(app).push(Routes.studentCalendar);
  await t.pumpAndSettle();
}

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

Future<void> _tap(WidgetTester t, String key) async {
  final f = find.byKey(ValueKey(key));
  await _show(t, f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder _key(String key) => find.byKey(ValueKey(key));

Finder _text(String text) => find.text(text);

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

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

void main() {
  final apple = _example('calendar_off')['apple'] as Map;
  final useLabel = apple['use_label'] as String;
  final permission = apple['permission'] as Map;
  final turnOff = apple['turn_off'] as Map;
  final replaceGoogle = apple['replace_google'] as Map;
  final replaceApple = apple['replace_apple'] as Map;
  final googleTitle = _example('calendar')['title'] as String;

  group('on an iPhone', () {
    testPhone('Account shows the Calendar row while Google Calendar is off '
        'on the server, with nothing as its line', (t) async {
      final app = _app(_Server(googleOn: false), phone: _Phone());
      await _onAccount(t, app);
      final row = _key('account-calendar');
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: _text('Calendar')),
        findsOneWidget,
      );
      expect(_text(googleTitle), findsNothing);
      await _tap(t, 'account-calendar');
      expect(_text(useLabel), findsOneWidget);
    });

    testPhone('Account\'s Calendar row, missing while the calendar screen '
        'failed to load, comes back when Account is pulled down', (t) async {
      final server = _Server(googleOn: false)..fails = true;
      final app = _app(server, phone: _Phone());
      await _onAccount(t, app);
      expect(_key('account-calendar'), findsNothing);
      server.fails = false;
      await t.fling(_key('account-children'), const Offset(0, 1200), 1500);
      await t.pumpAndSettle();
      expect(_key('account-calendar'), findsOneWidget);
    });

    testPhone('Account\'s row names the calendar connected', (t) async {
      final app = _app(
        _Server(googleOn: false, here: true),
        phone: _Phone(on: true),
      );
      await _onAccount(t, app);
      expect(
        find.descendant(
          of: _key('account-calendar'),
          matching: _text('Apple Calendar connected'),
        ),
        findsOneWidget,
      );
    });

    testPhone('off: Apple Calendar alone while Google Calendar is off on the '
        'server, with Use Apple Calendar', (t) async {
      final app = _app(_Server(googleOn: false), phone: _Phone());
      await _open(t, app);
      expect(_text('Calendar'), findsOneWidget);
      expect(_text(apple['title'] as String), findsOneWidget);
      expect(_text(apple['line'] as String), findsOneWidget);
      expect(_text(apple['changes_line'] as String), findsOneWidget);
      expect(_text(useLabel), findsOneWidget);
      expect(_text(googleTitle), findsNothing);
      expect(
        _text("Connecting Google Calendar isn't available yet"),
        findsNothing,
      );
      expect(_key('calendar-connect'), findsNothing);
      expect(_key('apple-turn-off'), findsNothing);
    });

    testPhone('Google Calendar on the server: its part, then Apple\'s', (
      t,
    ) async {
      final app = _app(_Server(), phone: _Phone());
      await _open(t, app);
      expect(_text(googleTitle), findsOneWidget);
      expect(_text('Not connected'), findsOneWidget);
      expect(_key('calendar-connect'), findsOneWidget);
      expect(_text(useLabel), findsOneWidget);
      expect(
        t.getTopLeft(_key('calendar-connect')).dy,
        lessThan(t.getTopLeft(_key('apple-use')).dy),
      );
    });

    testPhone('Use Apple Calendar asks iOS once, turns it on for this phone '
        'and sends the default calendar\'s busy times at once', (t) async {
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
      expect(_lastBusy(app), ['14 9']);
      expect(app.requestsTo('POST', '/api/v1/calendar/phone/sync'), isNotEmpty);
      // On here: the status, when busy times were sent and Turn off; no
      // ticks for a student.
      expect(_key('apple-on'), findsOneWidget);
      expect(_text('Apple Calendar on'), findsOneWidget);
      expect(_text(_busyLine), findsOneWidget);
      expect(_key('apple-turn-off'), findsOneWidget);
      expect(_key('apple-use'), findsNothing);
      expect(_key('apple-calendar-home'), findsNothing);
      expect(_text('Work'), findsNothing);
      // Google's connect box drops "Apple Calendar on" as its heading.
      expect(_text('Not connected'), findsNothing);
      expect(_key('calendar-connect'), findsOneWidget);
    });

    testPhone('while iOS asks, the button waits and nothing is turned on', (
      t,
    ) async {
      final calendar = FakePhoneCalendar(allows: CalendarAccess.notAsked)
        ..askHold = Completer<void>();
      final app = _app(_Server(), phone: _Phone(calendar: calendar));
      await _open(t, app);
      await _show(t, _key('apple-use'));
      await t.tap(_key('apple-use'));
      await t.pump();

      expect(_key('apple-asking'), findsOneWidget);
      expect(t.widget<ButtonStyleButton>(_key('apple-use')).onPressed, isNull);
      expect(_turnOns(app), isEmpty);

      calendar.askHold!.complete();
      await t.pumpAndSettle();
      expect(_key('apple-asking'), findsNothing);
      expect(_turnOns(app), hasLength(1));
    });

    testPhone('refused: the sentence and Open Settings, which opens the '
        'app\'s settings; nothing is turned on', (t) async {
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
      expect(_key('apple-use'), findsNothing);
      expect(_turnOns(app), isEmpty);
      await _tap(t, 'apple-settings');
      expect(_text(permission['settings_label'] as String), findsOneWidget);
      expect(phone.settingsOpened, 1);
    });

    testPhone('refused before: the sentence at once, and back from Settings '
        'with full access, Use Apple Calendar', (t) async {
      final calendar = FakePhoneCalendar(allows: CalendarAccess.refused);
      final app = _app(_Server(), phone: _Phone(calendar: calendar));
      await _open(t, app);
      expect(_text(permission['refused_line'] as String), findsOneWidget);

      calendar.allows = CalendarAccess.full;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(_text(permission['refused_line'] as String), findsNothing);
      expect(_key('apple-use'), findsOneWidget);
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
      expect(_key('apple-settings'), findsOneWidget);
      expect(_turnOns(app), isEmpty);
    });

    testPhone('on another iPhone: its line, and Use this iPhone turns it on '
        'here in its place', (t) async {
      final app = _app(_Server(elsewhere: true), phone: _Phone());
      await _open(t, app);
      expect(_text('Apple Calendar is on, on another iPhone.'), findsOneWidget);
      expect(_key('apple-use'), findsNothing);
      expect(_key('apple-on'), findsNothing);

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
      expect(_key('apple-turn-off'), findsOneWidget);
    });

    testPhone('with Google Calendar connected, Use Apple Calendar asks '
        'first; Keep changes nothing, Use replaces it', (t) async {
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
      expect(_key('calendar-disconnect'), findsNothing);
      expect(_key('calendar-connect'), findsOneWidget);
      expect(_key('apple-turn-off'), findsOneWidget);
    });

    testPhone('a Google Calendar that lost its access is replaced after '
        'asking too', (t) async {
      final app = _app(_Server(google: true)..lost = true, phone: _Phone());
      await _open(t, app);
      await _tap(t, 'apple-use');
      expect(_text(replaceGoogle['title'] as String), findsOneWidget);
      await _tap(t, 'calendar-sheet-confirm');
      expect(_turnOns(app), [
        {'phone_id': _phoneId, 'replace': true},
      ]);
      expect(_key('apple-turn-off'), findsOneWidget);
    });

    testPhone('Account\'s row says so when Google Calendar lost its access', (
      t,
    ) async {
      final app = _app(_Server(google: true)..lost = true, phone: _Phone());
      await _onAccount(t, app);
      expect(
        find.descendant(
          of: _key('account-calendar'),
          matching: _text('Access lost. Connect again'),
        ),
        findsOneWidget,
      );
    });

    testPhone('turned on, Account\'s row says so on the way back', (t) async {
      final app = _app(_Server(), phone: _Phone());
      await _open(t, app);
      await _tap(t, 'apple-use');
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: _key('account-calendar'),
          matching: _text('Apple Calendar connected'),
        ),
        findsOneWidget,
      );
    });

    testPhone('with Apple Calendar on, connecting Google Calendar asks '
        'first', (t) async {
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
      expect(app.requestsTo('POST', '$_path/connect'), isEmpty);

      await _tap(t, 'calendar-connect');
      await _tap(t, 'calendar-sheet-confirm');
      expect(app.requestsTo('POST', '$_path/connect'), hasLength(1));
      expect(opened.single.host, 'accounts.google.com');
    });

    testPhone('Turn off asks first; then it is off here, the HiCoach '
        'calendar leaves the phone, and the screen says so', (t) async {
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
      expect(_key('apple-use'), findsOneWidget);
      // Google Calendar's part is still there; it was never on.
      expect(app.requestsTo('DELETE', _path), isEmpty);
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
              'title': "[HiCoach] Chloe's Tennis Lesson with Daniel",
              'location': 'Farrer Park Tennis Centre',
              'notes': 'See the lesson in HiCoach',
              'starts_at': _sg(15, 9).toIso8601String(),
              'ends_at': _sg(15, 10).toIso8601String(),
            },
          ],
          'remove': <Object?>[],
        }
        ..syncHold = hold;
      final before = app
          .requestsTo('POST', '/api/v1/calendar/phone/sync')
          .length;
      unawaited(app.container.read(phoneCalendarSyncProvider).run());
      await t.pumpAndSettle();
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

    testPhone('busy times come from the default calendar only, never from '
        'the ticks a coach kept on the same iPhone, which stay', (t) async {
      final phone = _Phone(on: true);
      await phone.ticksOf('u1').write('["work"]');
      final app = _app(_Server(here: true), phone: phone);
      await _open(t, app);
      expect(_lastBusy(app), ['14 9']);
      expect(phone.calendar.busyAskedFor, {'home'});

      await _tap(t, 'apple-turn-off');
      await _tap(t, 'calendar-sheet-confirm');
      expect(await phone.ticksOf('u1').read(), '["work"]');
      expect(await phone.ticksOf('u2').read(), isNull);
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
      await _show(t, _key('apple-use'));
      await t.tap(_key('apple-use'));
      await t.tap(_key('apple-use'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(_text(replaceGoogle['title'] as String), findsOneWidget);

      await _tap(t, 'calendar-sheet-confirm');
      expect(_text(replaceGoogle['title'] as String), findsNothing);
      expect(phone.calendar.calls.where((c) => c == 'ask'), hasLength(1));
      expect(_turnOns(app), hasLength(1));
    });

    testPhone('a refusal from the server says its words in the Apple part', (
      t,
    ) async {
      const said = 'Apple Calendar is on, on another iPhone.';
      final server = _Server();
      final app = TestApp(
        token: 'tok',
        now: _now,
        reply: (o) => o.method == 'PUT' && o.path == '/api/v1/calendar/phone'
            ? jsonReply(409, {
                'error': {'code': 'calendar_other_on', 'message': said},
              })
            : server.reply(o),
        overrides: [
          phoneCalendarProvider.overrideWithValue(
            FakePhoneCalendar(calendars: _calendars),
          ),
          phoneIdStoreProvider.overrideWithValue(InMemoryTokenStore()),
          appleCalendarMemoProvider.overrideWithValue(InMemoryTokenStore()),
          appleCalendarTicksProvider.overrideWithValue(
            (_) => InMemoryTokenStore(),
          ),
        ],
      );
      await _open(t, app);
      await _tap(t, 'apple-use');
      expect(_text(said), findsOneWidget);
      expect(_key('apple-use'), findsOneWidget);
    });

    testPhone('a change that fails reads the screen again and offers Try '
        'again', (t) async {
      final server = _Server(here: true);
      final app = _app(server, phone: _Phone(on: true));
      await _open(t, app);
      server.fails = true;
      await _tap(t, 'apple-turn-off');
      await _tap(t, 'calendar-sheet-confirm');
      expect(_text("Couldn't load your calendar."), findsOneWidget);
      server.fails = false;
      await t.tap(_text('Try again'));
      await t.pumpAndSettle();
      expect(_text("Couldn't load your calendar."), findsNothing);
      expect(_key('apple-use'), findsOneWidget);
    });

    testPhone('failed to load: a line naming no calendar, and Try again', (
      t,
    ) async {
      final server = _Server()..fails = true;
      final app = _app(server, phone: _Phone());
      await _open(t, app);
      expect(_text("Couldn't load your calendar."), findsOneWidget);
      expect(_text("Couldn't load your Google Calendar."), findsNothing);
      server.fails = false;
      await t.tap(_text('Try again'));
      await t.pumpAndSettle();
      expect(_text(useLabel), findsOneWidget);
    });

    testPhone('loading: the wait until the server answers', (t) async {
      final app = _app(_Server(), phone: _Phone());
      await _onAccount(t, app);
      final wait = Completer<void>();
      app.adapter.hold = wait.future;
      // A fresh read, as the screen opened from a link would make.
      _router(app).push('${Routes.studentCalendar}?calendar=cancelled');
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      wait.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(_text(useLabel), findsOneWidget);
    });

    testPhone('at twice the text size it fits, with 48px tap targets and '
        'labelled controls, off, on here and in the sheet', (t) async {
      final handle = t.ensureSemantics();
      final server = _Server();
      final app = _app(server, phone: _Phone());
      await _open(t, app);
      await t.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();

      Future<void> meets() async {
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(t, meetsGuideline(textContrastGuideline));
        expect(t.takeException(), isNull);
      }

      await meets();
      await _show(t, _key('apple-use'));
      await meets();
      expect(
        t.getSemantics(_key('apple-use')),
        isSemantics(label: useLabel, isButton: true, hasTapAction: true),
      );

      await _tap(t, 'apple-use');
      await _show(t, _key('apple-turn-off'));
      await meets();
      await _tap(t, 'apple-turn-off');
      await meets();
      expect(
        find.ancestor(
          of: _text(turnOff['title'] as String),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && (w.properties.header ?? false),
          ),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  for (final (where, web) in [('the browser', true), ('Android', false)]) {
    group('in $where', () {
      testPhone('the screen has no Apple part, even with it on another '
          'iPhone', (t) async {
        final app = _app(_Server(elsewhere: true), web: web);
        await _open(t, app);
        expect(_text(googleTitle), findsOneWidget);
        expect(_key('calendar-connect'), findsOneWidget);
        expect(_text(apple['title'] as String), findsNothing);
        expect(_text(useLabel), findsNothing);
        expect(_text('Apple Calendar is on, on another iPhone.'), findsNothing);
      });

      testPhone('Account has the Google Calendar row as before, and none '
          'while Google Calendar is off', (t) async {
        final app = _app(_Server(), web: web);
        await _onAccount(t, app);
        expect(
          find.descendant(
            of: _key('account-calendar'),
            matching: _text(googleTitle),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('account-calendar'),
            matching: _text('Not connected'),
          ),
          findsOneWidget,
        );
        expect(app.requestsTo('GET', _path), isEmpty);
      });

      testPhone('no Account row while Google Calendar is off on the server', (
        t,
      ) async {
        final app = _app(_Server(googleOn: false), web: web);
        await _onAccount(t, app);
        expect(_key('account-calendar'), findsNothing);
      });

      testPhone('with Apple Calendar on, connecting Google Calendar asks '
          'first here too', (t) async {
        final app = _app(_Server(elsewhere: true), web: web);
        await _open(t, app);
        await _tap(t, 'calendar-connect');
        expect(_text(replaceApple['title'] as String), findsOneWidget);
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
      await _show(t, _key('apple-use'));
      await t.tap(_key('apple-use'));
      await t.pump();
      await goTo(t, app, Routes.studentHome);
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
      await _show(t, _key('apple-use'));
      await answeredAfter(
        t,
        app,
        _key('apple-use'),
        () => goTo(t, app, Routes.studentHome),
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
        _key('calendar-sheet-confirm'),
        () => goTo(t, app, Routes.studentHome),
      );
      expect(server.here, isFalse);
      expect(find.text(turnOff['done_line'] as String), findsOneWidget);
    });
  });
}
