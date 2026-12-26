import '../../core/models/class_card.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import 'long_list_row.dart';

/// One lesson (or series week) a holiday touches, with what its payer gets:
/// the API's own sentences, shown as given.
class HolidayLesson {
  const HolidayLesson({
    required this.card,
    required this.isCreated,
    required this.within24Hours,
    required this.outcome,
  });

  /// For a series week that has no lesson yet the card's `id` is `null` in the
  /// API; here [card] then carries an empty id and [isCreated] is false.
  final LessonCard card;

  /// False for a week of a series not created yet: it is skipped, not
  /// cancelled, and has no lesson to open.
  final bool isCreated;
  final bool within24Hours;
  final List<String> outcome;

  factory HolidayLesson.fromJson(Map<String, dynamic> json) {
    final lesson = jsonMap(json, 'lesson');
    if (!lesson.containsKey('id')) {
      throw const FormatException('"id" is missing');
    }
    final id = lesson['id'];
    if (id != null && id is! String) {
      throw FormatException('"id" must be a string or null, got $id');
    }
    return HolidayLesson(
      card: LessonCard.fromJson({...lesson, 'id': id ?? ''}),
      isCreated: id != null,
      within24Hours: jsonBool(json, 'within_24_hours'),
      outcome: jsonStrings(json, 'outcome'),
    );
  }
}

/// A group class in the holiday's dates, which the holiday cancels, with what
/// that means for its students (the API's sentence).
class HolidayClass {
  const HolidayClass({
    required this.card,
    required this.outcome,
    this.within24Hours = false,
  });

  final ClassCard card;

  /// "Cancelled. Its 3 students are told, and nobody is charged.", with "You
  /// get 1 penalty point." when the class is less than 24 hours away.
  final String outcome;

  /// The class has a student in it and is less than 24 hours away, so
  /// cancelling it gets the coach a penalty point, as for a lesson.
  final bool within24Hours;

  factory HolidayClass.fromJson(Map<String, dynamic> json) => HolidayClass(
    card: ClassCard.fromJson(json),
    outcome: jsonString(json, 'outcome'),
    // A server from before class penalty points does not send it.
    within24Hours: json['within_24_hours'] == true,
  );

  /// The classes under `classes`; none from a server that does not send them.
  static List<HolidayClass> listFromJson(Map<String, dynamic> json) =>
      json.containsKey('classes')
      ? jsonList(json, 'classes', HolidayClass.fromJson)
      : const [];
}

/// "2 lessons and 1 class", "2 classes"; empty when there are none.
String lessonsAndClasses(int lessons, int classes) => [
  if (lessons > 0) lessons == 1 ? '1 lesson' : '$lessons lessons',
  if (classes > 0) classes == 1 ? '1 class' : '$classes classes',
].join(' and ');

/// The waiting requests the holiday would decline. [line] is null when none.
class HolidayRequests {
  const HolidayRequests({required this.count, required this.line});

  final int count;
  final String? line;

  factory HolidayRequests.fromJson(Map<String, dynamic> json) =>
      HolidayRequests(
        count: jsonInt(json, 'count'),
        line: jsonOptString(json, 'line'),
      );
}

/// A payer who will be told, and the line under their name.
class HolidayStudent {
  const HolidayStudent({required this.name, required this.line});

  final String name;
  final String line;

  factory HolidayStudent.fromJson(Map<String, dynamic> json) => HolidayStudent(
    name: jsonString(json, 'name'),
    line: jsonString(json, 'line'),
  );
}

/// What setting the holiday did, in the API's words. [told] and [resume] are
/// null when there is nobody to tell.
class HolidayDone {
  const HolidayDone({
    required this.title,
    required this.lines,
    required this.told,
    required this.resume,
    this.longLessons,
    this.longTold,
    this.longResume,
  });

  final String title;
  final List<String> lines;
  final String? told;
  final String? resume;

  /// The same three for a holiday that touches many students.
  final LongList? longLessons;
  final LongList? longTold;
  final LongList? longResume;

  factory HolidayDone.fromJson(Map<String, dynamic> json) => HolidayDone(
    title: jsonString(json, 'title'),
    lines: jsonStrings(json, 'lines'),
    told: jsonOptString(json, 'told'),
    resume: jsonOptString(json, 'resume'),
    longLessons: LongList.of(json, 'lessons'),
    longTold: LongList.of(json, 'told'),
    longResume: LongList.of(json, 'resume'),
  );
}

/// The answer of `GET /api/v1/coach/holidays/preview`, and of
/// `POST /api/v1/coach/holidays` (the same, with [done] set), parsed strictly.
/// The app shows it; it works out no charge, point or resume date itself.
class HolidayPreview {
  const HolidayPreview({
    required this.startsOn,
    required this.endsOn,
    required this.days,
    required this.setAt,
    required this.warning,
    required this.lessons,
    required this.requests,
    required this.students,
    required this.whatHappens,
    required this.done,
    this.classes = const [],
    this.shown,
  });

  /// Midnight UTC of the Singapore date (read year, month, day directly).
  final DateTime startsOn;
  final DateTime endsOn;
  final int days;

  /// The instant the 24-hour rule counts from (now).
  final DateTime setAt;

  /// For a holiday longer than one month, a sentence with its length to show
  /// before the coach confirms ("This holiday is 3 months long. Is that
  /// right?"); else null.
  final String? warning;
  final List<HolidayLesson> lessons;

  /// The group classes in the dates: the holiday cancels them.
  final List<HolidayClass> classes;
  final HolidayRequests requests;
  final List<HolidayStudent> students;
  final List<String> whatHappens;

  /// What this review says, to send back: when setting it would do something
  /// else by now, nothing is done (`shown_changed`).
  final String? shown;
  final HolidayDone? done;

  factory HolidayPreview.fromJson(Map<String, dynamic> json) {
    final done = jsonOptMap(json, 'done');
    return HolidayPreview(
      startsOn: jsonDate(json, 'starts_on'),
      endsOn: jsonDate(json, 'ends_on'),
      days: jsonInt(json, 'days'),
      setAt: jsonInstant(json, 'set_at'),
      warning: jsonOptString(json, 'warning'),
      lessons: jsonList(json, 'lessons', HolidayLesson.fromJson),
      classes: HolidayClass.listFromJson(json),
      requests: HolidayRequests.fromJson(jsonMap(json, 'requests')),
      students: jsonList(json, 'students', HolidayStudent.fromJson),
      whatHappens: jsonStrings(json, 'what_happens'),
      shown: json['shown'] as String?,
      done: done == null ? null : HolidayDone.fromJson(done),
    );
  }
}
