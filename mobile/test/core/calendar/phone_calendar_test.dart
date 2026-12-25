import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/calendar/phone_calendar.dart';

// The phone's calendars (slice 9, piece 4): which events count as busy, how
// the server's key rides in an event's address, which builds reach EventKit,
// and what crosses the channel to ios/Runner/AppDelegate.swift.

DateTime _at(int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, 15, hour, minute);

PhoneEvent _event(
  int from,
  int to, {
  String calendar = 'home',
  bool allDay = false,
  bool free = false,
  bool declined = false,
  bool cancelled = false,
}) => PhoneEvent(
  calendarId: calendar,
  startsAt: _at(from),
  endsAt: _at(to),
  allDay: allDay,
  free: free,
  declined: declined,
  cancelled: cancelled,
);

List<BusySpan> _busy(List<PhoneEvent> events) => busySpansFrom(
  events,
  chosen: const {'home', 'work', 'hicoach'},
  hicoach: const {'hicoach'},
);

void main() {
  group('what counts as busy', () {
    test('an event in a chosen calendar counts, with only its times', () {
      final spans = _busy([_event(9, 10)]);
      expect(spans, [BusySpan(_at(9), _at(10))]);
      expect(spans.single.toJson(), {
        'starts_at': '2026-12-15T09:00:00.000Z',
        'ends_at': '2026-12-15T10:00:00.000Z',
      });
    });

    test('free and declined events never count', () {
      expect(
        _busy([
          _event(9, 10, free: true),
          _event(0, 23, allDay: true, free: true),
          _event(11, 12, declined: true),
        ]),
        isEmpty,
      );
    });

    test('an all-day event closes its days in Singapore, on any clock', () {
      // As the iPhone gives them: midnight to 11:59:59 pm by its own clock.
      PhoneEvent days(int first, DateTime end) => PhoneEvent(
        calendarId: 'home',
        startsAt: DateTime(2026, 12, first).toUtc(),
        endsAt: end.toUtc(),
        allDay: true,
        busy: true,
      );
      final saturday = BusySpan(
        DateTime.utc(2026, 12, 18, 16),
        DateTime.utc(2026, 12, 19, 16),
      );
      expect(_busy([days(19, DateTime(2026, 12, 19, 23, 59, 59))]), [saturday]);
      expect(_busy([days(19, DateTime(2026, 12, 20))]), [saturday]);
      expect(_busy([days(19, DateTime(2026, 12, 20, 23, 59, 59))]), [
        BusySpan(saturday.startsAt, DateTime.utc(2026, 12, 20, 16)),
      ]);
    });

    test('an all-day event closes the day only when it is marked busy', () {
      PhoneEvent birthday({bool free = false, bool busy = false}) => PhoneEvent(
        calendarId: 'home',
        startsAt: DateTime(2026, 12, 19).toUtc(),
        endsAt: DateTime(2026, 12, 19, 23, 59, 59).toUtc(),
        allDay: true,
        free: free,
        busy: busy,
      );
      expect(_busy([birthday(busy: true)]), hasLength(1));
      expect(_busy([birthday(free: true)]), isEmpty);
      // A calendar that can mark neither.
      expect(_busy([birthday()]), isEmpty);
    });

    test('an event its organiser cancelled never counts', () {
      expect(_busy([_event(9, 10, cancelled: true)]), isEmpty);
      expect(_busy([_event(9, 10), _event(10, 12, cancelled: true)]), [
        BusySpan(_at(9), _at(10)),
      ]);
    });

    test('a span over 14 days is sent in pieces of at most 14 days', () {
      final start = DateTime.utc(2026, 12, 15, 1);
      final twentyDays = BusySpan(start, start.add(const Duration(days: 20)));
      final short = BusySpan(_at(9), _at(10));
      final exactly = BusySpan(start, start.add(longestSpan));
      expect(inPieces([short, twentyDays, exactly]), [
        short,
        BusySpan(start, start.add(const Duration(days: 14))),
        BusySpan(
          start.add(const Duration(days: 14)),
          start.add(const Duration(days: 20)),
        ),
        exactly,
      ]);
    });

    test("the HiCoach calendar's events never count, even when chosen", () {
      expect(_busy([_event(9, 10, calendar: 'hicoach')]), isEmpty);
    });

    test("a calendar that isn't chosen doesn't count", () {
      expect(_busy([_event(9, 10, calendar: 'birthdays')]), isEmpty);
    });

    test('spans that touch or overlap become one, in time order', () {
      expect(
        _busy([
          _event(14, 15, calendar: 'work'),
          _event(9, 10),
          _event(10, 11, calendar: 'work'),
          _event(10, 12),
          _event(10, 11),
          _event(16, 17),
        ]),
        [
          BusySpan(_at(9), _at(12)),
          BusySpan(_at(14), _at(15)),
          BusySpan(_at(16), _at(17)),
        ],
      );
    });

    test('an event that ends before it starts is left out', () {
      expect(_busy([_event(10, 9)]), isEmpty);
    });
  });

  group("the server's key in an event's address", () {
    test('goes in and comes back out', () {
      final url = HiCoachEvent.urlFor('a1b2c3');
      expect(url, 'hicoach://event/a1b2c3');
      expect(HiCoachEvent.keyIn(url), 'a1b2c3');
    });

    test("an address HiCoach didn't give has no key", () {
      for (final url in [
        null,
        '',
        'https://hicoach.app/event/a1b2c3',
        'hicoach://lesson/a1b2c3',
        'hicoach://event/',
        'hicoach://event/a/b',
      ]) {
        expect(HiCoachEvent.keyIn(url), isNull, reason: '$url');
      }
    });
  });

  group('which builds reach EventKit', () {
    test('only the iPhone app', () {
      expect(
        phoneCalendarFor(web: false, platform: TargetPlatform.iOS),
        isA<IosPhoneCalendar>(),
      );
      expect(
        phoneCalendarFor(web: true, platform: TargetPlatform.iOS),
        isA<NoPhoneCalendar>(),
      );
      expect(
        phoneCalendarFor(web: false, platform: TargetPlatform.android),
        isA<NoPhoneCalendar>(),
      );
      expect(const NoPhoneCalendar().available, isFalse);
    });
  });

  group('the channel to EventKit', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <MethodCall>[];
    late Object? Function(MethodCall) answer;

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(IosPhoneCalendar.channel, (call) async {
            calls.add(call);
            return answer(call);
          });
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(IosPhoneCalendar.channel, null),
    );

    const phone = IosPhoneCalendar();
    final nine = _at(9).millisecondsSinceEpoch;
    final ten = _at(10).millisecondsSinceEpoch;

    test("reads iOS's answers", () async {
      for (final (said, access) in [
        ('not_asked', CalendarAccess.notAsked),
        ('refused', CalendarAccess.refused),
        ('add_only', CalendarAccess.addOnly),
        ('full', CalendarAccess.full),
        ('something new', CalendarAccess.refused),
      ]) {
        answer = (_) => said;
        expect(await phone.access(), access);
      }
    });

    test('asks busy times of the chosen calendars, never the HiCoach one, and filters them', () async {
      answer = (call) => switch (call.method) {
        'calendars' => [
          {'id': 'home', 'title': 'Home', 'default': true, 'hicoach': false},
          {'id': 'hc', 'title': 'HiCoach', 'default': false, 'hicoach': true},
        ],
        'events' => [
          {
            'calendar': 'home',
            'starts_at': nine,
            'ends_at': ten,
            'all_day': false,
            'free': false,
            'declined': false,
          },
          {
            'calendar': 'home',
            'starts_at': nine,
            'ends_at': ten,
            'all_day': false,
            'free': true,
            'declined': false,
          },
          {
            'calendar': 'home',
            'starts_at': ten,
            'ends_at': ten + 3600000,
            'all_day': false,
            'free': false,
            'declined': false,
            'cancelled': true,
          },
          for (final (day, says) in [
            (19, 'busy'),
            (22, 'out_of_office'),
            (25, ''),
          ])
            {
              'calendar': 'home',
              'starts_at': DateTime(2026, 12, day).millisecondsSinceEpoch,
              'ends_at': DateTime(2026, 12, day + 1).millisecondsSinceEpoch,
              'all_day': true,
              'free': false,
              'busy': says == 'busy',
              'out_of_office': says == 'out_of_office',
              'declined': false,
            },
          {
            'calendar': 'hc',
            'starts_at': ten,
            'ends_at': ten + 3600000,
            'all_day': false,
            'free': false,
            'declined': false,
          },
        ],
        _ => null,
      };
      final spans = await phone.busySpans(
        {'home', 'hc'},
        from: _at(0),
        to: _at(23),
      );
      expect(spans, [
        BusySpan(_at(9), _at(10)),
        BusySpan(
          DateTime.utc(2026, 12, 18, 16),
          DateTime.utc(2026, 12, 19, 16),
        ),
        BusySpan(
          DateTime.utc(2026, 12, 21, 16),
          DateTime.utc(2026, 12, 22, 16),
        ),
      ]);
      final asked = calls.singleWhere((c) => c.method == 'events');
      expect(asked.arguments, {
        'calendars': ['home'],
        'from': _at(0).millisecondsSinceEpoch,
        'to': _at(23).millisecondsSinceEpoch,
      });
    });

    test("reads the HiCoach calendar's events by their key", () async {
      answer = (_) => [
        {
          'url': 'hicoach://event/k1',
          'title': '[HiCoach] Tennis Lesson with Chloe',
          'location': 'Farrer Park Tennis Centre',
          'notes': null,
          'starts_at': nine,
          'ends_at': ten,
        },
        {
          'url': 'https://example.com/someone-else',
          'title': 'Not ours',
          'location': null,
          'notes': null,
          'starts_at': nine,
          'ends_at': ten,
        },
      ];
      final events = await phone.hicoachEvents(from: _at(0), to: _at(23));
      expect(events.single.key, 'k1');
      expect(events.single.title, '[HiCoach] Tennis Lesson with Chloe');
      expect(events.single.notes, isNull);
      expect(events.single.startsAt, _at(9));
    });

    test(
      "hands over the server's answer with each key as its address",
      () async {
        answer = (_) => null;
        await phone.apply(
          SyncAnswer(
            makeCalendar: true,
            put: [
              HiCoachEvent(
                key: 'k1',
                title: '[HiCoach] Tennis Lesson with Chloe',
                location: 'Farrer Park Tennis Centre',
                notes: 'Open in HiCoach',
                startsAt: _at(9),
                endsAt: _at(10),
              ),
            ],
            remove: const ['k2'],
          ),
          from: _at(0),
          to: _at(23),
        );
        expect(calls.single.method, 'apply');
        expect(calls.single.arguments, {
          'make_calendar': true,
          'put': [
            {
              'url': 'hicoach://event/k1',
              'title': '[HiCoach] Tennis Lesson with Chloe',
              'location': 'Farrer Park Tennis Centre',
              'notes': 'Open in HiCoach',
              'starts_at': nine,
              'ends_at': ten,
            },
          ],
          'remove': ['hicoach://event/k2'],
          'from': _at(0).millisecondsSinceEpoch,
          'to': _at(23).millisecondsSinceEpoch,
        });
      },
    );

    test('whether the person added events of their own is asked of the '
        'phone', () async {
      answer = (_) => true;
      expect(await phone.holdsOwnEvents(), isTrue);
      expect(calls.single.method, 'holdsOwnEvents');
    });

    test('taking the HiCoach calendar away says whether only one this iPhone '
        'knows by its id may go', () async {
      answer = (_) => null;
      await phone.removeHiCoachCalendar();
      await phone.removeHiCoachCalendar(keptOnly: true);
      expect(
        [for (final c in calls) c.arguments],
        [
          {'kept_only': false},
          {'kept_only': true},
        ],
      );
    });
  });
}
