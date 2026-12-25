import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import 'lesson_details.dart';
import 'series_scope_sheet.dart';

/// What is at a time the picker lists. Only `free` can be sent.
enum SlotState {
  free('free'),
  lesson('lesson'),
  series('series'),
  busy('busy'),
  holiday('holiday'),

  /// The lesson being moved, at its own time.
  current('current');

  const SlotState(this.wire);
  final String wire;

  static SlotState fromWire(String value) {
    for (final v in values) {
      if (v.wire == value) return v;
    }
    throw FormatException('Unknown slot state "$value"');
  }
}

/// A later week of a series change whose new time is taken.
class TakenWeek {
  const TakenWeek({required this.date, required this.line});

  /// The week's usual date (midnight UTC of the Singapore date).
  final DateTime date;

  /// "Sun 20 Dec is taken".
  final String line;

  factory TakenWeek.fromJson(Map<String, dynamic> json) =>
      TakenWeek(date: jsonDate(json, 'date'), line: jsonString(json, 'line'));
}

/// One start time on a day of the picker. Every sentence is the backend's.
class RescheduleSlot {
  const RescheduleSlot({
    required this.startsAt,
    required this.endsAt,
    required this.state,
    required this.learnerName,
    required this.line,
    required this.button,
    required this.takenWeeks,
    required this.scopeLine,
  });

  final DateTime startsAt;
  final DateTime endsAt;
  final SlotState state;
  final String? learnerName;

  /// What takes the slot, shown under it ("Priya Lim", "Ravi Nair's weekly lesson");
  /// null when the API says nothing (free, busy, holiday, the lesson's own
  /// time).
  final String? line;

  /// The primary button for a free slot ("Send Sun 13 Dec, 9:00 am to Lisa").
  final String? button;

  /// Series changes only: the later weeks that clash with this time.
  final List<TakenWeek> takenWeeks;

  /// All-later changes only: the line to show once the slot is chosen.
  final String? scopeLine;

  bool get isFree => state == SlotState.free;

  /// The time as the API takes it back: Singapore time with its offset.
  String get startsAtWire => sgWire(startsAt);

  factory RescheduleSlot.fromJson(Map<String, dynamic> json) => RescheduleSlot(
    startsAt: jsonInstant(json, 'starts_at'),
    endsAt: jsonInstant(json, 'ends_at'),
    state: SlotState.fromWire(jsonString(json, 'state')),
    learnerName: jsonOptString(json, 'learner_name'),
    line: jsonOptString(json, 'line'),
    // The week picker's slots have no button (nothing is sent from them).
    button: json.containsKey('button') ? jsonOptString(json, 'button') : null,
    // A one-lesson picker leaves these two out.
    takenWeeks: json.containsKey('taken_weeks')
        ? jsonList(json, 'taken_weeks', TakenWeek.fromJson)
        : const [],
    scopeLine: json.containsKey('scope_line')
        ? jsonOptString(json, 'scope_line')
        : null,
  );
}

class NextFreeDay {
  const NextFreeDay({required this.date, required this.button});

  /// Midnight UTC of the Singapore date.
  final DateTime date;

  /// "Next free day: Mon 14 Dec".
  final String button;

  factory NextFreeDay.fromJson(Map<String, dynamic> json) => NextFreeDay(
    date: jsonDate(json, 'date'),
    button: jsonString(json, 'button'),
  );
}

class PickerDay {
  const PickerDay({
    required this.date,
    required this.dayOff,
    required this.holiday,
    required this.hoursLine,
    required this.slots,
    required this.noFreeLine,
    required this.nextFree,
  });

  /// Midnight UTC of the Singapore date.
  final DateTime date;
  final bool dayOff;

  /// In one of the coach's holidays, whatever their hours that weekday: it is
  /// said once, for the day, and [slots] is empty.
  final bool holiday;

  /// Why no time can be picked that day, in a word or two; null when one may.
  String? get offWord => holiday
      ? 'Holiday'
      : dayOff
      ? 'Day off'
      : null;

  /// "Your Sunday hours: 7:00 am – 11:00 am"; null on a day off.
  final String? hoursLine;
  final List<RescheduleSlot> slots;

  /// "No free times on Sun 13 Dec." when the day has hours and nothing free.
  final String? noFreeLine;
  final NextFreeDay? nextFree;

  factory PickerDay.fromJson(Map<String, dynamic> json) {
    // The week picker's days have no next free day.
    final next = json.containsKey('next_free')
        ? jsonOptMap(json, 'next_free')
        : null;
    // Newer than the rest: a backend from before it sends none.
    final holiday = json.containsKey('holiday') && jsonBool(json, 'holiday');
    return PickerDay(
      date: jsonDate(json, 'date'),
      dayOff: jsonBool(json, 'day_off'),
      holiday: holiday,
      hoursLine: jsonOptString(json, 'hours_line'),
      slots: holiday
          ? const []
          : jsonList(json, 'slots', RescheduleSlot.fromJson),
      noFreeLine: jsonOptString(json, 'no_free_line'),
      nextFree: next == null ? null : NextFreeDay.fromJson(next),
    );
  }
}

/// The answer of `GET /api/v1/coach/lessons/:id/reschedule_options`
/// (docs/api/README.md), parsed strictly. The app shows the slots and lines as
/// given and never works out which times are free.
class RescheduleOptions {
  const RescheduleOptions({
    required this.lesson,
    required this.scope,
    required this.scopeLine,
    required this.pendingLine,
    required this.lengthLine,
    required this.days,
    required this.nextFreeDate,
  });

  final LessonCard lesson;
  final RescheduleScope scope;

  /// "The weekly lesson stays on Saturdays at 11:00 am."; null for a one-off lesson.
  final String? scopeLine;

  /// "Lisa gets the new time to accept. Until Lisa accepts, ..."
  final String pendingLine;

  /// "1-hour lessons".
  final String lengthLine;
  final List<PickerDay> days;

  /// The coach has set no weekly hours: they repeat, so a whole week of days
  /// off means none at all.
  bool get noHours => days.length == 7 && days.every((d) => d.dayOff);

  /// When none of the days has a free time, the first later date that has one.
  final DateTime? nextFreeDate;

  factory RescheduleOptions.fromJson(Map<String, dynamic> json) =>
      RescheduleOptions(
        lesson: LessonCard.fromJson(jsonMap(json, 'lesson')),
        scope: RescheduleScope.fromWire(jsonString(json, 'scope')),
        scopeLine: jsonOptString(json, 'scope_line'),
        pendingLine: jsonString(json, 'pending_line'),
        lengthLine: jsonString(json, 'length_line'),
        days: jsonList(json, 'days', PickerDay.fromJson),
        nextFreeDate: jsonOptDate(json, 'next_free_date'),
      );
}

/// A free time the API suggests for one taken week of a series change.
class WeekSuggestion {
  const WeekSuggestion({
    required this.startsAt,
    required this.endsAt,
    required this.label,
  });

  final DateTime startsAt;
  final DateTime endsAt;

  /// "Sun 20 Dec, 8:00 am".
  final String label;

  factory WeekSuggestion.fromJson(Map<String, dynamic> json) => WeekSuggestion(
    startsAt: jsonInstant(json, 'starts_at'),
    endsAt: jsonInstant(json, 'ends_at'),
    label: jsonString(json, 'label'),
  );
}

/// The answer of `GET /api/v1/coach/lessons/:id/week_options`: another time
/// for one taken week of a series change. The suggestions are the API's, then
/// the week's seven days with any free time.
class WeekOptions {
  const WeekOptions({
    required this.date,
    required this.title,
    required this.suggestions,
    required this.days,
  });

  /// The week's usual date (midnight UTC of the Singapore date).
  final DateTime date;

  /// "Another time for Sun 20 Dec".
  final String title;
  final List<WeekSuggestion> suggestions;
  final List<PickerDay> days;

  factory WeekOptions.fromJson(Map<String, dynamic> json) => WeekOptions(
    date: jsonDate(json, 'date'),
    title: jsonString(json, 'title'),
    suggestions: jsonList(json, 'suggestions', WeekSuggestion.fromJson),
    days: jsonList(json, 'days', PickerDay.fromJson),
  );
}

/// What the week picker asks the API for.
typedef WeekQuery = ({
  String lessonId,
  SeriesScope scope,
  String? untilOn,
  String date,
  String startsAt,
});

/// The other times of one taken week. Dropped when its sheet closes.
final weekOptionsProvider = FutureProvider.autoDispose
    .family<WeekOptions, WeekQuery>((ref, q) async {
      final json = await ref
          .watch(apiClientProvider)
          .get(
            '/api/v1/coach/lessons/${q.lessonId}/week_options',
            query: {
              'scope': q.scope.wire,
              'until_on': ?q.untilOn,
              'date': q.date,
              'starts_at': q.startsAt,
            },
          );
      return WeekOptions.fromJson(json);
    });

/// An instant as the API takes it back: Singapore time with its offset.
String sgWire(DateTime instant) {
  final s = SgFormat.toSingapore(instant);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${s.year.toString().padLeft(4, '0')}-${two(s.month)}-${two(s.day)}'
      'T${two(s.hour)}:${two(s.minute)}:${two(s.second)}+08:00';
}

/// `YYYY-MM-DD` of a date held as midnight UTC (or any DateTime's own fields).
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// What the picker asks the API for: [from] is a `YYYY-MM-DD` date (null: the
/// API starts today); [untilOn] only for scope `until`.
typedef RescheduleQuery = ({
  String lessonId,
  SeriesScope scope,
  String? untilOn,
  String? from,
});

/// One page (seven days) of the picker. Dropped when the screen is left;
/// reload with `ref.invalidate`.
final rescheduleOptionsProvider = FutureProvider.autoDispose
    .family<RescheduleOptions, RescheduleQuery>((ref, q) async {
      final json = await ref
          .watch(apiClientProvider)
          .get(
            '/api/v1/coach/lessons/${q.lessonId}/reschedule_options',
            query: {
              'scope': q.scope.wire,
              'until_on': ?q.untilOn,
              'from': ?q.from,
            },
          );
      return RescheduleOptions.fromJson(json);
    });
