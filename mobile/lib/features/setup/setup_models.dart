import '../../core/models/json_fields.dart';
import '../links/group_class_models.dart' show ratesBySize;

/// The set-up path (`GET /api/v1/coach/setup`, and `setup` on Home): six
/// steps in order and which are done. The API words every line; the app only
/// shows them.
class SetupProgress {
  const SetupProgress({
    required this.doneCount,
    required this.total,
    required this.label,
    required this.complete,
    required this.nextStep,
    required this.steps,
    this.title = 'Get set up',
    this.toBook,
  });

  /// "Get set up", or "Finish your move" for a coach who moved from
  /// the old one.
  final String title;
  final int doneCount;
  final int total;

  /// "2 of 6 done".
  final String label;
  final bool complete;

  /// The key of the first step not done, or null when every step is.
  final String? nextStep;
  final List<SetupStep> steps;

  /// What is missing before students can book, or null when they can.
  final ToBook? toBook;

  /// The step to offer now: the first not done that the coach didn't skip, or
  /// null with only skipped ones left.
  SetupStep? nextAfter(Set<String> skipped) => complete
      ? null
      : steps.where((s) => !s.done && !skipped.contains(s.key)).firstOrNull;

  factory SetupProgress.fromJson(Map<String, dynamic> json) => SetupProgress(
    doneCount: jsonInt(json, 'done_count'),
    total: jsonInt(json, 'total'),
    label: jsonString(json, 'label'),
    complete: jsonBool(json, 'complete'),
    nextStep: jsonOptString(json, 'next_step'),
    steps: jsonList(json, 'steps', SetupStep.fromJson),
    title: jsonOptString(json, 'title') ?? 'Get set up',
    toBook: ToBook.maybe(json),
  );
}

/// What a coach still has to set before students can book on their page.
class ToBook {
  const ToBook({required this.step, required this.title, required this.line});

  /// The set-up step to do now: `sport`, `rate` or `hours`.
  final String step;

  /// "Set your rate so students can book".
  final String title;

  /// "Students can't book on this page yet. Still to add: your rate."
  final String line;

  /// Null when students can book, and from an API that doesn't send it yet.
  static ToBook? maybe(Map<String, dynamic> json) => switch (json['to_book']) {
    final Map<String, dynamic> j => ToBook(
      step: jsonString(j, 'step'),
      title: jsonString(j, 'title'),
      line: jsonString(j, 'line'),
    ),
    _ => null,
  };
}

class SetupStep {
  const SetupStep({
    required this.key,
    required this.title,
    required this.line,
    required this.done,
  });

  /// `account`, `sport`, `photo_video`, `rate`, `hours` or `invite`, and
  /// `bank_account` for a coach who moved from the old app.
  final String key;
  final String title;
  final String line;
  final bool done;

  factory SetupStep.fromJson(Map<String, dynamic> json) => SetupStep(
    key: jsonString(json, 'key'),
    title: jsonString(json, 'title'),
    line: jsonString(json, 'line'),
    done: jsonBool(json, 'done'),
  );
}

/// The sports the coach teaches and HiCoach's others (`GET
/// /api/v1/coach/sports`).
class CoachSports {
  const CoachSports({required this.sports, required this.choices});

  final List<CoachSport> sports;
  final List<SportChoice> choices;

  factory CoachSports.fromJson(Map<String, dynamic> json) => CoachSports(
    sports: jsonList(json, 'sports', CoachSport.fromJson),
    choices: jsonList(json, 'choices', SportChoice.fromJson),
  );
}

class CoachSport {
  const CoachSport({
    required this.id,
    required this.sportId,
    required this.name,
    required this.hourlyRateCents,
    required this.rateLabel,
    this.classRates = const {},
  });

  /// The coach's sport (for PATCH and DELETE).
  final String id;
  final String sportId;
  final String name;

  /// Null while it waits for the Rate step.
  final int? hourlyRateCents;

  /// "S$80 an hour", or null with no rate.
  final String? rateLabel;

  /// The usual hourly rate in cents for each student of a group class, by how
  /// many are in it, from 2 up; empty until the coach sets them.
  final Map<int, int> classRates;

  factory CoachSport.fromJson(Map<String, dynamic> json) => CoachSport(
    id: jsonString(json, 'id'),
    sportId: jsonString(json, 'sport_id'),
    name: jsonString(json, 'name'),
    hourlyRateCents: jsonOptInt(json, 'hourly_rate_cents'),
    rateLabel: jsonOptString(json, 'rate_label'),
    // A server from before usual class rates does not send them.
    classRates: json['class_rates'] == null
        ? const {}
        : ratesBySize(json, 'class_rates'),
  );
}

class SportChoice {
  const SportChoice({required this.id, required this.name});

  final String id;
  final String name;

  factory SportChoice.fromJson(Map<String, dynamic> json) =>
      SportChoice(id: jsonString(json, 'id'), name: jsonString(json, 'name'));
}

/// The weekly hours (`GET /api/v1/coach/weekly_hours`): seven days, Monday
/// first.
class WeeklyHours {
  const WeeklyHours({
    required this.days,
    required this.line,
    required this.calendarConnected,
    this.otherDates = const [],
  });

  final List<HoursDay> days;

  /// Dates still to come with hours of their own, from the old app.
  final List<OtherHours> otherDates;

  /// "Students book lessons inside these times. Tap a day to change
  /// it, or to use its hours on other days."
  final String line;
  final bool calendarConnected;

  factory WeeklyHours.fromJson(Map<String, dynamic> json) => WeeklyHours(
    days: jsonList(json, 'days', HoursDay.fromJson),
    line: jsonString(json, 'line'),
    calendarConnected: jsonBool(json, 'calendar_connected'),
    otherDates: jsonList(json, 'other_dates', OtherHours.fromJson),
  );

  /// Whether [other] days have the same hours.
  bool sameHours(List<HoursDay> other) =>
      '${toBody()}' ==
      '${WeeklyHours(days: other, line: line, calendarConnected: calendarConnected).toBody()}';

  /// The PUT body for the whole week.
  Map<String, dynamic> toBody() => {
    'days': [
      for (final d in days)
        {
          'weekday': d.weekday,
          'blocks': [
            for (final b in d.blocks) {'starts': b.starts, 'ends': b.ends},
          ],
        },
    ],
  };
}

class HoursDay {
  const HoursDay({
    required this.weekday,
    required this.name,
    required this.blocks,
    required this.line,
  });

  /// 1 (Monday) to 7 (Sunday).
  final int weekday;

  /// "Mon".
  final String name;
  final List<HoursBlock> blocks;

  /// "Day off" for a day with no hours, else null.
  final String? line;

  HoursDay withBlocks(List<HoursBlock> blocks) => HoursDay(
    weekday: weekday,
    name: name,
    blocks: blocks,
    line: blocks.isEmpty ? 'Day off' : null,
  );

  factory HoursDay.fromJson(Map<String, dynamic> json) => HoursDay(
    weekday: jsonInt(json, 'weekday'),
    name: jsonString(json, 'name'),
    blocks: jsonList(json, 'blocks', HoursBlock.fromJson),
    line: jsonOptString(json, 'line'),
  );
}

/// A date with hours of its own in place of the usual ones: "Mon 1 Feb",
/// "9:00 am – 10:00 am".
class OtherHours {
  const OtherHours({
    required this.date,
    required this.name,
    required this.hours,
  });

  /// "2027-02-01".
  final String date;
  final String name;
  final String hours;

  factory OtherHours.fromJson(Map<String, dynamic> json) => OtherHours(
    date: jsonString(json, 'date'),
    name: jsonString(json, 'name'),
    hours: jsonString(json, 'hours'),
  );
}

/// One stretch of a day's hours. [starts] and [ends] are "HH:MM", on the hour
/// or half hour; [ends] may be "24:00".
class HoursBlock {
  const HoursBlock({
    required this.starts,
    required this.ends,
    required this.label,
  });

  final String starts;
  final String ends;

  /// "7:00 am – 10:00 am".
  final String label;

  /// Minutes after midnight.
  int get startMinute => hoursMinute(starts);
  int get endMinute => hoursMinute(ends);

  factory HoursBlock.fromMinutes(int start, int end) => HoursBlock(
    starts: hoursWire(start),
    ends: hoursWire(end),
    label: '${hoursLabel(start)} – ${hoursLabel(end)}',
  );

  factory HoursBlock.fromJson(Map<String, dynamic> json) => HoursBlock(
    starts: jsonString(json, 'starts'),
    ends: jsonString(json, 'ends'),
    label: jsonString(json, 'label'),
  );
}

/// "07:30" as minutes after midnight.
int hoursMinute(String wire) {
  final parts = wire.split(':');
  if (parts.length != 2) throw FormatException('not a time: $wire');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

/// Minutes after midnight as the API's "HH:MM".
String hoursWire(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:'
    '${(minute % 60).toString().padLeft(2, '0')}';

/// Minutes after midnight as people read them: "7:00 am", "12:30 pm",
/// "12:00 am" for midnight at either end.
String hoursLabel(int minute) {
  final h = (minute ~/ 60) % 24;
  final m = (minute % 60).toString().padLeft(2, '0');
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$m ${h < 12 ? 'am' : 'pm'}';
}
