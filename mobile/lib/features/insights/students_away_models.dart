import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import 'earnings_models.dart';

/// The answer of `GET /api/v1/coach/students_away` (docs/api/README.md),
/// parsed strictly: a missing key or a wrong type is a [FormatException]. The
/// server works out every figure and writes every line shown.
class StudentsAway {
  const StudentsAway({
    required this.head,
    required this.label,
    required this.line,
    required this.lost,
    required this.note,
    required this.quietest,
    required this.selected,
    required this.weeks,
  });

  final PeriodHead head;

  /// "Lost to holidays in December", "-S$686.52", "9 lessons, 5 students".
  final String label;
  final String line;
  final bool lost;
  final String note;

  /// The week that loses the most; null when none loses any.
  final ({String startsOn, String label, String line})? quietest;

  /// The Monday of the week to open on.
  final String selected;
  final List<AwayWeek> weeks;

  factory StudentsAway.fromJson(Map<String, dynamic> json) {
    try {
      final summary = json['summary']! as Map<String, dynamic>;
      return StudentsAway(
        head: PeriodHead.fromJson(json),
        label: summary['label']! as String,
        line: summary['line']! as String,
        lost: AwayTone.of(summary['tone']) == AwayTone.lost,
        note: summary['note']! as String,
        quietest: switch (json['quietest'] as Map<String, dynamic>?) {
          null => null,
          final q => (
            startsOn: q['starts_on']! as String,
            label: q['label']! as String,
            line: q['line']! as String,
          ),
        },
        selected: json['selected']! as String,
        weeks: [for (final w in _list(json['weeks'])) AwayWeek.fromJson(w)],
      );
    } on TypeError catch (e) {
      throw FormatException('coach_students_away: $e');
    }
  }
}

Iterable<Map<String, dynamic>> _list(Object? json) =>
    (json! as List).cast<Map<String, dynamic>>();

/// How a day or week is coloured: money lost, nothing lost, or the coach's own
/// holiday.
enum AwayTone {
  lost,
  none,
  holiday;

  static AwayTone of(Object? json) =>
      values.asNameMap()[json! as String] ??
      (throw FormatException('coach_students_away: tone $json'));
}

class AwayWeek {
  const AwayWeek({
    required this.startsOn,
    required this.tone,
    required this.line,
    required this.days,
    required this.detail,
  });

  final String startsOn;
  final AwayTone tone;

  /// "-S$305", "None", or "Away" while the coach is.
  final String line;
  final List<AwayDay> days;
  final AwayDetail detail;

  factory AwayWeek.fromJson(Map<String, dynamic> json) => AwayWeek(
    startsOn: json['starts_on']! as String,
    tone: AwayTone.of(json['tone']),
    line: json['line']! as String,
    days: [for (final d in _list(json['days'])) AwayDay.fromJson(d)],
    detail: AwayDetail.fromJson(json['detail']! as Map<String, dynamic>),
  );
}

class AwayDay {
  const AwayDay({
    required this.date,
    required this.day,
    required this.faded,
    required this.today,
    required this.tone,
    required this.level,
    required this.students,
    required this.detail,
  });

  final String date;
  final int day;

  /// A day that is over, or of another month.
  final bool faded;
  final bool today;
  final AwayTone tone;

  /// 0, or 1 for one lesson lost and 2 for more.
  final int level;

  /// How many students miss a lesson that day.
  final int students;
  final AwayDetail detail;

  factory AwayDay.fromJson(Map<String, dynamic> json) => AwayDay(
    date: json['date']! as String,
    day: json['day']! as int,
    faded: json['past']! as bool || !(json['this_month']! as bool),
    today: json['today']! as bool,
    tone: AwayTone.of(json['tone']),
    level: json['level']! as int,
    students: json['students']! as int,
    detail: AwayDetail.fromJson(json['detail']! as Map<String, dynamic>),
  );
}

/// What tapping a day or week shows.
class AwayDetail {
  const AwayDetail({
    required this.title,
    required this.line,
    required this.note,
    required this.students,
    required this.stillOn,
    required this.takeOff,
  });

  final String title;
  final String line;
  final String? note;
  final List<AwayStudent> students;

  /// What the coach would give up by going away too.
  final ({String line, String? lessons})? stillOn;

  /// The dates to open "Set a holiday" with.
  final ({String label, String from, String to})? takeOff;

  factory AwayDetail.fromJson(Map<String, dynamic> json) => AwayDetail(
    title: json['title']! as String,
    line: json['line']! as String,
    note: json['note'] as String?,
    students: [
      for (final s in _list(json['students']))
        (
          name: s['name']! as String,
          dates: s['dates'] as String?,
          line: s['line']! as String,
          lessons: s['lessons']! as String,
        ),
    ],
    stillOn: switch (json['still_on'] as Map<String, dynamic>?) {
      null => null,
      final s => (line: s['line']! as String, lessons: s['lessons'] as String?),
    },
    takeOff: switch (json['take_off'] as Map<String, dynamic>?) {
      null => null,
      final t => (
        label: t['label']! as String,
        from: t['from']! as String,
        to: t['to']! as String,
      ),
    },
  );
}

/// [dates]: of the holiday; null once it has been removed.
typedef AwayStudent = ({
  String name,
  String? dates,
  String line,
  String lessons,
});

/// One month of "Students away" (null is this month); dropped when the screen
/// is left.
final studentsAwayProvider = FutureProvider.autoDispose
    .family<StudentsAway, String?>(retry: (_, _) => null, (ref, period) async {
      final json = await ref
          .watch(apiClientProvider)
          .get('/api/v1/coach/students_away', query: {'period': ?period});
      try {
        return StudentsAway.fromJson(json);
      } on FormatException {
        throw const ApiError(
          'unexpected_response',
          'The server sent something the app does not understand.',
          200,
        );
      }
    });
