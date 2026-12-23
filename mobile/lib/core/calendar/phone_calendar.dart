import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

/// What iOS lets HiCoach do with the phone's calendars.
enum CalendarAccess {
  /// iOS hasn't asked yet.
  notAsked,

  /// Refused, or not allowed on this phone (Screen Time).
  refused,

  /// iOS 17's "Add events only": HiCoach can write but read nothing, so it
  /// can neither see when the person is busy nor what its calendar holds.
  addOnly,

  /// Full access.
  full,
}

/// One of the phone's calendars, for choosing which block lesson times
/// (piece 5). Its title stays on the phone.
class PhoneCalendarInfo {
  const PhoneCalendarInfo({
    required this.id,
    required this.title,
    this.isDefault = false,
    this.hicoach = false,
  });

  final String id;
  final String title;

  /// The phone's default calendar for new events.
  final bool isDefault;

  /// A calendar HiCoach made: never counted as busy.
  final bool hicoach;
}

/// An event in one of the phone's own calendars, as far as busy times need
/// it. Only [startsAt] and [endsAt] of the ones that count ever leave the
/// phone ([busySpansFrom]); nothing else of the event is read.
class PhoneEvent {
  const PhoneEvent({
    required this.calendarId,
    required this.startsAt,
    required this.endsAt,
    this.allDay = false,
    this.free = false,
    this.busy = false,
    this.declined = false,
    this.cancelled = false,
  });

  final String calendarId;
  final DateTime startsAt;
  final DateTime endsAt;
  final bool allDay;

  /// Marked "free" (Show As: Free).
  final bool free;

  /// Marked "busy" or "out of office" (Show As). Some calendars can say
  /// neither this nor "free".
  final bool busy;

  /// The person declined the invitation.
  final bool declined;

  /// Its organiser cancelled it.
  final bool cancelled;
}

/// A time the person is busy, as `PUT /api/v1/calendar/phone/busy` takes it.
class BusySpan {
  const BusySpan(this.startsAt, this.endsAt);

  final DateTime startsAt;
  final DateTime endsAt;

  Map<String, String> toJson() => {
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is BusySpan &&
      other.startsAt.isAtSameMomentAs(startsAt) &&
      other.endsAt.isAtSameMomentAs(endsAt);

  @override
  int get hashCode => Object.hash(
    startsAt.millisecondsSinceEpoch,
    endsAt.millisecondsSinceEpoch,
  );

  @override
  String toString() => 'BusySpan($startsAt, $endsAt)';
}

/// The longest span the server takes.
const longestSpan = Duration(days: 14);

/// [spans] with each one longer than [longestSpan] cut into pieces of at
/// most that, one after another, so a long time away is still sent as busy.
List<BusySpan> inPieces(Iterable<BusySpan> spans) => [
  for (final span in spans)
    for (
      var start = span.startsAt;
      start.isBefore(span.endsAt);
      start = start.add(longestSpan)
    )
      BusySpan(
        start,
        start.add(longestSpan).isBefore(span.endsAt)
            ? start.add(longestSpan)
            : span.endsAt,
      ),
];

/// The busy times in [events] (spec, "Slice 9's choices", what counts as
/// busy): events of the [chosen] calendars that aren't marked free (an
/// all-day one only when it is marked busy), weren't declined and weren't
/// cancelled by their organiser, never one of a [hicoach] calendar, in time
/// order, with spans that touch or overlap made one.
List<BusySpan> busySpansFrom(
  Iterable<PhoneEvent> events, {
  required Set<String> chosen,
  required Set<String> hicoach,
}) {
  final counted =
      events
          .where(
            (e) =>
                chosen.contains(e.calendarId) &&
                !hicoach.contains(e.calendarId) &&
                !e.free &&
                (!e.allDay || e.busy) &&
                !e.declined &&
                !e.cancelled &&
                e.endsAt.isAfter(e.startsAt),
          )
          .map((e) => e.allDay ? _wholeDays(e) : BusySpan(e.startsAt, e.endsAt))
          .toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  final spans = <BusySpan>[];
  for (final e in counted) {
    final last = spans.lastOrNull;
    if (last != null && !e.startsAt.isAfter(last.endsAt)) {
      if (e.endsAt.isAfter(last.endsAt)) {
        spans[spans.length - 1] = BusySpan(last.startsAt, e.endsAt);
      }
    } else {
      spans.add(e);
    }
  }
  return spans;
}

/// An all-day event as Singapore's days. The phone gives it from midnight to
/// the last second of its last day by its own clock, so on a trip its hours
/// are another place's; the days it is written on are what the person meant.
BusySpan _wholeDays(PhoneEvent e) {
  final first = e.startsAt.toLocal();
  final last = e.endsAt.subtract(const Duration(seconds: 1)).toLocal();
  return BusySpan(
    _sgMidnight(first.year, first.month, first.day),
    _sgMidnight(last.year, last.month, last.day + 1),
  );
}

DateTime _sgMidnight(int year, int month, int day) =>
    DateTime.utc(year, month, day).subtract(const Duration(hours: 8));

/// An event of the phone's HiCoach calendar, as `POST
/// /api/v1/calendar/phone/sync` sends and answers it. [key] is the server's
/// and is kept in the event's address (its URL field, [urlFor]): that field
/// goes to iCloud and back with the event, isn't one of the words the server
/// compares, and isn't the phone's own event id, which iCloud can change.
class HiCoachEvent {
  const HiCoachEvent({
    required this.key,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    this.location,
    this.notes,
  });

  factory HiCoachEvent.fromJson(Map<String, dynamic> json) => HiCoachEvent(
    key: json['key'] as String,
    title: json['title'] as String?,
    location: json['location'] as String?,
    notes: json['notes'] as String?,
    startsAt: DateTime.parse(json['starts_at'] as String),
    endsAt: DateTime.parse(json['ends_at'] as String),
  );

  final String key;
  final String? title;
  final String? location;
  final String? notes;
  final DateTime startsAt;
  final DateTime endsAt;

  Map<String, dynamic> toJson() => {
    'key': key,
    'title': title,
    'location': location,
    'notes': notes,
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt.toUtc().toIso8601String(),
  };

  /// `hicoach://event/KEY`, the address that carries [key].
  static String urlFor(String key) => 'hicoach://event/$key';

  /// The key in an event's address; null for an address HiCoach didn't
  /// give.
  static String? keyIn(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || uri.scheme != 'hicoach' || uri.host != 'event') {
      return null;
    }
    final key = uri.pathSegments.singleOrNull;
    return key == null || key.isEmpty ? null : key;
  }
}

/// What the server answers a sync: make the HiCoach calendar again (empty,
/// after deleting every one there is), write [put] and take [remove] away.
class SyncAnswer {
  const SyncAnswer({
    this.makeCalendar = false,
    this.put = const [],
    this.remove = const [],
  });

  factory SyncAnswer.fromJson(Map<String, dynamic> json) => SyncAnswer(
    makeCalendar: json['make_calendar'] as bool,
    put: [
      for (final e in json['put'] as List)
        HiCoachEvent.fromJson(e as Map<String, dynamic>),
    ],
    remove: [for (final k in json['remove'] as List) k as String],
  );

  final bool makeCalendar;
  final List<HiCoachEvent> put;
  final List<String> remove;
}

/// The phone's calendars (Apple Calendar through EventKit, slice 9). The one
/// place the app reaches them: [IosPhoneCalendar] on an iPhone,
/// [NoPhoneCalendar] in the browser, on Android and in tests that don't
/// fake it.
abstract class PhoneCalendar {
  /// False where there is no Apple Calendar: nothing else is ever asked.
  bool get available;

  /// What iOS allows now.
  Future<CalendarAccess> access();

  /// iOS's own question, for full access; what it allows after.
  Future<CalendarAccess> ask();

  /// The phone's calendars, the default one marked.
  Future<List<PhoneCalendarInfo>> calendars();

  /// The times the person is busy in the [chosen] calendars from [from] to
  /// [to] ([busySpansFrom]).
  Future<List<BusySpan>> busySpans(
    Set<String> chosen, {
    required DateTime from,
    required DateTime to,
  });

  /// Whether the phone has its HiCoach calendar; with [make], it makes one
  /// when there is none.
  Future<bool> findHiCoachCalendar({bool make = false});

  /// The events HiCoach gave a key, in the HiCoach calendar from [from] to
  /// [to].
  Future<List<HiCoachEvent>> hicoachEvents({
    required DateTime from,
    required DateTime to,
  });

  /// Does what the server answered: with [SyncAnswer.makeCalendar] every
  /// HiCoach calendar is deleted and a new one made; each of
  /// [SyncAnswer.put] is written (over the event with its key, looked for
  /// from [from] to [to]) and each key of [SyncAnswer.remove] taken away.
  Future<void> apply(
    SyncAnswer answer, {
    required DateTime from,
    required DateTime to,
  });

  /// Whether the HiCoach calendar holds an event the person added themself,
  /// which goes with the calendar. Null when the phone doesn't say.
  /// shortcut: two years either way, EventKit's most in one question; ask for
  /// more years if people keep older or later events there.
  Future<bool?> holdsOwnEvents();

  /// Deletes every HiCoach calendar on the phone. With [keptOnly], only one
  /// this iPhone knows by its id as HiCoach's: with the same iCloud on two
  /// iPhones, one found by its title can be the other iPhone's.
  Future<void> removeHiCoachCalendar({bool keptOnly = false});
}

/// No Apple Calendar here: [available] is false and nothing is read.
class NoPhoneCalendar implements PhoneCalendar {
  const NoPhoneCalendar();

  @override
  bool get available => false;

  @override
  Future<CalendarAccess> access() async => CalendarAccess.refused;

  @override
  Future<CalendarAccess> ask() => access();

  @override
  Future<List<PhoneCalendarInfo>> calendars() async => const [];

  @override
  Future<List<BusySpan>> busySpans(
    Set<String> chosen, {
    required DateTime from,
    required DateTime to,
  }) async => const [];

  @override
  Future<bool> findHiCoachCalendar({bool make = false}) async => false;

  @override
  Future<List<HiCoachEvent>> hicoachEvents({
    required DateTime from,
    required DateTime to,
  }) async => const [];

  @override
  Future<void> apply(
    SyncAnswer answer, {
    required DateTime from,
    required DateTime to,
  }) async {}

  @override
  Future<bool?> holdsOwnEvents() async => null;

  @override
  Future<void> removeHiCoachCalendar({bool keptOnly = false}) async {}
}

/// Apple Calendar on an iPhone, through EventKit in `ios/Runner/
/// AppDelegate.swift` (the channel `com.app.hiCoach/calendar`). Times cross
/// the channel as milliseconds since 1970.
class IosPhoneCalendar implements PhoneCalendar {
  const IosPhoneCalendar();

  static const channel = MethodChannel('com.app.hiCoach/calendar');

  static const _access = {
    'not_asked': CalendarAccess.notAsked,
    'refused': CalendarAccess.refused,
    'add_only': CalendarAccess.addOnly,
    'full': CalendarAccess.full,
  };

  static int _ms(DateTime t) => t.millisecondsSinceEpoch;

  static DateTime _time(Object? ms) =>
      DateTime.fromMillisecondsSinceEpoch((ms! as num).toInt(), isUtc: true);

  @override
  bool get available => true;

  @override
  Future<CalendarAccess> access() async =>
      _access[await channel.invokeMethod<String>('access')] ??
      CalendarAccess.refused;

  @override
  Future<CalendarAccess> ask() async =>
      _access[await channel.invokeMethod<String>('ask')] ??
      CalendarAccess.refused;

  @override
  Future<List<PhoneCalendarInfo>> calendars() async => [
    for (final c in await channel.invokeListMethod<Map>('calendars') ?? [])
      PhoneCalendarInfo(
        id: c['id'] as String,
        title: c['title'] as String,
        isDefault: c['default'] == true,
        hicoach: c['hicoach'] == true,
      ),
  ];

  @override
  Future<List<BusySpan>> busySpans(
    Set<String> chosen, {
    required DateTime from,
    required DateTime to,
  }) async {
    final hicoach = {
      for (final c in await calendars())
        if (c.hicoach) c.id,
    };
    final asked = chosen.difference(hicoach);
    if (asked.isEmpty) return const [];
    final events = await channel.invokeListMethod<Map>('events', {
      'calendars': asked.toList(),
      'from': _ms(from),
      'to': _ms(to),
    });
    return busySpansFrom(
      [
        for (final e in events ?? const <Map>[])
          PhoneEvent(
            calendarId: e['calendar'] as String,
            startsAt: _time(e['starts_at']),
            endsAt: _time(e['ends_at']),
            allDay: e['all_day'] == true,
            free: e['free'] == true,
            busy: e['busy'] == true || e['out_of_office'] == true,
            declined: e['declined'] == true,
            cancelled: e['cancelled'] == true,
          ),
      ],
      chosen: asked,
      hicoach: hicoach,
    );
  }

  @override
  Future<bool> findHiCoachCalendar({bool make = false}) async =>
      await channel.invokeMethod<bool>('findHiCoachCalendar', {'make': make}) ??
      false;

  @override
  Future<List<HiCoachEvent>> hicoachEvents({
    required DateTime from,
    required DateTime to,
  }) async {
    final events = await channel.invokeListMethod<Map>('hicoachEvents', {
      'from': _ms(from),
      'to': _ms(to),
    });
    return [
      for (final e in events ?? const <Map>[])
        if (HiCoachEvent.keyIn(e['url'] as String?) case final key?)
          HiCoachEvent(
            key: key,
            title: e['title'] as String?,
            location: e['location'] as String?,
            notes: e['notes'] as String?,
            startsAt: _time(e['starts_at']),
            endsAt: _time(e['ends_at']),
          ),
    ];
  }

  @override
  Future<void> apply(
    SyncAnswer answer, {
    required DateTime from,
    required DateTime to,
  }) => channel.invokeMethod<void>('apply', {
    'make_calendar': answer.makeCalendar,
    'put': [
      for (final e in answer.put)
        {
          'url': HiCoachEvent.urlFor(e.key),
          'title': e.title,
          'location': e.location,
          'notes': e.notes,
          'starts_at': _ms(e.startsAt),
          'ends_at': _ms(e.endsAt),
        },
    ],
    'remove': [for (final key in answer.remove) HiCoachEvent.urlFor(key)],
    'from': _ms(from),
    'to': _ms(to),
  });

  @override
  Future<bool?> holdsOwnEvents() =>
      channel.invokeMethod<bool>('holdsOwnEvents');

  @override
  Future<void> removeHiCoachCalendar({bool keptOnly = false}) => channel
      .invokeMethod<void>('removeHiCoachCalendar', {'kept_only': keptOnly});
}

/// EventKit on an iPhone app; [NoPhoneCalendar] in the browser (which never
/// reaches EventKit) and on Android, whose calendars are Google accounts.
PhoneCalendar phoneCalendarFor({
  required bool web,
  required TargetPlatform platform,
}) => !web && platform == TargetPlatform.iOS
    ? const IosPhoneCalendar()
    : const NoPhoneCalendar();

final phoneCalendarProvider = Provider<PhoneCalendar>(
  (ref) => phoneCalendarFor(
    web: ref.watch(isWebProvider),
    platform: defaultTargetPlatform,
  ),
);
