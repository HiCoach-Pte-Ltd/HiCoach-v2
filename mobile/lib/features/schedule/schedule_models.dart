import '../../core/models/class_card.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import '../links/class_no_show.dart';
import '../links/late_cancel.dart';
import '../lesson/lesson_details.dart'
    show StudentReportInfo, StudentReportKind;
import '../lesson/reschedule_options.dart' show sgWire;

/// A holiday, whole: both dates are midnight UTC of the Singapore date (read
/// year, month and day directly).
class ScheduleHoliday {
  const ScheduleHoliday({
    this.id,
    required this.startsOn,
    required this.endsOn,
  });

  /// What removing the holiday or changing its dates takes; null from an API
  /// that does not send it yet, and then the holiday can't be opened.
  final String? id;
  final DateTime startsOn;
  final DateTime endsOn;

  factory ScheduleHoliday.fromJson(Map<String, dynamic> json) =>
      ScheduleHoliday(
        id: json.containsKey('id') ? jsonOptString(json, 'id') : null,
        startsOn: _date(json, 'starts_on'),
        endsOn: _date(json, 'ends_on'),
      );
}

/// Calendar busy time: instants (show them through `SgFormat.toSingapore`).
class ScheduleBusy {
  const ScheduleBusy({required this.startsAt, required this.endsAt});

  final DateTime startsAt;
  final DateTime endsAt;

  factory ScheduleBusy.fromJson(Map<String, dynamic> json) => ScheduleBusy(
    startsAt: _instant(json, 'starts_at'),
    endsAt: _instant(json, 'ends_at'),
  );
}

/// The answer of `GET /api/v1/coach/schedule` (docs/api/README.md), parsed
/// strictly: a missing key or a wrong type is a [FormatException].
class ScheduleData {
  const ScheduleData({
    required this.from,
    required this.to,
    required this.lessons,
    this.groupClasses = const [],
    required this.holidays,
    required this.busy,
    required this.calendarConnected,
    this.calendarLabel,
    this.busyLabel,
    required this.requestsWaiting,
  });

  /// The range the API used (midnight UTC of the Singapore dates, both
  /// included).
  final DateTime from;
  final DateTime to;
  final List<LessonCard> lessons;

  /// The coach's group classes in the range, in start order; none from a
  /// server that does not send them yet.
  final List<ClassCard> groupClasses;
  final List<ScheduleHoliday> holidays;

  /// Always empty when no calendar is connected.
  final List<ScheduleBusy> busy;
  final bool calendarConnected;

  /// The label beside the week ("Google Calendar connected", "Apple Calendar
  /// connected"); null with nothing connected or a Google Calendar that lost
  /// its access.
  final String? calendarLabel;

  /// The label on each busy row ("Busy · Google Calendar", "Busy · Apple
  /// Calendar"), from the server so the app never chooses.
  final String? busyLabel;
  final int requestsWaiting;

  factory ScheduleData.fromJson(Map<String, dynamic> json) => ScheduleData(
    from: _date(json, 'from'),
    to: _date(json, 'to'),
    lessons: _list(json, 'lessons', LessonCard.fromJson),
    groupClasses: ClassCard.listFromJson(json, 'group_classes'),
    holidays: _list(json, 'holidays', ScheduleHoliday.fromJson),
    busy: _list(json, 'busy', ScheduleBusy.fromJson),
    calendarConnected: _bool(json, 'calendar_connected'),
    calendarLabel: _optString(json, 'calendar_label'),
    busyLabel: _optString(json, 'busy_label'),
    requestsWaiting: _count(json, 'requests_waiting'),
  );
}

/// What a request is. Comes from the backend.
enum CoachRequestKind {
  booking('booking'),
  series('series'),
  reschedule('reschedule'),

  /// A student's report to answer (weather, or the coach not showing up), or a
  /// lost card hold. The API lists these on their own, as `weather_reports`,
  /// `no_show_reports` and `lost_holds`.
  report('report'),

  /// A student who disagrees about a lesson, waiting for the coach's side. The
  /// API lists these on their own, as `disagreements`.
  disagreement('disagreement'),

  /// A student who cancelled a group class late: whether they still count
  /// towards its size. The API lists these on their own, as
  /// `late_class_cancels`, and they have a class instead of a lesson.
  lateClassCancel('late_class_cancel'),

  /// A student's report that the coach didn't show up for a group class. The
  /// API lists these on their own, as `class_no_show_reports`.
  classNoShow('class_no_show_report'),

  /// A student's weather report in a group class, whose answer is for everybody
  /// in it. The API lists these on their own, as `class_weather_reports`.
  classWeather('class_weather_report'),

  /// A student who disagrees about their place in a group class, waiting for
  /// the coach's side. The API lists these on their own, as
  /// `class_disagreements`.
  classDisagreement('class_disagreement');

  const CoachRequestKind(this.wire);
  final String wire;

  static CoachRequestKind fromWire(String value) {
    for (final k in values) {
      if (k.wire == value) return k;
    }
    throw FormatException('Unknown request kind "$value"');
  }
}

/// The class behind a [CoachRequestKind.lateClassCancel], a
/// [CoachRequestKind.classNoShow], a [CoachRequestKind.classWeather] or a
/// [CoachRequestKind.classDisagreement] request, and what is asked: [cancel],
/// [report] or [disagreement].
class ClassRequest {
  const ClassRequest({
    required this.classId,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    required this.locationName,
    required this.learnerName,
    this.cancel,
    this.report,
    this.disagreement,
  });

  final String classId;
  final String title;
  final DateTime startsAt;
  final DateTime endsAt;
  final String locationName;
  final String learnerName;
  final LateCancel? cancel;
  final ClassNoShow? report;

  /// What it is, and what the student wrote. It is answered on the class.
  final ({String line, String text})? disagreement;

  factory ClassRequest.fromJson(
    CoachRequestKind kind,
    Map<String, dynamic> json,
  ) {
    final group = jsonMap(json, 'group_class');
    return ClassRequest(
      classId: _string(group, 'id'),
      title: _string(group, 'title'),
      startsAt: _instant(group, 'starts_at'),
      endsAt: _instant(group, 'ends_at'),
      locationName: _string(group, 'location_name'),
      learnerName: _string(json, 'learner_name'),
      cancel: kind == CoachRequestKind.lateClassCancel
          ? LateCancel.fromJson(json)
          : null,
      report: switch (kind) {
        CoachRequestKind.classNoShow => ClassNoShow.fromJson(json),
        CoachRequestKind.classWeather => ClassNoShow.fromJson(
          json,
          kind: StudentReportKind.weather,
        ),
        _ => null,
      },
      disagreement: kind == CoachRequestKind.classDisagreement
          ? (line: _string(json, 'line'), text: _string(json, 'text'))
          : null,
    );
  }
}

/// One entry of `GET /api/v1/coach/requests`. For a series request [lesson] is
/// the series' first lesson (its id is the series id).
class CoachRequest {
  const CoachRequest({
    required this.id,
    required this.kind,
    required this._lesson,
    required this.learnerPhotoUrl,
    required this.studentNote,
    required this.series,
    required this.alsoRequestedBy,
    this.sameTime,
    this.times,
    this.makeUpLine,
    this.outsideHoursLine,
    this.changeLine,
    this.askedBy,
    this.sportLine,
    this.placeLine,
    this.classLines = const [],
    this.report,
    this.disagreement,
    this.groupClass,
  });

  /// What the request is answered by: the lesson id (booking), the series id
  /// (series) or the reschedule request id (reschedule). A student's report's
  /// own id; its lesson's id answers it. For one about a group class, the
  /// place's id; it answers with the class's id.
  final String id;
  final CoachRequestKind kind;
  final LessonCard? _lesson;

  /// Every request but a [groupClass] is about a lesson.
  LessonCard get lesson => _lesson!;

  /// Set for a [CoachRequestKind.lateClassCancel], a
  /// [CoachRequestKind.classNoShow], a [CoachRequestKind.classWeather] or a
  /// [CoachRequestKind.classDisagreement], and only then.
  final ClassRequest? groupClass;

  String get learnerName => groupClass?.learnerName ?? lesson.learnerName;

  final String? learnerPhotoUrl;
  final String? studentNote;
  final LessonSeries? series;

  /// Names of other learners waiting for an overlapping time.
  final List<String> alsoRequestedBy;

  /// For a request that competes with others for its time: the stack it is
  /// shown in, with them. Null for any other request.
  final SameTime? sameTime;

  /// The times a reschedule request, or a booking, offers when it offers
  /// several (the coach picks one); null for one time and for a series.
  final List<OfferedTime>? times;

  /// For a booking in place of a skipped week: "Instead of Chloe's Sat 26 Dec
  /// lesson, which was skipped."; null otherwise.
  final String? makeUpLine;

  /// "Outside your weekly hours" for a booking at a custom time outside them
  /// (spec, "A custom time, 11 Dec 2026"); null otherwise.
  final String? outsideHoursLine;

  /// For a request that moves a weekly lesson for a period or for good: "From
  /// Sun 20 Dec, every Sun at 9:00 am.", with the weeks it skips; null for one
  /// lesson.
  final String? changeLine;

  /// The first name of who asked to move the lesson: a child's other parent can
  /// ask too, not only the one who pays. Null for any other request.
  final String? askedBy;

  /// The sport asked for, for a coach who teaches more than one.
  final String? sportLine;

  /// "No place agreed yet. You book the court", or only the half that needs
  /// saying.
  final String? placeLine;

  /// For a booking or a weekly request that asks for a group class: its size,
  /// what each student pays and what the coach earns; empty otherwise.
  final List<String> classLines;

  /// For a student's report: what was reported and what agreeing does.
  final StudentReportInfo? report;

  /// For a disagreement: what it is, and what the student wrote.
  final ({String line, String text})? disagreement;

  /// Whether the alarm asks for it. HiCoach decides a disagreement in its own
  /// time, so one only waits in the lists.
  bool get alarms =>
      kind != CoachRequestKind.disagreement &&
      kind != CoachRequestKind.classDisagreement;

  /// One entry of `disagreements`.
  factory CoachRequest.disagreementFromJson(Map<String, dynamic> json) =>
      CoachRequest(
        id: _string(json, 'id'),
        kind: CoachRequestKind.disagreement,
        lesson: LessonCard.fromJson(jsonMap(json, 'lesson')),
        learnerPhotoUrl: _optString(json, 'learner_photo_url'),
        studentNote: null,
        series: null,
        alsoRequestedBy: const [],
        disagreement: (
          line: _string(json, 'line'),
          text: _string(json, 'text'),
        ),
      );

  /// One entry of `late_class_cancels`, `class_no_show_reports` or
  /// `class_weather_reports`, or of `class_disagreements`.
  factory CoachRequest.classFromJson(
    CoachRequestKind kind,
    Map<String, dynamic> json,
  ) => CoachRequest(
    id: _string(json, 'id'),
    kind: kind,
    lesson: null,
    learnerPhotoUrl: _optString(json, 'learner_photo_url'),
    studentNote: null,
    series: null,
    alsoRequestedBy: const [],
    groupClass: ClassRequest.fromJson(kind, json),
  );

  /// One entry of `weather_reports`, `no_show_reports` or `lost_holds`.
  factory CoachRequest.reportFromJson(
    StudentReportKind kind,
    Map<String, dynamic> json,
  ) => CoachRequest(
    id: _string(json, 'id'),
    kind: CoachRequestKind.report,
    lesson: LessonCard.fromJson(jsonMap(json, 'lesson')),
    learnerPhotoUrl: _optString(json, 'learner_photo_url'),
    studentNote: null,
    series: null,
    alsoRequestedBy: const [],
    report: StudentReportInfo.fromJson(kind, json),
  );

  factory CoachRequest.fromJson(Map<String, dynamic> json) {
    final lesson = json['lesson'];
    if (lesson is! Map<String, dynamic>) {
      throw FormatException('"lesson" must be an object, got $lesson');
    }
    final series = json['series'];
    if (series != null && series is! Map<String, dynamic>) {
      throw FormatException('"series" must be an object or null, got $series');
    }
    final also = json['also_requested_by'];
    if (also is! List || also.any((n) => n is! String)) {
      throw FormatException('"also_requested_by" must be a list of names');
    }
    return CoachRequest(
      id: _string(json, 'id'),
      kind: CoachRequestKind.fromWire(_string(json, 'kind')),
      lesson: LessonCard.fromJson(lesson),
      learnerPhotoUrl: _optString(json, 'learner_photo_url'),
      studentNote: _optString(json, 'student_note'),
      series: series == null
          ? null
          : LessonSeries.fromJson(series as Map<String, dynamic>),
      alsoRequestedBy: List<String>.from(also),
      // Newer than the rest: a backend from before it sends none.
      sameTime: switch (json['same_time']) {
        null => null,
        final Map<String, dynamic> m => SameTime.fromJson(m),
        final other => throw FormatException(
          '"same_time" must be an object or null, got $other',
        ),
      },
      makeUpLine: _optString(json, 'make_up_line'),
      // A backend from before custom times sends none.
      outsideHoursLine: json.containsKey('outside_hours_line')
          ? _optString(json, 'outside_hours_line')
          : null,
      changeLine: switch (json['change']) {
        final Map<String, dynamic> change => jsonString(change, 'line'),
        _ => null,
      },
      // A backend from before it named who asked sends none.
      askedBy: json.containsKey('asked_by')
          ? _optString(json, 'asked_by')
          : null,
      // A backend from before 23 Dec 2026 sends neither.
      sportLine: json.containsKey('sport_line')
          ? _optString(json, 'sport_line')
          : null,
      placeLine: json.containsKey('place_line')
          ? _optString(json, 'place_line')
          : null,
      // A backend from before a student could start a class sends none.
      classLines: List<String>.from(
        json['class_lines'] as List? ?? const <String>[],
      ),
      times: switch (json['times']) {
        null => null,
        final List<dynamic> list => [
          for (final t in list)
            if (t is Map<String, dynamic>)
              OfferedTime.fromJson(t)
            else
              throw FormatException('"times" entries must be objects, got $t'),
        ],
        final other => throw FormatException(
          '"times" must be a list or null, got $other',
        ),
      },
    );
  }

  /// Students' reports first: they are about a lesson on now or about to start.
  /// Disagreements last: they are about a lesson that is over.
  static List<CoachRequest> listFromJson(Map<String, dynamic> json) => [
    // Newer than the rest: a backend from before them sends none.
    for (final (key, kind) in const [
      ('class_no_show_reports', CoachRequestKind.classNoShow),
      ('class_weather_reports', CoachRequestKind.classWeather),
    ])
      if (json.containsKey(key))
        ..._list(json, key, (j) => CoachRequest.classFromJson(kind, j)),
    for (final (key, kind) in const [
      ('no_show_reports', StudentReportKind.noShow),
      ('lost_holds', StudentReportKind.lostHold),
      ('weather_reports', StudentReportKind.weather),
    ])
      if (json.containsKey(key))
        ..._list(json, key, (j) => CoachRequest.reportFromJson(kind, j)),
    if (json.containsKey('late_class_cancels'))
      ..._list(
        json,
        'late_class_cancels',
        (j) => CoachRequest.classFromJson(CoachRequestKind.lateClassCancel, j),
      ),
    ..._list(json, 'requests', CoachRequest.fromJson),
    if (json.containsKey('disagreements'))
      ..._list(json, 'disagreements', CoachRequest.disagreementFromJson),
    if (json.containsKey('class_disagreements'))
      ..._list(
        json,
        'class_disagreements',
        (j) =>
            CoachRequest.classFromJson(CoachRequestKind.classDisagreement, j),
      ),
  ];
}

/// What a request that competes with others for its time adds, so the app
/// shows them as one stack of cards (`same_time` in the API).
class SameTime {
  const SameTime({
    required this.id,
    required this.historyLine,
    required this.compareLine,
    required this.confirm,
  });

  factory SameTime.fromJson(Map<String, dynamic> json) => SameTime(
    id: _string(json, 'id'),
    historyLine: _string(json, 'history_line'),
    compareLine: _optString(json, 'compare_line'),
    confirm: json['confirm'] == true,
  );

  /// The stack's id: the same for every request in it.
  final String id;

  /// "New student", or "14 lessons with you since Mar 2026".
  final String historyLine;

  /// "S$7.72 more than Priya"; null when there is nothing to compare.
  final String? compareLine;

  /// Whether accepting asks the coach first, since it declines the others.
  final bool confirm;
}

/// One of the times a reschedule request offers. [free] is false, with [line]
/// "No longer free", for one that can't be picked any more.
class OfferedTime {
  const OfferedTime({
    required this.startsAt,
    required this.endsAt,
    required this.label,
    required this.free,
    required this.line,
  });

  final DateTime startsAt;
  final DateTime endsAt;

  /// "Sun 13 Dec, 7:00 am".
  final String label;
  final bool free;
  final String? line;

  /// The time as the API takes it back.
  String get startsAtWire => sgWire(startsAt);

  factory OfferedTime.fromJson(Map<String, dynamic> json) => OfferedTime(
    startsAt: _instant(json, 'starts_at'),
    endsAt: _instant(json, 'ends_at'),
    label: _string(json, 'label'),
    free: _bool(json, 'free'),
    line: _optString(json, 'line'),
  );
}

/// The answer to accepting or declining a request: the Requests screen as it
/// now stands, its count, and who was told the time is taken.
class RequestAnswer {
  const RequestAnswer({
    required this.requests,
    required this.requestsWaiting,
    required this.declinedNames,
    required this.skippedDates,
    this.endsLine,
  });

  final List<CoachRequest> requests;
  final int requestsWaiting;
  final List<String> declinedNames;

  /// Singapore dates (midnight UTC, as [ScheduleHoliday]) of the series weeks
  /// skipped; empty for anything but accepting a series.
  final List<DateTime> skippedDates;

  /// For a weekly lesson that stops where one of the coach's weekly classes
  /// starts: the server's sentence saying the dates it runs between, how many
  /// lessons that is, and why. Null otherwise.
  final String? endsLine;

  factory RequestAnswer.fromJson(Map<String, dynamic> json) {
    final names = json['declined_names'];
    if (names is! List || names.any((n) => n is! String)) {
      throw FormatException('"declined_names" must be a list of names');
    }
    final skipped = json['skipped_dates'];
    if (skipped != null &&
        (skipped is! List || skipped.any((d) => d is! String))) {
      throw FormatException('"skipped_dates" must be a list of dates');
    }
    // Sent only when a series is accepted, and null unless it stops.
    final endsLine = json['ends_line'];
    if (endsLine != null && endsLine is! String) {
      throw FormatException('"ends_line" must be a sentence or null');
    }
    return RequestAnswer(
      requests: CoachRequest.listFromJson(json),
      requestsWaiting: _count(json, 'requests_waiting'),
      declinedNames: List<String>.from(names),
      skippedDates: [
        for (final d in (skipped as List?) ?? const [])
          _date({'skipped_dates': d}, 'skipped_dates'),
      ],
      endsLine: endsLine as String?,
    );
  }
}

/// One page of `GET /api/v1/coach/lessons`.
class LessonPage {
  const LessonPage({
    required this.lessons,
    this.groupClasses = const [],
    required this.nextPage,
  });

  final List<LessonCard> lessons;

  /// The page's group classes, to list among its lessons by start time.
  final List<ClassCard> groupClasses;

  /// Null on the last page.
  final int? nextPage;

  factory LessonPage.fromJson(Map<String, dynamic> json) {
    final next = json['next_page'];
    if (next != null && (next is! int || next < 1)) {
      throw FormatException('"next_page" must be a page number or null');
    }
    return LessonPage(
      lessons: _list(json, 'lessons', LessonCard.fromJson),
      groupClasses: ClassCard.listFromJson(json, 'group_classes'),
      nextPage: next as int?,
    );
  }

  /// How many lessons and classes are listed.
  int get count => lessons.length + groupClasses.length;

  /// These, then the ones on the page after.
  LessonPage followedBy(LessonPage older) => LessonPage(
    lessons: [...lessons, ...older.lessons],
    groupClasses: [...groupClasses, ...older.groupClasses],
    nextPage: older.nextPage,
  );
}

// Strict readers: a missing key or a wrong type is a FormatException.

List<T> _list<T>(
  Map<String, dynamic> j,
  String key,
  T Function(Map<String, dynamic>) parse,
) {
  final v = j[key];
  if (v is! List) throw FormatException('"$key" must be a list, got $v');
  return [
    for (final e in v)
      if (e is Map<String, dynamic>)
        parse(e)
      else
        throw FormatException('"$key" must hold objects, got $e'),
  ];
}

String _string(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is String) return v;
  throw FormatException('"$key" must be a string, got $v');
}

String? _optString(Map<String, dynamic> j, String key) {
  if (!j.containsKey(key)) throw FormatException('"$key" is missing');
  final v = j[key];
  if (v == null || v is String) return v as String?;
  throw FormatException('"$key" must be a string or null, got $v');
}

bool _bool(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is bool) return v;
  throw FormatException('"$key" must be true or false, got $v');
}

int _count(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is int && v >= 0) return v;
  throw FormatException('"$key" must be a whole number, got $v');
}

DateTime _instant(Map<String, dynamic> j, String key) {
  final text = _string(j, key);
  final t = DateTime.tryParse(text);
  if (t == null) throw FormatException('"$key" is not a date and time: $text');
  return t.toUtc();
}

final _dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$');

DateTime _date(Map<String, dynamic> j, String key) {
  final text = _string(j, key);
  final d = _dateOnly.hasMatch(text)
      ? DateTime.tryParse('${text}T00:00:00Z')
      : null;
  if (d == null) throw FormatException('"$key" is not a date: $text');
  return d;
}
