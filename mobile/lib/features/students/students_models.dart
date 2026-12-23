import '../../core/models/json_fields.dart';

/// The Students tab (`GET /api/v1/coach/students/overview`): every student
/// the coach has, one row per learner. The API works out and words every
/// figure; the app shows them.
class StudentsOverview {
  const StudentsOverview({
    required this.countLine,
    required this.packagesOnOffer,
    required this.students,
    this.invitedLine,
  });

  /// "12 students".
  final String countLine;

  /// Whether the coach has a package on offer: "Package" sends one when they
  /// do, and opens Packages when they don't.
  final bool packagesOnOffer;

  final List<StudentRow> students;

  /// Those the coach invited who haven't joined yet: "Mr Ong, Aaron Lee, Mrs
  /// Goh and 2 more"; null for none.
  final String? invitedLine;

  factory StudentsOverview.fromJson(Map<String, dynamic> json) =>
      StudentsOverview(
        countLine: jsonString(json, 'count_line'),
        packagesOnOffer: jsonBool(json, 'packages_on_offer'),
        students: jsonList(json, 'students', StudentRow.fromJson),
        // A backend from before 23 Dec 2026 doesn't send it.
        invitedLine: json.containsKey('invited_line')
            ? jsonOptString(json, 'invited_line')
            : null,
      );
}

/// One student: a child, or an adult who books for themself.
class StudentRow {
  const StudentRow({
    required this.learnerId,
    required this.payerId,
    required this.name,
    required this.learnerAge,
    required this.payerLine,
    required this.payerFirstName,
    required this.lessonsTaught,
    required this.earned,
    required this.lastLesson,
    required this.nextLesson,
    required this.credit,
    required this.shutLine,
  });

  final String learnerId;

  /// Who "Message" and "Package" are for: the payer of the latest lesson.
  final String payerId;

  final String name;

  /// "9 this year", or null.
  final String? learnerAge;

  /// "Lisa Moh pays", or null when the student pays.
  final String? payerLine;

  /// "9 this year · Lisa Moh pays", or null when the student pays.
  String? get whoLine =>
      payerLine == null ? null : [?learnerAge, payerLine!].join(' · ');

  /// "Lisa", for "Message Lisa" and "Send Lisa a package".
  final String payerFirstName;

  final int lessonsTaught;

  /// "S$1,120", or null when nothing above S$0 has been earned.
  final String? earned;

  /// "Tue 8 Dec", or null with nothing taught.
  final String? lastLesson;

  /// "Sat 19 Dec, 9:00 am": the earliest lesson still to come; null with
  /// none.
  final String? nextLesson;

  final List<StudentCredit> credit;

  /// "Max is no longer on HiCoach.": why nothing new can be sent to them, or
  /// null when it can.
  final String? shutLine;

  /// Whether a search finds this student: by their name or who pays.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return name.toLowerCase().contains(q) ||
        (payerLine?.toLowerCase().contains(q) ?? false);
  }

  factory StudentRow.fromJson(Map<String, dynamic> json) => StudentRow(
    learnerId: jsonString(json, 'learner_id'),
    payerId: jsonString(json, 'payer_id'),
    name: jsonString(json, 'name'),
    learnerAge: jsonOptString(json, 'learner_age'),
    payerLine: jsonOptString(json, 'payer_line'),
    payerFirstName: jsonString(json, 'payer_first_name'),
    lessonsTaught: jsonInt(json, 'lessons_taught'),
    earned: jsonOptString(json, 'earned'),
    lastLesson: jsonOptString(json, 'last_lesson'),
    nextLesson: jsonOptString(json, 'next_lesson'),
    credit: jsonList(json, 'credit', StudentCredit.fromJson),
    // A server from before 23 Dec 2026 doesn't send it.
    shutLine: json.containsKey('shut_line')
        ? jsonOptString(json, 'shut_line')
        : null,
  );
}

/// Credit one payer has with the coach for one sport.
class StudentCredit {
  const StudentCredit({required this.line, required this.packageUsed});

  /// "Lisa has 3 h of tennis credit left, expires 30 Nov 2027".
  final String line;

  /// The share of the package behind it booked or used (0.7), or null when
  /// that credit didn't come from a package.
  final double? packageUsed;

  factory StudentCredit.fromJson(Map<String, dynamic> json) {
    if (!json.containsKey('package_used')) {
      throw const FormatException('"package_used" is missing');
    }
    final used = json['package_used'];
    if (used != null && used is! num) {
      throw FormatException('"package_used" must be a number, got $used');
    }
    return StudentCredit(
      line: jsonString(json, 'line'),
      packageUsed: (used as num?)?.toDouble(),
    );
  }
}
