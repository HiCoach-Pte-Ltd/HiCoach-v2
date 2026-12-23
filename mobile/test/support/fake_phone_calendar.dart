import 'dart:async';

import 'package:hi_coach/core/calendar/phone_calendar.dart';

/// The iPhone's calendars, faked: Apple Calendar with [allows] (full unless
/// set), the calendars in [calendars] (one default "Home" unless set), the
/// events of the person's own calendars in [events], and a HiCoach calendar
/// holding [hicoach] (null: there is none). It keeps what the app asked of it.
class FakePhoneCalendar implements PhoneCalendar {
  FakePhoneCalendar({
    this.allows = CalendarAccess.full,
    this.answerWhenAsked = CalendarAccess.full,
    List<PhoneCalendarInfo>? calendars,
    List<PhoneEvent>? events,
    this.hicoach,
  }) : own =
           calendars ??
           const [
             PhoneCalendarInfo(id: 'home', title: 'Home', isDefault: true),
           ],
       events = events ?? [];

  /// The id of the HiCoach calendar, while there is one.
  static const hicoachId = 'hicoach';

  CalendarAccess allows;
  final CalendarAccess answerWhenAsked;
  final List<PhoneCalendarInfo> own;
  final List<PhoneEvent> events;

  /// The HiCoach calendar's events by key; null when there is no calendar.
  Map<String, HiCoachEvent>? hicoach;

  /// Every call the app made, by name, in order.
  final calls = <String>[];

  /// The answers the app applied, in order.
  final applied = <SyncAnswer>[];

  /// How many HiCoach calendars were made, and how many times they were
  /// deleted.
  int made = 0;
  int removed = 0;

  /// EventKit refuses to delete the HiCoach calendar.
  bool removeFails = false;

  /// While set, [access] waits for it (a run still going).
  Completer<void>? hold;

  /// How many calls are going at once now, and the most there ever were.
  int _going = 0;
  int mostAtOnce = 0;

  Future<T> _call<T>(String name, FutureOr<T> Function() body) async {
    calls.add(name);
    _going++;
    if (_going > mostAtOnce) mostAtOnce = _going;
    try {
      return await body();
    } finally {
      _going--;
    }
  }

  @override
  bool get available => true;

  @override
  Future<CalendarAccess> access() => _call('access', () async {
    await hold?.future;
    return allows;
  });

  /// While set, [ask] waits for it (iOS's question still showing).
  Completer<void>? askHold;

  @override
  Future<CalendarAccess> ask() => _call('ask', () async {
    await askHold?.future;
    return allows = answerWhenAsked;
  });

  @override
  Future<List<PhoneCalendarInfo>> calendars() =>
      _call('calendars', () => _calendars);

  List<PhoneCalendarInfo> get _calendars => [
    ...own,
    if (hicoach != null)
      const PhoneCalendarInfo(id: hicoachId, title: 'HiCoach', hicoach: true),
  ];

  /// The calendars a busy-times read was last asked for.
  Set<String>? busyAskedFor;

  @override
  Future<List<BusySpan>> busySpans(
    Set<String> chosen, {
    required DateTime from,
    required DateTime to,
  }) => _call('busySpans', () {
    busyAskedFor = chosen;
    return busySpansFrom(
      events.where((e) => e.endsAt.isAfter(from) && e.startsAt.isBefore(to)),
      chosen: chosen,
      hicoach: {
        for (final c in _calendars)
          if (c.hicoach) c.id,
      },
    );
  });

  @override
  Future<bool> findHiCoachCalendar({bool make = false}) =>
      _call('findHiCoachCalendar', () {
        if (hicoach == null && make) _make();
        return hicoach != null;
      });

  void _make() {
    hicoach = {};
    made++;
  }

  @override
  Future<List<HiCoachEvent>> hicoachEvents({
    required DateTime from,
    required DateTime to,
  }) => _call('hicoachEvents', () => [...?hicoach?.values]);

  @override
  Future<void> apply(
    SyncAnswer answer, {
    required DateTime from,
    required DateTime to,
  }) => _call('apply', () {
    applied.add(answer);
    if (answer.makeCalendar) {
      if (hicoach != null) removed++;
      _make();
    }
    if (answer.put.isEmpty && answer.remove.isEmpty) return;
    if (hicoach == null) _make();
    for (final e in answer.put) {
      hicoach![e.key] = e;
    }
    answer.remove.forEach(hicoach!.remove);
  });

  /// The HiCoach calendar holds an event the person added; null: it can't tell.
  bool? ownEvents = false;

  @override
  Future<bool?> holdsOwnEvents() => _call('holdsOwnEvents', () => ownEvents);

  /// The HiCoach calendar here was made by another iPhone and came through
  /// iCloud: this one knows it only by its title.
  bool fromOtherIphone = false;

  @override
  Future<void> removeHiCoachCalendar({bool keptOnly = false}) =>
      _call('removeHiCoachCalendar', () {
        if (removeFails) throw StateError('EventKit refused');
        if (keptOnly && fromOtherIphone) return;
        if (hicoach != null) removed++;
        hicoach = null;
      });
}
