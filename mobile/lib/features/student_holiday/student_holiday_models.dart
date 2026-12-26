import '../../core/models/json_fields.dart';

/// A holiday the coach set for one student, for lessons with this coach only
/// (`GET /api/v1/coach/student_holidays`).
class StudentHoliday {
  const StudentHoliday({
    required this.id,
    required this.learnerId,
    required this.learnerName,
    required this.startsOn,
    required this.endsOn,
    required this.dates,
    required this.firstDayStays,
  });

  final String id;
  final String learnerId;
  final String learnerName;

  /// Midnight UTC of the Singapore date.
  final DateTime startsOn;
  final DateTime endsOn;

  /// "Sat 19 Dec – Sat 9 Jan", as the API writes it.
  final String dates;

  /// It has started: a change of dates keeps its first day.
  final bool firstDayStays;

  factory StudentHoliday.fromJson(Map<String, dynamic> j) => StudentHoliday(
    id: jsonString(j, 'id'),
    learnerId: jsonString(j, 'learner_id'),
    learnerName: jsonString(j, 'learner_name'),
    startsOn: jsonDate(j, 'starts_on'),
    endsOn: jsonDate(j, 'ends_on'),
    dates: jsonString(j, 'dates'),
    firstDayStays: jsonBool(j, 'first_day_stays'),
  );

  static List<StudentHoliday> listFromJson(Map<String, dynamic> j) =>
      jsonList(j, 'holidays', StudentHoliday.fromJson);
}

/// One thing the holiday does: "Sat 19 Dec, 11:00 am", "Cancelled. Nothing is
/// charged.". [charged] lines are a late cancellation.
class StudentHolidayLine {
  const StudentHolidayLine({
    required this.title,
    required this.detail,
    required this.charged,
  });

  final String title;
  final String detail;
  final bool charged;

  factory StudentHolidayLine.fromJson(Map<String, dynamic> j) =>
      StudentHolidayLine(
        title: jsonString(j, 'title'),
        detail: jsonString(j, 'detail'),
        charged: jsonBool(j, 'charged'),
      );
}

/// The review before a student's holiday is set, changed or removed. Every
/// sentence is the API's: `preview` sends [intro], `change_preview` sends
/// [introLines] and [rejoinLines].
class StudentHolidayReview {
  const StudentHolidayReview({
    required this.title,
    required this.introLines,
    required this.warning,
    required this.lines,
    required this.rejoinLines,
    required this.nothingLine,
    required this.resumeLines,
    required this.waiveLabel,
    required this.waiveDetail,
    required this.toldLine,
    required this.button,
    this.seen = const {},
    this.shown,
  });

  final String title;
  final List<String> introLines;
  final String? warning;
  final List<StudentHolidayLine> lines;
  final List<String> rejoinLines;
  final String? nothingLine;
  final List<String> resumeLines;

  /// The "Waive the late charges" switch; null when nothing would be charged.
  final String? waiveLabel;
  final String? waiveDetail;
  final String? toldLine;
  final String button;

  /// The dates the holiday had when this was worked out, to send back: changed
  /// by somebody since, nothing is done. Empty for a new holiday.
  final Map<String, String> seen;

  /// What this review says, to send back: when it would do something else by
  /// now, nothing is done (`shown_changed`).
  final String? shown;

  factory StudentHolidayReview.fromJson(Map<String, dynamic> j) {
    final waive = jsonOptMap(j, 'waive');
    final intro = j.containsKey('intro') ? jsonOptString(j, 'intro') : null;
    return StudentHolidayReview(
      title: jsonString(j, 'title'),
      introLines: [
        ?intro,
        if (j.containsKey('intro_lines')) ...jsonStrings(j, 'intro_lines'),
      ],
      warning: jsonOptString(j, 'warning'),
      lines: jsonList(j, 'lines', StudentHolidayLine.fromJson),
      rejoinLines: j.containsKey('rejoin_lines')
          ? jsonStrings(j, 'rejoin_lines')
          : const [],
      nothingLine: jsonOptString(j, 'nothing_line'),
      resumeLines: jsonStrings(j, 'resume_lines'),
      waiveLabel: waive == null ? null : jsonString(waive, 'label'),
      waiveDetail: waive == null ? null : jsonString(waive, 'detail'),
      toldLine: jsonOptString(j, 'told_line'),
      button: jsonString(j, 'button'),
      seen: {
        for (final day in ['seen_starts_on', 'seen_ends_on'])
          if (j.containsKey(day)) day: jsonString(j, day),
      },
      shown: j['shown'] as String?,
    );
  }
}
