import '../../core/models/class_card.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import 'students_models.dart';

/// One student's page (`GET /api/v1/coach/students/:id`): their card as the
/// Students tab shows it, the coach's private note, the lessons coming up and
/// the first page of history. The API works out and words every figure.
class StudentPage {
  const StudentPage({
    required this.student,
    required this.packagesOnOffer,
    required this.note,
    required this.comingUp,
    this.comingUpClasses = const [],
    required this.history,
    required this.nextPage,
  });

  final StudentRow student;
  final bool packagesOnOffer;

  /// The coach's private note, or null with none.
  final StudentNote? note;

  final List<LessonCard> comingUp;

  /// The group classes they are in that aren't over.
  final List<ClassCard> comingUpClasses;

  /// Finished lessons and group classes, newest first: the pages loaded so far.
  final List<HistoryRow> history;

  /// The next page of history to ask for, or null on the last one.
  final int? nextPage;

  factory StudentPage.fromJson(Map<String, dynamic> json) {
    final history = HistoryPage.fromJson(jsonMap(json, 'history'));
    final note = jsonOptMap(json, 'note');
    return StudentPage(
      student: StudentRow.fromJson(jsonMap(json, 'student')),
      packagesOnOffer: jsonBool(json, 'packages_on_offer'),
      note: note == null ? null : StudentNote.fromJson(note),
      comingUp: jsonList(json, 'coming_up', LessonCard.fromJson),
      comingUpClasses: ClassCard.listFromJson(json, 'coming_up_classes'),
      history: history.lessons,
      nextPage: history.nextPage,
    );
  }

  StudentPage copyWith({
    StudentNote? Function()? note,
    List<HistoryRow>? history,
    int? Function()? nextPage,
  }) => StudentPage(
    student: student,
    packagesOnOffer: packagesOnOffer,
    note: note == null ? this.note : note(),
    comingUp: comingUp,
    comingUpClasses: comingUpClasses,
    history: history ?? this.history,
    nextPage: nextPage == null ? this.nextPage : nextPage(),
  );
}

/// The coach's one private note about a student. Only they see it.
class StudentNote {
  const StudentNote({required this.text, required this.savedOn});

  final String text;

  /// "Sat 5 Dec".
  final String savedOn;

  factory StudentNote.fromJson(Map<String, dynamic> json) => StudentNote(
    text: jsonString(json, 'text'),
    savedOn: jsonString(json, 'saved_on'),
  );
}

/// A page of history (`GET /api/v1/coach/students/:id/history`).
class HistoryPage {
  const HistoryPage({required this.lessons, required this.nextPage});

  final List<HistoryRow> lessons;
  final int? nextPage;

  factory HistoryPage.fromJson(Map<String, dynamic> json) => HistoryPage(
    lessons: jsonList(json, 'lessons', HistoryRow.fromJson),
    nextPage: jsonOptInt(json, 'next_page'),
  );
}

/// One finished lesson or group class and what happened: "S$76.28 earned", "Rained off"...
class HistoryRow {
  const HistoryRow({
    required this.id,
    required this.startsAt,
    required this.endsAt,
    required this.locationName,
    required this.outcome,
    this.groupClassId,
    this.classTitle,
  });

  final String id;

  /// The group class to open and its name; null for a lesson.
  final String? groupClassId;
  final String? classTitle;

  final DateTime startsAt;
  final DateTime endsAt;
  final String? locationName;
  final String outcome;

  factory HistoryRow.fromJson(Map<String, dynamic> json) => HistoryRow(
    id: jsonString(json, 'id'),
    startsAt: jsonInstant(json, 'starts_at'),
    endsAt: jsonInstant(json, 'ends_at'),
    locationName: jsonOptString(json, 'location_name'),
    outcome: jsonString(json, 'outcome'),
    // Not sent by a server from before history had group classes.
    groupClassId: json.containsKey('group_class_id')
        ? jsonOptString(json, 'group_class_id')
        : null,
    classTitle: json.containsKey('class_title')
        ? jsonOptString(json, 'class_title')
        : null,
  );
}
