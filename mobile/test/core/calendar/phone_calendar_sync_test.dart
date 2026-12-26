import 'dart:async';
import 'dart:ui' show AppLifecycleState, Size;

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/calendar/phone_calendar.dart';
import 'package:hi_coach/core/calendar/phone_calendar_sync.dart';
import 'package:hi_coach/core/push/push_phone.dart';

import '../../support/fake_api.dart';
import '../../support/fake_phone_calendar.dart';
import '../../support/fake_push.dart';
import '../../support/parse_example.dart';

// Apple Calendar on the iPhone, kept in step with HiCoach (slice 9, piece 4;
// spec, "Slice 9's choices"). The phone's calendars are FakePhoneCalendar and
// the server a fake that keeps whether Apple Calendar is on: EventKit and the
// network are never reached.

/// Sat 12 Dec 2026, 9:00 am in Singapore.
final _now = DateTime.utc(2026, 12, 12, 1);

DateTime _sg(int day, int hour) => DateTime.utc(2026, 12, day, hour - 8);

/// The test server. Apple Calendar is on for the sign-in when [onHere]; on
/// for another iPhone of the login when [onElsewhere]. Signing out ends it,
/// as the server's cascade does.
class _Server {
  _Server({this.onHere = true, this.onElsewhere = false});

  bool onHere;
  bool onElsewhere;

  /// The server's clock; null is a server from before it said the time.
  DateTime? time = _now;

  /// What `POST /api/v1/calendar/phone/sync` answers, in turn; then nothing
  /// to do.
  final answers = <Map<String, dynamic>>[];

  /// Answers `PUT /api/v1/calendar/phone/busy` instead of 200.
  ResponseBody Function()? busy;

  /// Answers `POST /api/v1/calendar/phone/sync` instead of [answers].
  FutureOr<ResponseBody> Function()? sync;

  FutureOr<ResponseBody> reply(RequestOptions o) {
    switch ((o.method, o.path)) {
      case ('GET', '/api/v1/me'):
        return jsonReply(200, {'user': userJson()});
      case ('POST', '/api/v1/sessions'):
        return jsonReply(201, sessionJson());
      case ('DELETE', '/api/v1/session'):
        onHere = false;
        return ResponseBody.fromString('', 204);
      case ('GET', '/api/v1/student/calendar'):
        final screen = readExample('student_calendar')! as Map<String, dynamic>;
        final apple = screen['apple'] as Map<String, dynamic>;
        return jsonReply(200, {
          ...screen,
          'apple': {
            ...apple,
            'on': onHere || onElsewhere,
            'on_this_iphone': onHere,
            'server_time': time?.toIso8601String(),
          },
        });
      case ('PUT', '/api/v1/calendar/phone/busy'):
        if (!onHere) return errorReply(404, 'not_found');
        return busy?.call() ??
            jsonReply(200, {
              'phone_calendar': {'busy_read_at': _now.toIso8601String()},
            });
      case ('POST', '/api/v1/calendar/phone/sync'):
        if (!onHere) return errorReply(404, 'not_found');
        return sync?.call() ??
            jsonReply(200, answers.isEmpty ? _nothing : answers.removeAt(0));
      case ('GET', '/api/v1/coach/home'):
        return jsonReply(200, readExample('coach_home'));
      case ('GET', '/api/v1/coach/requests'):
        return jsonReply(200, readExample('coach_requests'));
      case ('GET', '/api/v1/coach/earnings_trend'):
        return jsonReply(200, readExample('coach_earnings_trend'));
      default:
        return errorReply(404, 'not_found');
    }
  }
}

const _nothing = {'make_calendar': false, 'put': [], 'remove': []};

Map<String, dynamic> _put(String key, int day, int hour) => {
  'key': key,
  'title': '[HiCoach] Tennis Lesson with Chloe',
  'location': 'Farrer Park Tennis Centre',
  'notes': 'See the lesson in HiCoach',
  'starts_at': _sg(day, hour).toIso8601String(),
  'ends_at': _sg(day, hour + 1).toIso8601String(),
};

HiCoachEvent _event(String key, int day, int hour) =>
    HiCoachEvent.fromJson(_put(key, day, hour));

class _Phone {
  _Phone({FakePhoneCalendar? calendar, this.memo = const {}})
    : calendar = calendar ?? FakePhoneCalendar();

  final FakePhoneCalendar calendar;
  final Map<String, String> memo;
  final push = FakePushPhone(platform: 'ios', asked: true);
  final ids = InMemoryTokenStore();
  final apple = InMemoryTokenStore();
  final ticks = InMemoryTokenStore();
}

TestApp _app(_Server server, _Phone phone, {String? token = 'saved'}) {
  if (phone.memo['apple'] case final kept?) phone.apple.write(kept);
  return TestApp(
    token: token,
    now: _now,
    reply: server.reply,
    overrides: [
      phoneCalendarProvider.overrideWithValue(phone.calendar),
      phoneIdStoreProvider.overrideWithValue(phone.ids),
      appleCalendarMemoProvider.overrideWithValue(phone.apple),
      appleCalendarTicksProvider.overrideWithValue((_) => phone.ticks),
      pushPhoneProvider.overrideWithValue(phone.push),
    ],
  );
}

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

Future<void> _signIn(WidgetTester t, TestApp app) async {
  unawaited(
    app.container
        .read(sessionControllerProvider.notifier)
        .signInWithEmail('mei@example.com', 'a password'),
  );
  await t.pumpAndSettle();
}

Future<void> _signOut(WidgetTester t, TestApp app) async {
  unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
  await t.pumpAndSettle();
}

Future<void> _backToTheFront(WidgetTester t) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpAndSettle();
}

/// How many runs reached the server (each reads whether it is on first).
int _runs(TestApp app) =>
    app.requestsTo('GET', '/api/v1/student/calendar').length;

List<Map<String, dynamic>> _sent(TestApp app, String method, String path) => [
  for (final r in app.requestsTo(method, path)) r.data as Map<String, dynamic>,
];

List<Map<String, dynamic>> _syncs(TestApp app) =>
    _sent(app, 'POST', '/api/v1/calendar/phone/sync');

List<Map<String, dynamic>> _busy(TestApp app) =>
    _sent(app, 'PUT', '/api/v1/calendar/phone/busy');

const _notification = PushNotice(
  kind: 'booking_confirmed',
  address: '/schedule',
  login: 'u1',
);

void main() {
  group('what is sent', () {
    testPhone(
      "opening the app with Apple Calendar on sends the busy times, then the HiCoach calendar's events",
      (t) async {
        final phone = _Phone(
          calendar: FakePhoneCalendar(
            calendars: const [
              PhoneCalendarInfo(id: 'home', title: 'Home', isDefault: true),
              PhoneCalendarInfo(id: 'work', title: 'Work'),
            ],
            events: [
              PhoneEvent(
                calendarId: 'home',
                startsAt: _sg(14, 9),
                endsAt: _sg(14, 10),
              ),
              PhoneEvent(
                calendarId: 'home',
                startsAt: _sg(14, 10),
                endsAt: _sg(14, 11),
              ),
              PhoneEvent(
                calendarId: 'home',
                startsAt: _sg(15, 9),
                endsAt: _sg(15, 10),
                free: true,
              ),
              PhoneEvent(
                calendarId: 'work',
                startsAt: _sg(16, 9),
                endsAt: _sg(16, 10),
              ),
            ],
          ),
        );
        final server = _Server();
        final app = _app(server, phone);
        await app.pump(t);

        expect(_runs(app), 1);
        final busy = _busy(app).single;
        final id = busy['phone_id'] as String;
        expect(phoneIdPattern.hasMatch(id), isTrue);
        expect(id, isNot(phone.push.currentToken));
        // The default calendar's two touching events as one span; nothing
        // but times.
        expect(busy['spans'], [
          {
            'starts_at': '2026-12-14T01:00:00.000Z',
            'ends_at': '2026-12-14T03:00:00.000Z',
          },
        ]);
        expect(phone.calendar.busyAskedFor, {'home'});

        final sync = _syncs(app).single;
        expect(sync, {'phone_id': id, 'calendar_found': false, 'events': []});
        // Kept: the next run sends the same id.
        expect(await phone.ids.read(), id);
        await _backToTheFront(t);
        expect(_syncs(app).last['phone_id'], id);
      },
    );

    testPhone(
      "the HiCoach calendar's events go back as HiCoach wrote them, in time order",
      (t) async {
        final phone = _Phone(
          calendar: FakePhoneCalendar(
            hicoach: {'k2': _event('k2', 16, 9), 'k1': _event('k1', 14, 9)},
          ),
        );
        final app = _app(_Server(), phone);
        await app.pump(t);

        final sync = _syncs(app).single;
        expect(sync['calendar_found'], isTrue);
        expect(sync['events'], [
          {
            ..._put('k1', 14, 9),
            'starts_at': '2026-12-14T01:00:00.000Z',
            'ends_at': '2026-12-14T02:00:00.000Z',
          },
          {
            ..._put('k2', 16, 9),
            'starts_at': '2026-12-16T01:00:00.000Z',
            'ends_at': '2026-12-16T02:00:00.000Z',
          },
        ]);
      },
    );

    testPhone("the HiCoach calendar never counts as busy, even as the phone's "
        'default', (t) async {
      // The person made HiCoach their default calendar.
      final phone = _Phone(
        calendar: FakePhoneCalendar(
          calendars: const [
            PhoneCalendarInfo(
              id: FakePhoneCalendar.hicoachId,
              title: 'HiCoach',
              isDefault: true,
              hicoach: true,
            ),
          ],
          events: [
            PhoneEvent(
              calendarId: FakePhoneCalendar.hicoachId,
              startsAt: _sg(14, 9),
              endsAt: _sg(14, 10),
            ),
          ],
        ),
      );
      final app = _app(_Server(), phone);
      await app.pump(t);
      expect(_busy(app).single['spans'], isEmpty);
    });
  });

  group("the phone's clock set wrong by hand", () {
    for (final (name, behind, spans) in [
      ('hours ahead: the times in those hours are still sent', true, 1),
      ("and a server that doesn't say the time: from the phone's", false, 0),
    ]) {
      testPhone(name, (t) async {
        final phone = _Phone(
          calendar: FakePhoneCalendar(
            events: [
              PhoneEvent(
                calendarId: 'home',
                startsAt: _now.subtract(const Duration(hours: 6)),
                endsAt: _now.subtract(const Duration(hours: 5)),
              ),
            ],
          ),
        );
        final app = _app(
          _Server()
            ..time = behind ? _now.subtract(const Duration(hours: 8)) : null,
          phone,
        );
        await app.pump(t);
        expect(_busy(app).single['spans'], hasLength(spans));
      });
    }
  });

  group('long and cancelled events', () {
    testPhone('a 20-day event goes as two spans of at most 14 days', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(
          events: [
            PhoneEvent(
              calendarId: 'home',
              startsAt: _sg(14, 9),
              endsAt: _sg(14, 9).add(const Duration(days: 20)),
            ),
          ],
        ),
      );
      final app = _app(_Server(), phone);
      await app.pump(t);

      final spans = [
        for (final s in _busy(app).single['spans'] as List)
          (
            DateTime.parse(s['starts_at'] as String),
            DateTime.parse(s['ends_at'] as String),
          ),
      ];
      expect(spans, [
        (_sg(14, 9), _sg(28, 9)),
        (_sg(28, 9), _sg(14, 9).add(const Duration(days: 20))),
      ]);
      for (final (from, to) in spans) {
        expect(to.difference(from) <= const Duration(days: 14), isTrue);
      }
    });

    testPhone('an event its organiser cancelled is not sent', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(
          events: [
            PhoneEvent(
              calendarId: 'home',
              startsAt: _sg(14, 9),
              endsAt: _sg(14, 10),
              cancelled: true,
            ),
          ],
        ),
      );
      final app = _app(_Server(), phone);
      await app.pump(t);
      expect(_busy(app).single['spans'], isEmpty);
    });
  });

  group("the server's answer", () {
    testPhone(
      'events in put are written, and sent back at once in a second sync',
      (t) async {
        final phone = _Phone();
        final server = _Server()
          ..answers.add({
            'make_calendar': true,
            'put': [_put('k1', 14, 9), _put('k2', 16, 9)],
            'remove': [],
          });
        final app = _app(server, phone);
        await app.pump(t);

        expect(phone.calendar.made, 1);
        expect(phone.calendar.hicoach!.keys, {'k1', 'k2'});
        final syncs = _syncs(app);
        expect(syncs, hasLength(2));
        expect(syncs.first['calendar_found'], isFalse);
        expect(syncs.last['calendar_found'], isTrue);
        expect(
          [for (final e in syncs.last['events'] as List) e['key']],
          ['k1', 'k2'],
        );
        // The second answer had nothing to do: no third sync.
        expect(phone.calendar.applied, hasLength(1));
      },
    );

    testPhone(
      'make_calendar deletes the HiCoach calendar there was before making the new one',
      (t) async {
        final phone = _Phone(
          calendar: FakePhoneCalendar(hicoach: {'old': _event('old', 14, 9)}),
        );
        final server = _Server()
          ..answers.add({
            'make_calendar': true,
            'put': [_put('k1', 14, 9)],
            'remove': [],
          });
        final app = _app(server, phone);
        await app.pump(t);

        expect(phone.calendar.removed, 1);
        expect(phone.calendar.hicoach!.keys, {'k1'});
      },
    );

    testPhone('keys in remove are taken away, with no second sync', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(
          hicoach: {'k1': _event('k1', 14, 9), 'k2': _event('k2', 16, 9)},
        ),
      );
      final server = _Server()
        ..answers.add({
          'make_calendar': false,
          'put': [],
          'remove': ['k2'],
        });
      final app = _app(server, phone);
      await app.pump(t);

      expect(phone.calendar.hicoach!.keys, {'k1'});
      expect(_syncs(app), hasLength(1));
    });

    testPhone('a second answer with put again is written, but not sent a '
        'third time', (t) async {
      final phone = _Phone();
      final server = _Server()
        ..answers.addAll([
          {
            'make_calendar': true,
            'put': [_put('k1', 14, 9)],
            'remove': [],
          },
          {
            'make_calendar': false,
            'put': [_put('k1', 14, 10)],
            'remove': [],
          },
        ]);
      final app = _app(server, phone);
      await app.pump(t);

      expect(_syncs(app), hasLength(2));
      expect(phone.calendar.hicoach!['k1']!.startsAt, _sg(14, 10));
    });
  });

  group('when it runs', () {
    testPhone('when the app opens, comes to the front, every 15 minutes, and '
        'when a push arrives or is tapped', (t) async {
      final phone = _Phone();
      final app = _app(_Server(), phone);
      await app.pump(t);
      expect(_runs(app), 1, reason: 'opening signed in');

      await _backToTheFront(t);
      expect(_runs(app), 2, reason: 'back at the front');

      await t.pump(const Duration(minutes: 14));
      expect(_runs(app), 2);
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(_runs(app), 3, reason: '15 minutes on');

      phone.push.arrive(_notification);
      await t.pumpAndSettle();
      expect(_runs(app), 4, reason: 'a push in front');

      phone.push.tap(_notification);
      await t.pumpAndSettle();
      expect(_runs(app), 5, reason: 'a notice tapped');
      expect(_syncs(app), hasLength(5));
      expect(_busy(app), hasLength(5));
    });

    testPhone('signing in runs it, and signed out nothing is read or sent', (
      t,
    ) async {
      final phone = _Phone();
      final app = _app(_Server(), phone, token: null);
      await app.pump(t);
      await _backToTheFront(t);
      await t.pump(const Duration(minutes: 15));
      // Only whether there is full access, for a removal still to do.
      expect(phone.calendar.calls.toSet(), {'access'});
      expect(_runs(app), 0);

      await _signIn(t, app);
      expect(_runs(app), 1);
    });

    testPhone('the 15 minutes stop with signing out', (t) async {
      final phone = _Phone();
      final app = _app(_Server(), phone);
      await app.pump(t);
      await _signOut(t, app);
      final calls = phone.calendar.calls.length;

      await t.pump(const Duration(minutes: 16));
      await t.pumpAndSettle();
      await t.pump(const Duration(minutes: 16));
      await t.pumpAndSettle();
      expect(phone.calendar.calls, hasLength(calls));
      expect(_runs(app), 1);
    });

    testPhone('one run at a time: what comes during a run makes one more '
        'run after it', (t) async {
      final phone = _Phone();
      phone.calendar.hold = Completer<void>();
      final app = _app(_Server(), phone);
      await app.pump(t);
      await _backToTheFront(t);
      await _backToTheFront(t);
      phone.push.arrive(_notification);
      await t.pumpAndSettle();
      expect(phone.calendar.calls, ['access']);

      phone.calendar.hold!.complete();
      phone.calendar.hold = null;
      await t.pumpAndSettle();
      expect(phone.calendar.mostAtOnce, 1);
      expect(_runs(app), 2);
      expect(_syncs(app), hasLength(2));
    });

    testPhone('busy times that fail to send are silent and still let the '
        'lessons sync', (t) async {
      final phone = _Phone();
      final server = _Server()..busy = () => errorReply(500, 'server_error');
      server.answers.add({
        'make_calendar': true,
        'put': [_put('k1', 14, 9)],
        'remove': [],
      });
      final app = _app(server, phone);
      await app.pump(t);
      expect(_busy(app), hasLength(1));
      expect(_syncs(app), hasLength(2));
      expect(phone.calendar.hicoach!.keys, {'k1'});

      server.busy = null;
      await _backToTheFront(t);
      expect(_busy(app), hasLength(2));
      expect(_syncs(app), hasLength(3));
    });

    testPhone('a 404 from the sync is quiet, and the next run finds it off and '
        'takes the HiCoach calendar away', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(hicoach: {'k1': _event('k1', 14, 9)}),
      );
      final server = _Server()..sync = () => errorReply(404, 'not_found');
      final app = _app(server, phone);
      await app.pump(t);
      expect(_syncs(app), hasLength(1));
      expect(phone.calendar.hicoach, isNotNull);
      expect(await phone.apple.read(), appleCalendarOn);

      // Turned off on hicoach.app meanwhile.
      server.onHere = false;
      await _backToTheFront(t);
      expect(phone.calendar.hicoach, isNull);
      expect(await phone.apple.read(), isNull);
      expect(_syncs(app), hasLength(1));
    });
  });

  group("the phone's permission", () {
    for (final access in [
      CalendarAccess.notAsked,
      CalendarAccess.refused,
      CalendarAccess.addOnly,
    ]) {
      testPhone('${access.name}: nothing is read or sent, and iOS is not '
          'asked', (t) async {
        final phone = _Phone(calendar: FakePhoneCalendar(allows: access));
        final app = _app(_Server(), phone);
        await app.pump(t);
        await _backToTheFront(t);

        expect(phone.calendar.calls, ['access', 'access']);
        expect(_runs(app), 0);
        expect(_busy(app), isEmpty);
        expect(_syncs(app), isEmpty);
      });
    }
  });

  group('turned off, or on somewhere else', () {
    testPhone('turned off elsewhere: the HiCoach calendar leaves this phone', (
      t,
    ) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(hicoach: {'k1': _event('k1', 14, 9)}),
        memo: {'apple': appleCalendarOn},
      );
      final app = _app(_Server(onHere: false), phone);
      await app.pump(t);

      expect(phone.calendar.hicoach, isNull);
      expect(await phone.apple.read(), isNull);
      expect(_busy(app), isEmpty);
      expect(_syncs(app), isEmpty);
    });

    testPhone('moved to another iPhone: the HiCoach calendar leaves this one', (
      t,
    ) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(hicoach: {'k1': _event('k1', 14, 9)}),
        memo: {'apple': appleCalendarOn},
      );
      final app = _app(_Server(onHere: false, onElsewhere: true), phone);
      await app.pump(t);
      expect(phone.calendar.hicoach, isNull);
      expect(_syncs(app), isEmpty);
    });

    testPhone("moved to an iPhone with the same iCloud: that one's HiCoach "
        'calendar is left alone', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(hicoach: {'k1': _event('k1', 14, 9)})
          ..fromOtherIphone = true,
        memo: {'apple': appleCalendarOn},
      );
      final server = _Server(onHere: false, onElsewhere: true);
      final app = _app(server, phone);
      await app.pump(t);
      expect(phone.calendar.hicoach, isNotNull);
      expect(await phone.apple.read(), isNull);
    });

    testPhone("never on here: the phone's calendars are left alone", (t) async {
      final phone = _Phone();
      final app = _app(_Server(onHere: false), phone);
      await app.pump(t);
      expect(phone.calendar.calls, ['access']);
      expect(app.requestsTo('PUT', '/api/v1/calendar/phone'), isEmpty);
    });
  });

  group('signing out and in again', () {
    testPhone("the button asks first only when the person's own events go", (
      t,
    ) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(hicoach: {'k1': _event('k1', 14, 9)})
          ..ownEvents = true,
      );
      final app = _app(_Server(), phone);
      await app.pump(t);
      Future<void> tapSignOut() async {
        app.container.read(routerProvider).go(Routes.settings);
        await t.pumpAndSettle();
        final button = find.byKey(const ValueKey('settings-sign-out'));
        await t.scrollUntilVisible(
          button,
          300,
          scrollable: find.byType(Scrollable).last,
        );
        await t.tap(button);
        await t.pumpAndSettle();
      }

      await tapSignOut();
      expect(
        find.textContaining('Any events you added to it yourself are deleted'),
        findsOneWidget,
      );
      await t.tap(find.text('Stay signed in'));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', '/api/v1/session'), isEmpty);
      expect(phone.calendar.hicoach, isNotNull);

      phone.calendar.ownEvents = false;
      await tapSignOut();
      expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));
      expect(phone.calendar.hicoach, isNull);
    });

    testPhone('signing out takes the HiCoach calendar off the phone, and '
        'signing in again finds Apple Calendar off', (t) async {
      final phone = _Phone();
      final server = _Server()
        ..answers.add({
          'make_calendar': true,
          'put': [_put('k1', 14, 9)],
          'remove': [],
        });
      final app = _app(server, phone);
      await app.pump(t);
      expect(phone.calendar.hicoach, isNotNull);

      await _signOut(t, app);
      expect(phone.calendar.hicoach, isNull);
      expect(phone.calendar.calls.last, 'removeHiCoachCalendar');
      expect(await phone.apple.read(), isNull);
      expect(server.onHere, isFalse);

      await _signIn(t, app);
      expect(_runs(app), 2);
      // Not turned back on: the person turns it on again on the screen.
      expect(app.requestsTo('PUT', '/api/v1/calendar/phone'), isEmpty);
      expect(phone.calendar.hicoach, isNull);
      expect(phone.calendar.calls, isNot(contains('ask')));
      expect(_busy(app), hasLength(1));
      expect(_syncs(app), hasLength(2));
    });

    for (final access in [
      CalendarAccess.refused,
      CalendarAccess.addOnly,
      CalendarAccess.notAsked,
    ]) {
      testPhone('${access.name} at signing out: a note is kept, and the next '
          'run with full access takes the calendar away', (t) async {
        final phone = _Phone(
          calendar: FakePhoneCalendar(hicoach: {'k1': _event('k1', 14, 9)}),
        );
        final app = _app(_Server(), phone);
        await app.pump(t);
        phone.calendar.allows = access;

        await _signOut(t, app);
        expect(phone.calendar.hicoach, isNotNull);
        expect(phone.calendar.calls, isNot(contains('removeHiCoachCalendar')));
        expect(await phone.apple.read(), hicoachCalendarToRemove);

        await _backToTheFront(t);
        expect(phone.calendar.hicoach, isNotNull);

        phone.calendar.allows = CalendarAccess.full;
        await _backToTheFront(t);
        expect(phone.calendar.hicoach, isNull);
        expect(await phone.apple.read(), isNull);
        expect(_runs(app), 1);
      });
    }

    testPhone('an answer that comes after signing out puts no lessons on the '
        'phone', (t) async {
      final phone = _Phone();
      final answer = Completer<ResponseBody>();
      final app = _app(_Server()..sync = () => answer.future, phone);
      await app.pump(t);
      expect(_syncs(app), hasLength(1));
      unawaited(
        app.container.read(sessionControllerProvider.notifier).signOut(),
      );
      // Signing out waits a while for the run, then goes on without it.
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);

      answer.complete(
        jsonReply(200, {
          'make_calendar': true,
          'put': [_put('k1', 14, 9)],
          'remove': <Object?>[],
        }),
      );
      await t.pumpAndSettle();
      expect(phone.calendar.hicoach, isNull);
    });

    testPhone("EventKit refusing at signing out: tried again on the next run", (
      t,
    ) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(hicoach: {'k1': _event('k1', 14, 9)}),
      );
      final app = _app(_Server(), phone);
      await app.pump(t);
      phone.calendar.removeFails = true;

      await _signOut(t, app);
      expect(phone.calendar.hicoach, isNotNull);
      expect(await phone.apple.read(), hicoachCalendarToRemove);

      phone.calendar.removeFails = false;
      await _backToTheFront(t);
      expect(phone.calendar.hicoach, isNull);
      expect(await phone.apple.read(), isNull);
    });

    testPhone('the note is acted on when the app opens signed out', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(hicoach: {'k1': _event('k1', 14, 9)}),
        memo: {'apple': hicoachCalendarToRemove},
      );
      final app = _app(_Server(), phone, token: null);
      await app.pump(t);
      expect(phone.calendar.hicoach, isNull);
      expect(await phone.apple.read(), isNull);
      expect(_runs(app), 0);
    });

    testPhone('the note is acted on before a sign-in with Apple Calendar on '
        'syncs', (t) async {
      final phone = _Phone(
        calendar: FakePhoneCalendar(hicoach: {'old': _event('old', 14, 9)}),
        memo: {'apple': hicoachCalendarToRemove},
      );
      final app = _app(_Server(), phone);
      await app.pump(t);
      expect(phone.calendar.removed, 1);
      expect(_syncs(app).single['calendar_found'], isFalse);
      expect(await phone.apple.read(), appleCalendarOn);
    });
  });

  group('where there is no Apple Calendar', () {
    for (final (name, web, android) in [
      ('the browser', true, false),
      ('Android', false, true),
    ]) {
      testPhone('$name never reaches EventKit and sends nothing', (t) async {
        final channel = <MethodCall>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          IosPhoneCalendar.channel,
          (call) async {
            channel.add(call);
            return 'full';
          },
        );
        addTearDown(
          () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            IosPhoneCalendar.channel,
            null,
          ),
        );
        debugDefaultTargetPlatformOverride = android
            ? TargetPlatform.android
            : TargetPlatform.iOS;
        try {
          final app = TestApp(
            token: 'saved',
            web: web,
            android: android,
            now: _now,
            reply: _Server().reply,
          );
          await app.pump(t);
          expect(
            app.container.read(phoneCalendarProvider),
            isA<NoPhoneCalendar>(),
          );
          await _backToTheFront(t);
          await t.pump(const Duration(minutes: 15));
          await _signOut(t, app);

          expect(channel, isEmpty);
          expect(_runs(app), 0);
          expect(_busy(app), isEmpty);
          expect(_syncs(app), isEmpty);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });
}
