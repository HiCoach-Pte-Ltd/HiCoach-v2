import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';
import '../home/earnings_trend.dart';

/// The answer of `GET /api/v1/coach/earnings` (docs/api/README.md), parsed
/// strictly: a missing key or a wrong type is a [FormatException]. The server
/// works out every figure and writes every amount shown as text.
class EarningsPage {
  const EarningsPage({
    required this.head,
    required this.headline,
    required this.figures,
    required this.trend,
    required this.average,
    required this.lost,
    required this.earnings,
    required this.everyoneElse,
    required this.cancelled,
    required this.cancelledNote,
    required this.packages,
    required this.packageLines,
    required this.nextMonth,
  });

  final PeriodHead head;
  final EarningsHeadline headline;
  final List<EarningsFigure> figures;
  final EarningsTrend trend;
  final AverageMonth? average;
  final LostEarnings lost;

  /// Top students: by what they brought the coach, with the rest together.
  final List<StudentRow> earnings;
  final StudentRow? everyoneElse;
  final List<StudentRow> cancelled;
  final String cancelledNote;
  final List<StudentRow> packages;

  /// "Alex: 6 of 10 hours in 5 weeks".
  final List<String> packageLines;
  final NextMonth? nextMonth;

  factory EarningsPage.fromJson(Map<String, dynamic> json) {
    try {
      final top = json['top_students']! as Map<String, dynamic>;
      final earnings = top['earnings']! as Map<String, dynamic>;
      final cancelled = top['cancelled']! as Map<String, dynamic>;
      final packages = top['packages']! as Map<String, dynamic>;
      final rest = earnings['everyone_else'] as Map<String, dynamic>?;
      final headline = json['headline']! as Map<String, dynamic>;
      return EarningsPage(
        head: PeriodHead.fromJson(json),
        headline: EarningsHeadline(
          label: headline['label']! as String,
          line: headline['line']! as String,
          moreLine: headline['more_line'] as String?,
        ),
        figures: [
          for (final f in _list(json['figures']))
            EarningsFigure(f['value']! as String, f['label']! as String),
        ],
        trend: EarningsTrend.fromJson(json['trend']! as Map<String, dynamic>),
        average: switch (json['average'] as Map<String, dynamic>?) {
          null => null,
          final a => AverageMonth(
            columns: (a['columns']! as List).cast<String>(),
            rows: [
              for (final r in _list(a['rows']))
                (
                  label: r['label']! as String,
                  values: (r['values']! as List).cast<String>(),
                ),
            ],
          ),
        },
        lost: LostEarnings.fromJson(json['lost']! as Map<String, dynamic>),
        earnings: [
          for (final r in _list(earnings['rows'])) StudentRow.of(r, 'cents'),
        ],
        everyoneElse: rest == null
            ? null
            : StudentRow.of({'name': 'Everyone else', ...rest}, 'cents'),
        cancelled: [
          for (final r in _list(cancelled['rows'])) StudentRow.of(r, 'percent'),
        ],
        cancelledNote: cancelled['note']! as String,
        packages: [
          for (final r in _list(packages['rows'])) StudentRow.of(r, 'days'),
        ],
        packageLines: (packages['lines']! as List).cast<String>(),
        nextMonth: switch (json['next_month'] as Map<String, dynamic>?) {
          null => null,
          final n => NextMonth(
            title: n['title']! as String,
            rows: [
              for (final r in _list(n['rows']))
                (label: r['label']! as String, line: r['line']! as String),
            ],
            note: n['note'] as String?,
            month: n['month']! as String,
          ),
        },
      );
    } on TypeError catch (e) {
      throw FormatException('coach_earnings: $e');
    }
  }
}

Iterable<Map<String, dynamic>> _list(Object? json) =>
    (json! as List).cast<Map<String, dynamic>>();

TrendPeriod? _link(Object? json) => switch (json as Map<String, dynamic>?) {
  null => null,
  final l => TrendPeriod(l['key']! as String, l['label']! as String),
};

/// The period an answer is for and the ones to go to from it: what Earnings
/// and Stats both start with.
class PeriodHead {
  const PeriodHead({
    required this.period,
    required this.title,
    required this.earlier,
    required this.later,
    required this.choices,
  });

  /// `2026-12`, `3m`, `12m`, `2026` or `all`.
  final String period;
  final String title;
  final TrendPeriod? earlier;
  final TrendPeriod? later;
  final List<TrendPeriod> choices;

  factory PeriodHead.fromJson(Map<String, dynamic> json) => PeriodHead(
    period: json['period']! as String,
    title: json['title']! as String,
    earlier: _link(json['earlier']),
    later: _link(json['later']),
    choices: [for (final c in _list(json['choices'])) _link(c)!],
  );
}

class EarningsHeadline {
  const EarningsHeadline({
    required this.label,
    required this.line,
    required this.moreLine,
  });

  final String label;
  final String line;

  /// "S$1,312.40 more expected"; null when the period is over.
  final String? moreLine;
}

class EarningsFigure {
  const EarningsFigure(this.value, this.label);

  final String value;
  final String label;
}

class AverageMonth {
  const AverageMonth({required this.columns, required this.rows});

  /// "Last 3", "All 11".
  final List<String> columns;
  final List<({String label, List<String> values})> rows;
}

/// What lessons that didn't happen would have brought.
class LostEarnings {
  const LostEarnings({
    required this.title,
    required this.months,
    required this.reasons,
    required this.lessons,
    this.classesLine,
  });

  final String title;

  /// For a coach with group classes in these months: that they aren't in here.
  final String? classesLine;

  /// Oldest first.
  final List<LostMonth> months;

  /// Every reason with something lost in [months], with the period's amount.
  final List<LostReason> reasons;

  /// The period's, the latest first.
  final List<LostLesson> lessons;

  factory LostEarnings.fromJson(Map<String, dynamic> json) => LostEarnings(
    title: json['title']! as String,
    classesLine: json['classes_line'] as String?,
    months: [
      for (final m in _list(json['months']))
        LostMonth(
          label: m['label']! as String,
          longLabel: m['long_label']! as String,
          cents: m['cents']! as int,
          byReason: (m['by_reason']! as Map).cast<String, int>(),
        ),
    ],
    reasons: [
      for (final r in _list(json['reasons']))
        LostReason(
          key: r['key']! as String,
          label: r['label']! as String,
          line: r['line']! as String,
          note: r['note'] as String?,
        ),
    ],
    lessons: [
      for (final l in _list(json['lessons']))
        LostLesson(
          lessonId: l['lesson_id'] as String?,
          when: l['when']! as String,
          learnerName: l['learner_name']! as String,
          reason: l['reason']! as String,
          line: l['line']! as String,
        ),
    ],
  );
}

class LostMonth {
  const LostMonth({
    required this.label,
    required this.longLabel,
    required this.cents,
    required this.byReason,
  });

  final String label;
  final String longLabel;
  final int cents;

  /// Cents by [LostReason.key].
  final Map<String, int> byReason;
}

class LostReason {
  const LostReason({
    required this.key,
    required this.label,
    required this.line,
    this.note,
  });

  final String key;
  final String label;
  final String line;

  /// Why it counts though the coach is paid; null for the other reasons, and
  /// from an API that doesn't send it yet.
  final String? note;
}

class LostLesson {
  const LostLesson({
    required this.lessonId,
    required this.when,
    required this.learnerName,
    required this.reason,
    required this.line,
  });

  /// Null for a week left out before its lesson was made.
  final String? lessonId;
  final String when;
  final String learnerName;
  final String reason;
  final String line;
}

/// One student in a ranking: [line] is what is shown, [size] (cents, percent
/// or days) how long the bar is beside the others.
class StudentRow {
  const StudentRow({
    required this.name,
    required this.line,
    required this.size,
    required this.percent,
    this.note,
  });

  final String name;
  final String line;
  final int size;

  /// The share of what all students brought the coach; null for packages.
  final int? percent;

  /// "2 lessons, about 17 km each" for travel, and "Last lesson Sat 5 Dec"
  /// when another row has the same name.
  final String? note;

  factory StudentRow.of(Map<String, dynamic> json, String size) => StudentRow(
    name: json['name']! as String,
    line: json['line']! as String,
    size: json[size]! as int,
    percent: json['percent'] as int?,
    note: json['note'] as String?,
  );
}

/// "January looks like S$1,944".
class NextMonth {
  const NextMonth({
    required this.title,
    required this.rows,
    required this.note,
    required this.month,
  });

  final String title;
  final List<({String label, String line})> rows;
  final String? note;

  /// "2027-01", for "Students away".
  final String month;
}

/// One period of "Earnings" (null is this month); dropped when the screen is
/// left.
final earningsPageProvider = FutureProvider.autoDispose
    .family<EarningsPage, String?>(retry: (_, _) => null, (ref, period) async {
      final json = await ref
          .watch(apiClientProvider)
          .get('/api/v1/coach/earnings', query: {'period': ?period});
      return readAnswer(() => EarningsPage.fromJson(json));
    });

/// Whether top students are drawn as a pie rather than bars, kept while the
/// app is open and the same login is signed in.
final topStudentsPieProvider = NotifierProvider<TopStudentsPie, bool>(
  TopStudentsPie.new,
);

class TopStudentsPie extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(
      sessionControllerProvider.select((s) => s is SignedIn ? s.user.id : null),
    );
    return false;
  }

  void show(bool pie) => state = pie;
}
