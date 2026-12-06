import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';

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
  });

  final String title;
  final List<String> lines;
  final String? told;
  final String? resume;

  factory HolidayDone.fromJson(Map<String, dynamic> json) => HolidayDone(
    title: jsonString(json, 'title'),
    lines: jsonStrings(json, 'lines'),
    told: jsonOptString(json, 'told'),
    resume: jsonOptString(json, 'resume'),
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
  final HolidayRequests requests;
  final List<HolidayStudent> students;
  final List<String> whatHappens;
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
      requests: HolidayRequests.fromJson(jsonMap(json, 'requests')),
      students: jsonList(json, 'students', HolidayStudent.fromJson),
      whatHappens: jsonStrings(json, 'what_happens'),
      done: done == null ? null : HolidayDone.fromJson(done),
    );
  }
}
