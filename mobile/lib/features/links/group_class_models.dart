import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import '../places/place_models.dart';
import '../lesson/lesson_details.dart' show StudentReportKind;
import 'class_no_show.dart';
import 'late_cancel.dart';
import 'link_models.dart';

/// The smallest and largest group class, as the API allows.
const minClassSize = 2;
const maxClassSize = 30;

/// The class size a coach's first class starts with.
const firstClassSize = 4;

/// "1 student", "3 students".
String studentsLabel(int students) =>
    students == 1 ? '1 student' : '$students students';

/// What a new group class starts with
/// (`GET /api/v1/coach/group_classes/defaults`): the coach's usual rates
/// from Settings and the size they go up to, or else those of their last
/// class, or their hourly rate for one student.
class ClassDefaults {
  const ClassDefaults({
    required this.capacity,
    required this.minStudents,
    required this.rates,
  });

  /// The most students, or null with no usual rates and no class yet.
  final int? capacity;
  final int minStudents;

  /// Hourly rate in cents for each student, by how many join.
  final Map<int, int> rates;

  factory ClassDefaults.fromJson(Map<String, dynamic> j) => ClassDefaults(
    capacity: jsonOptInt(j, 'capacity'),
    minStudents: jsonInt(j, 'min_students'),
    rates: ratesBySize(j, 'rates'),
  );
}

/// Hourly rates in cents by class size, from the API's
/// `[{"students": 2, "hourly_rate_cents": 6000}]`.
Map<int, int> ratesBySize(Map<String, dynamic> j, String key) => {
  for (final r in jsonList(j, key, (r) => r))
    jsonInt(r, 'students'): jsonInt(r, 'hourly_rate_cents'),
};

/// What `GET /api/v1/coach/group_classes/check` says about a time.
class ClassCheck {
  const ClassCheck({
    required this.refusal,
    required this.warnings,
    this.tooFewCheck = '8 pm the night before',
    this.shown,
  });

  /// Why a class can't be at this time (the API's sentence), or null.
  final String? refusal;
  final List<String> warnings;

  /// When a class made now is first checked for too few students ("8 pm the
  /// night before"), or null when it is too late for that.
  final String? tooFewCheck;

  /// As `LinkCheck.shown`.
  final String? shown;

  factory ClassCheck.fromJson(Map<String, dynamic> j) {
    final refusal = jsonOptMap(j, 'refusal');
    return ClassCheck(
      refusal: refusal == null ? null : jsonString(refusal, 'message'),
      warnings: jsonStrings(j, 'warnings'),
      tooFewCheck: j.containsKey('too_few_check')
          ? jsonOptString(j, 'too_few_check')
          : '8 pm the night before',
      shown: j['shown'] as String?,
    );
  }
}

/// What each student pays when this many join.
class ClassRate {
  const ClassRate({
    required this.students,
    required this.label,
    required this.hourlyRate,
    required this.price,
  });

  final int students;

  /// "2 students".
  final String label;

  /// "S$60", for each student an hour.
  final String hourlyRate;

  /// "S$90", for each student for the whole class.
  final String price;

  factory ClassRate.fromJson(Map<String, dynamic> j) => ClassRate(
    students: jsonInt(j, 'students'),
    label: jsonString(j, 'label'),
    hourlyRate: jsonString(j, 'hourly_rate'),
    price: jsonString(j, 'price'),
  );
}

/// A student in a class: the learner, and who pays when that is a parent.
class ClassStudent {
  const ClassStudent({
    required this.learnerName,
    required this.payerName,
    this.learnerAge,
    this.paysMonthly = false,
    this.unpaidLine,
    this.disputeLine,
    this.wayLine,
  });

  final String learnerName;

  /// The age a child reaches this year, "9 this year"; null when not known.
  final String? learnerAge;

  /// The parent who pays, or null when the learner pays.
  final String? payerName;

  /// A month they paid before monthly payments were taken out covers this
  /// class.
  final bool paysMonthly;

  /// "Not paid yet" while the card was refused and the place is owed for;
  /// else null.
  final String? unpaidLine;

  /// What the bank did since the payment was disputed: "Lisa disputed this
  /// payment and the bank took it back. ..."; else null.
  final String? disputeLine;

  /// On the waiting list, what they picked: "Joins automatically" or "Asked to
  /// be told". Null for someone in the class.
  final String? wayLine;

  factory ClassStudent.fromJson(Map<String, dynamic> j) => ClassStudent(
    learnerName: jsonString(j, 'learner_name'),
    payerName: jsonOptString(j, 'payer_name'),
    // Read only when sent, so a response from before it existed still loads.
    learnerAge: j.containsKey('learner_age')
        ? jsonOptString(j, 'learner_age')
        : null,
    paysMonthly: j.containsKey('pays_monthly') && jsonBool(j, 'pays_monthly'),
    unpaidLine: j.containsKey('unpaid_line')
        ? jsonOptString(j, 'unpaid_line')
        : null,
    disputeLine: j.containsKey('dispute_line')
        ? jsonOptString(j, 'dispute_line')
        : null,
    wayLine: j.containsKey('way_line') ? jsonOptString(j, 'way_line') : null,
  );

  /// "Chloe, 9 this year" for a child whose age is known, else the name.
  String get label =>
      learnerAge == null ? learnerName : '$learnerName, $learnerAge';
}

/// One reason a class can be cancelled for: the API's `reason` ("weather", or
/// "other" for the coach not being able to make it), its label, what it does
/// to the coach's penalty points ("You get 1 penalty point, because the class
/// is less than 24 hours away."), or null when there is nothing to say, and
/// the whys the coach can add ([details], code to words; none for weather).
class CancelReason {
  const CancelReason({
    required this.reason,
    required this.label,
    required this.penaltyLine,
    this.shown,
    this.details = const {},
  });

  final String reason;
  final String label;
  final String? penaltyLine;

  /// Goes back with the press as it is. Null from an older server.
  final String? shown;
  final Map<String, String> details;

  factory CancelReason.fromJson(Map<String, dynamic> j) => CancelReason(
    reason: jsonString(j, 'reason'),
    label: jsonString(j, 'label'),
    penaltyLine: jsonOptString(j, 'penalty_line'),
    shown: j['shown'] as String?,
    // A server from before the whys sends none.
    details: j['details'] == null
        ? const {}
        : Map.fromEntries(
            jsonList(
              j,
              'details',
              (d) => MapEntry(jsonString(d, 'detail'), jsonString(d, 'label')),
            ),
          ),
  );
}

/// One answer to "Cancel which classes?": the API's `scope`, its label
/// ("Just this class (Wed 16 Dec)") and the reasons the coach picks from for
/// it. No reasons: nobody is in the classes, so none is asked for.
class CancelChoice {
  const CancelChoice({
    required this.scope,
    required this.label,
    this.reasons = const [],
  });

  final String scope;
  final String label;
  final List<CancelReason> reasons;

  factory CancelChoice.fromJson(Map<String, dynamic> j) => CancelChoice(
    scope: jsonString(j, 'scope'),
    label: jsonString(j, 'label'),
    // A server from before reasons sends none.
    reasons: j['reasons'] == null
        ? const []
        : jsonList(j, 'reasons', CancelReason.fromJson),
  );
}

/// One of the coach's students, for "Hide from students"
/// (`GET /api/v1/coach/group_classes/:id/hiding`).
class HidingStudent {
  const HidingStudent({
    required this.id,
    required this.student,
    required this.hidden,
    this.whyNot,
  });

  final String id;
  final ClassStudent student;

  /// The class is hidden from them now.
  final bool hidden;

  /// Why it can't be hidden from them ("Has a place in it"), or null.
  final String? whyNot;

  factory HidingStudent.fromJson(Map<String, dynamic> j) => HidingStudent(
    id: jsonString(j, 'learner_id'),
    student: ClassStudent.fromJson(j),
    hidden: jsonBool(j, 'hidden'),
    whyNot: _text(j, 'why_not'),
  );
}

/// What "Change price or place" starts from, for a weekly class: the change
/// already planned, else what counts now.
class ClassTerms {
  const ClassTerms({
    required this.rates,
    required this.locationName,
    required this.earliestOn,
    this.placeId,
    this.locationDetail,
    this.startsOn,
    this.line,
  });

  /// Hourly rates in cents by class size.
  final Map<int, int> rates;
  final String locationName;
  final String? placeId;
  final String? locationDetail;

  /// The soonest a higher price or another place can start.
  final DateTime earliestOn;

  /// The day of the planned change, and what it is (the API's sentence); null
  /// with none planned.
  final DateTime? startsOn;
  final String? line;

  factory ClassTerms.fromJson(Map<String, dynamic> j) => ClassTerms(
    rates: ratesBySize(j, 'rates'),
    locationName: jsonString(j, 'location_name'),
    placeId: _text(j, 'place_id'),
    locationDetail: _text(j, 'location_detail'),
    earliestOn: jsonDate(j, 'earliest_on'),
    startsOn: j['starts_on'] == null ? null : jsonDate(j, 'starts_on'),
    line: _text(j, 'line'),
  );
}

/// One group class of the coach (`GET /api/v1/coach/group_classes/:id`, and
/// the answer to making one).
class GroupClassDetails {
  const GroupClassDetails({
    required this.id,
    required this.title,
    required this.sportName,
    required this.startsAt,
    required this.endsAt,
    required this.locationName,
    required this.place,
    required this.description,
    required this.prerequisite,
    required this.status,
    required this.joinedLine,
    required this.lines,
    required this.rates,
    required this.share,
    this.repeatsLine,
    this.students = const [],
    this.waitingList = const [],
    this.waitingLine,
    this.listed,
    this.hiddenFrom = const [],
    this.cancelChoices = const [],
    this.editChoices = const [],
    this.changeTerms,
    this.cancelLine,
    this.cancelledLine,
    this.calendarFileUrl,
    this.lateCancels = const [],
    this.noShowReports = const [],
    this.studentWeather,
    this.canReportWeather = false,
    this.canShare = true,
    this.weatherLine,
    this.rain,
  });

  final String id;

  /// The class's own title, or "Tennis group class".
  final String title;
  final String sportName;
  final DateTime startsAt;
  final DateTime endsAt;
  final String locationName;

  /// The picked place behind the words, and the "Court or meeting point"
  /// line.
  final LessonPlace place;

  /// What the class covers, or null.
  final String? description;

  /// What students need before joining, or null.
  final String? prerequisite;

  /// "open", "taken" (a student booked the time first) or "cancelled".
  final String status;

  /// "0 of 4 joined".
  final String joinedLine;

  /// What the coach should know while the class fills (the API's sentences).
  final List<String> lines;
  final List<ClassRate> rates;

  /// The class link and its ready-made message.
  final LinkShare share;

  /// "Every Wednesday" for one week of a weekly class (with "until Wed 31
  /// Mar 2027" when it has an end date); null for a one-off class.
  final String? repeatsLine;

  /// Who is in the class, in the order they joined.
  final List<ClassStudent> students;

  /// Who is in line for a place in a full class, first in line first.
  final List<ClassStudent> waitingList;

  /// How the waiting list works, or null when nobody is on it.
  final String? waitingLine;

  /// Anyone can find the class, on the coach's booking page; false when only
  /// people with the link can. Null from a server that can't list it yet.
  final bool? listed;

  /// The students the class is hidden from, by name.
  final List<String> hiddenFrom;

  /// What "Cancel class" asks: one choice for a one-off class, two for a week
  /// of a weekly class; empty when the class can't be cancelled any more.
  final List<CancelChoice> cancelChoices;

  /// Which classes a new title or description can be for: one for a one-off
  /// class, two for a week of a weekly class; empty once it is over.
  final List<({String scope, String label})> editChoices;

  /// The price and place of a weekly class that can change; null for any
  /// other class, and from a server from before that.
  final ClassTerms? changeTerms;

  /// Under the choices: "Its 3 students are told, and nobody is charged."
  final String? cancelLine;

  /// Why a cancelled class isn't happening (the API's sentence), or null.
  final String? cancelledLine;

  /// "Add to calendar": this one class's calendar file, for a coach whose
  /// classes don't go into Google Calendar by themselves. Null otherwise.
  final String? calendarFileUrl;

  /// The students who cancelled late and pay for their place, with the
  /// coach's choice about each while there is one.
  final List<LateCancel> lateCancels;

  /// Students' reports that the coach didn't show up, waiting and settled.
  final List<ClassNoShow> noShowReports;

  /// A student's weather report waiting for the coach's answer.
  final ClassNoShow? studentWeather;

  /// The class is on, so the coach can say that weather stopped it.
  final bool canReportWeather;

  /// What the students pay when weather stopped the class partway, or null.
  final String? weatherLine;

  /// The forecast and the rain check, as on the class's card; null when there
  /// is nothing to say.
  final LessonRain? rain;

  bool get open => status == 'open';

  /// False once nobody can join through its link any more.
  final bool canShare;

  /// The coach can still cancel it: open and not started.
  bool get canCancel => cancelChoices.isNotEmpty;

  factory GroupClassDetails.fromJson(Map<String, dynamic> body) {
    final j = jsonMap(body, 'group_class');
    return GroupClassDetails(
      id: jsonString(j, 'id'),
      title: jsonString(j, 'title'),
      sportName: jsonString(j, 'sport_name'),
      startsAt: jsonInstant(j, 'starts_at'),
      endsAt: jsonInstant(j, 'ends_at'),
      locationName: jsonString(j, 'location_name'),
      place: LessonPlace.fromJson(jsonOptMap(j, 'place')),
      description: _text(j, 'description'),
      prerequisite: _text(j, 'prerequisite'),
      status: jsonString(j, 'status'),
      joinedLine: jsonString(j, 'joined_line'),
      lines: jsonStrings(j, 'lines'),
      rates: jsonList(j, 'rates', ClassRate.fromJson),
      share: LinkShare.fromJson(jsonMap(j, 'link')),
      // Not sent by a server from before weekly classes.
      repeatsLine: j.containsKey('repeats_line')
          ? _text(j, 'repeats_line')
          : null,
      // Not sent by a server from before "Anyone" classes.
      listed: j.containsKey('listed') ? jsonBool(j, 'listed') : null,
      hiddenFrom: j.containsKey('hidden_from')
          ? jsonStrings(j, 'hidden_from')
          : const [],
      // Not sent by a server from before the waiting list.
      waitingList: j.containsKey('waiting_list')
          ? jsonList(j, 'waiting_list', ClassStudent.fromJson)
          : const [],
      waitingLine: j.containsKey('waiting_line')
          ? _text(j, 'waiting_line')
          : null,
      // Not sent by a server from before classes could be cancelled.
      students: j.containsKey('students')
          ? jsonList(j, 'students', ClassStudent.fromJson)
          : const [],
      cancelChoices: j.containsKey('cancel_choices')
          ? jsonList(j, 'cancel_choices', CancelChoice.fromJson)
          : const [],
      // Not sent by a server from before a class's words could be changed.
      editChoices: j.containsKey('edit_choices')
          ? jsonList(
              j,
              'edit_choices',
              (c) => (
                scope: jsonString(c, 'scope'),
                label: jsonString(c, 'label'),
              ),
            )
          : const [],
      changeTerms: switch (j['change_terms']) {
        final Map<String, dynamic> terms => ClassTerms.fromJson(terms),
        _ => null,
      },
      cancelLine: j.containsKey('cancel_line') ? _text(j, 'cancel_line') : null,
      cancelledLine: j.containsKey('cancelled_line')
          ? _text(j, 'cancelled_line')
          : null,
      // Not sent by a server from before classes had a calendar file.
      calendarFileUrl: j.containsKey('calendar_file_url')
          ? _text(j, 'calendar_file_url')
          : null,
      // Not sent by a server from before cancelling late was charged.
      lateCancels: j.containsKey('late_cancels')
          ? jsonList(j, 'late_cancels', LateCancel.fromJson)
          : const [],
      // Not sent by a server of before 23 Dec 2026.
      noShowReports: j.containsKey('no_show_reports')
          ? jsonList(j, 'no_show_reports', ClassNoShow.fromJson)
          : const [],
      studentWeather: switch (j.containsKey('student_weather')
          ? jsonOptMap(j, 'student_weather')
          : null) {
        final r? => ClassNoShow.fromJson(r, kind: StudentReportKind.weather),
        null => null,
      },
      canReportWeather:
          j.containsKey('can_report_weather') &&
          jsonBool(j, 'can_report_weather'),
      // Not sent by a server from before a class that is over said so.
      canShare: !j.containsKey('can_share') || jsonBool(j, 'can_share'),
      weatherLine: j.containsKey('weather_line')
          ? _text(j, 'weather_line')
          : null,
      // Not sent by a server from before this screen showed rain.
      rain: switch (j['rain']) {
        final Map<String, dynamic> rain => LessonRain.fromJson(rain),
        _ => null,
      },
    );
  }
}

/// A text the coach may have left empty: null when missing or blank.
String? _text(Map<String, dynamic> j, String key) {
  final text = jsonOptString(j, key)?.trim();
  return text == null || text.isEmpty ? null : text;
}
