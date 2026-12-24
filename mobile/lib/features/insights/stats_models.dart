import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/models/json_fields.dart';
import 'earnings_models.dart';

/// The answer of `GET /api/v1/coach/stats` (docs/api/README.md), parsed
/// strictly: a missing key or a wrong type is a [FormatException]. The server
/// works out every figure and writes every line shown.
class StatsPage {
  const StatsPage({
    required this.head,
    required this.hours,
    required this.rest,
    required this.busyHours,
    required this.lessons,
    required this.lessonsNote,
    required this.bookingPage,
    required this.students,
    required this.weather,
    required this.contacts,
  });

  final PeriodHead head;
  final HoursUsed hours;

  /// The rest of this month; null when the period is over.
  final HoursUsed? rest;

  /// Null before any open hour has passed.
  final BusyHours? busyHours;
  final List<({String label, String line})> lessons;
  final String? lessonsNote;
  final PageVisits bookingPage;

  /// Null when no one had a lesson in the period.
  final StudentMix? students;

  /// Null when weather took nothing.
  final WeatherHours? weather;
  final List<StudentContact> contacts;

  factory StatsPage.fromJson(Map<String, dynamic> json) {
    try {
      final lessons = json['lessons']! as Map<String, dynamic>;
      return StatsPage(
        head: PeriodHead.fromJson(json),
        hours: HoursUsed.fromJson(json['hours']! as Map<String, dynamic>),
        rest: switch (json['rest'] as Map<String, dynamic>?) {
          null => null,
          final r => HoursUsed.fromJson(r),
        },
        busyHours: switch (json['busy_hours'] as Map<String, dynamic>?) {
          null => null,
          final b => BusyHours.fromJson(b),
        },
        lessons: [
          for (final r in _list(lessons['rows']))
            (label: r['label']! as String, line: r['line']! as String),
        ],
        lessonsNote: lessons['note'] as String?,
        bookingPage: PageVisits.fromJson(
          json['booking_page']! as Map<String, dynamic>,
        ),
        students: switch (json['students'] as Map<String, dynamic>?) {
          null => null,
          final s => StudentMix.fromJson(s),
        },
        weather: switch (json['weather'] as Map<String, dynamic>?) {
          null => null,
          final w => WeatherHours.fromJson(w),
        },
        contacts: [
          for (final s in _list(json['contacts'])) StudentContact.fromJson(s),
        ],
      );
    } on TypeError catch (e) {
      throw FormatException('coach_stats: $e');
    }
  }
}

Iterable<Map<String, dynamic>> _list(Object? json) =>
    (json! as List).cast<Map<String, dynamic>>();

/// Open hours split into lessons, travel and free.
class HoursUsed {
  const HoursUsed({
    required this.title,
    required this.line,
    required this.parts,
    required this.note,
    this.setHours = false,
  });

  final String title;

  /// "64% taken"; null for the rest of a month, and when no hour was open.
  final String? line;
  final List<HoursPart> parts;

  /// "Your average month is 58%", or why there are no figures.
  final String? note;

  /// [note] sends the coach to set their weekly hours.
  final bool setHours;

  factory HoursUsed.fromJson(Map<String, dynamic> json) => HoursUsed(
    title: json['title']! as String,
    line: json['line'] as String?,
    parts: [
      for (final p in _list(json['parts']))
        HoursPart(
          key: p['key']! as String,
          label: p['label']! as String,
          line: p['line']! as String,
          percent: p['percent']! as int,
        ),
    ],
    note: json['note'] as String?,
    setHours: json['opens'] == 'weekly_hours',
  );
}

class HoursPart {
  const HoursPart({
    required this.key,
    required this.label,
    required this.line,
    required this.percent,
  });

  /// `lessons`, `travel` or `free`.
  final String key;
  final String label;

  /// "18 h".
  final String line;
  final int percent;
}

/// How often each open hour of the week was booked.
class BusyHours {
  const BusyHours({
    required this.note,
    required this.summary,
    required this.rows,
  });

  final String note;

  /// "Fullest on Saturday mornings, …"; null when nothing stands out.
  final String? summary;

  /// By time of day, each with Monday to Sunday; null where the coach is
  /// closed.
  final List<({String label, List<BusyHour?> cells})> rows;

  factory BusyHours.fromJson(Map<String, dynamic> json) => BusyHours(
    note: json['note']! as String,
    summary: json['summary'] as String?,
    rows: [
      for (final r in _list(json['rows']))
        (
          label: r['label']! as String,
          cells: [
            for (final cell in r['cells']! as List)
              switch (cell as Map<String, dynamic>?) {
                null => null,
                final c => BusyHour(c['level']! as int, c['line']! as String),
              },
          ],
        ),
    ],
  );
}

class BusyHour {
  const BusyHour(this.level, this.line);

  /// 0 (never booked) to 4 (always, or nearly).
  final int level;

  /// "Monday, 8 am to 10 am: booked 50% of the time".
  final String line;
}

/// Who opened the booking page, asked to book and booked; no rows when nobody
/// opened it.
class PageVisits {
  const PageVisits({required this.rows, required this.note});

  /// [percent] is the share of the views.
  final List<({String label, String? note, String line, int percent})> rows;
  final String note;

  factory PageVisits.fromJson(Map<String, dynamic> json) => PageVisits(
    rows: [
      for (final r in _list(json['rows']))
        (
          label: r['label']! as String,
          note: r['note'] as String?,
          line: r['line']! as String,
          percent: r['percent']! as int,
        ),
    ],
    note: json['note']! as String,
  );
}

/// The students of the period whose first lesson it was, and the others.
class StudentMix {
  const StudentMix({
    required this.fresh,
    required this.returning,
    required this.packages,
    this.note,
  });

  final int fresh;
  final int returning;

  /// Who isn't in the two numbers; null when everyone is.
  final String? note;

  /// "Packages bought again", "3 of 4"; null when no package was finished.
  final ({String label, String line, String note})? packages;

  factory StudentMix.fromJson(Map<String, dynamic> json) => StudentMix(
    fresh: json['new']! as int,
    returning: json['returning']! as int,
    note: json['note'] as String?,
    packages: switch (json['packages'] as Map<String, dynamic>?) {
      null => null,
      final p => (
        label: p['label']! as String,
        line: p['line']! as String,
        note: p['note']! as String,
      ),
    },
  );
}

/// What weather took, by time of day.
class WeatherHours {
  const WeatherHours({required this.note, required this.rows});

  /// "Jan 2026 to Dec 2026".
  final String note;

  /// [percent] is beside the largest amount.
  final List<
    ({String label, String note, String line, String lessons, int percent})
  >
  rows;

  factory WeatherHours.fromJson(Map<String, dynamic> json) => WeatherHours(
    note: json['note']! as String,
    rows: [
      for (final r in _list(json['rows']))
        (
          label: r['label']! as String,
          note: r['note']! as String,
          line: r['line']! as String,
          lessons: r['lessons']! as String,
          percent: r['percent']! as int,
        ),
    ],
  );
}

/// A student to get in touch with, and what about.
class StudentContact {
  const StudentContact({
    required this.name,
    required this.line,
    required this.sendPackage,
    required this.learnerId,
    required this.payerId,
  });

  final String name;

  /// "Last lesson 2 Nov", "2 h left in the package".
  final String line;

  /// Send them a package rather than a message.
  final bool sendPackage;
  final String? learnerId;

  /// Who the chat is with.
  final String payerId;

  factory StudentContact.fromJson(Map<String, dynamic> json) => StudentContact(
    name: json['name']! as String,
    line: json['line']! as String,
    sendPackage: json['action'] == 'send_package',
    learnerId: json['learner_id'] as String?,
    payerId: json['payer_id']! as String,
  );
}

/// One period of "Stats" (null is this month); dropped when the screen is
/// left.
final statsPageProvider = FutureProvider.autoDispose.family<StatsPage, String?>(
  retry: (_, _) => null,
  (ref, period) async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/stats', query: {'period': ?period});
    return readAnswer(() => StatsPage.fromJson(json));
  },
);
