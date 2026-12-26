import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import '../links/link_models.dart';
import '../places/place_models.dart';

/// Who books the court. `null` on the lesson when not set.
enum CourtBooker {
  student('student'),
  coach('coach');

  const CourtBooker(this.wire);
  final String wire;

  static CourtBooker fromWire(String value) {
    for (final v in values) {
      if (v.wire == value) return v;
    }
    throw FormatException('Unknown court_booker "$value"');
  }
}

/// What the coach can do with a lesson, in the order the API sends them. A code
/// this app does not know yet is left out (an older app on a newer API still
/// shows the lesson).
enum LessonAction {
  reschedule('reschedule'),
  message('message'),
  reportWeather('report_weather'),
  cancel('cancel'),
  waive('waive'),
  skipWeek('skip_week'),

  /// The student didn't show up: recording it, and taking it back.
  studentNoShow('student_no_show'),
  undoStudentNoShow('undo_student_no_show'),

  /// A holiday for this student, for lessons with this coach.
  studentHoliday('student_holiday');

  const LessonAction(this.wire);
  final String wire;

  static LessonAction? fromWire(String value) {
    for (final v in values) {
      if (v.wire == value) return v;
    }
    return null;
  }
}

class LessonPayment {
  const LessonPayment({
    required this.creditMinutes,
    required this.cardCents,
    required this.line,
    this.note,
    this.creditLeft,
  });

  final int creditMinutes;
  final int cardCents;

  /// Ready-made by the backend ("1 h of Lisa's credit reserved").
  final String? line;

  /// What is happening on the card when there is more to say than [line]
  /// does, ready-made by the backend ("The card is held from Wed 16 Dec, 6
  /// days before the lesson."). Null while card payments are off.
  final String? note;

  /// What the payer can still book with, ready-made by the backend ("Lisa
  /// has 2 h of tennis credit left, expires 31 Oct 2027"). Null with none.
  final String? creditLeft;

  /// What goes under the payment line: the card's note, then the credit left.
  String? get sub {
    final lines = [note, creditLeft].nonNulls.toList();
    return lines.isEmpty ? null : lines.join('\n');
  }

  factory LessonPayment.fromJson(Map<String, dynamic> json) => LessonPayment(
    creditMinutes: jsonInt(json, 'credit_minutes'),
    cardCents: jsonInt(json, 'card_cents'),
    line: jsonOptString(json, 'line'),
    // Newer than the rest: a backend from before it sends none.
    note: json.containsKey('note') ? jsonOptString(json, 'note') : null,
    creditLeft: json.containsKey('credit_left')
        ? jsonOptString(json, 'credit_left')
        : null,
  );
}

/// The lesson's distance charge, in the backend's words.
class LessonSurcharge {
  const LessonSurcharge({required this.cents, required this.line, this.note});

  final int cents;

  /// "S$30 · 5 km or more from where your trips start".
  final String line;

  /// What happens to it when no trip is made.
  final String? note;

  factory LessonSurcharge.fromJson(Map<String, dynamic> json) =>
      LessonSurcharge(
        cents: jsonInt(json, 'cents'),
        line: jsonString(json, 'line'),
        note: jsonOptString(json, 'note'),
      );
}

class LessonNotes {
  const LessonNotes({
    required this.private,
    required this.forStudent,
    required this.fromStudent,
    this.privateFrom,
    this.forStudentFrom,
    this.forStudentHidden = false,
  });

  /// Only the coach sees it.
  final String? private;

  /// The coach's note the student sees.
  final String? forStudent;
  final String? fromStudent;

  /// Set when [private] is not this lesson's own note but the one from the
  /// student's previous lesson: that lesson's day, "Sat 5 Dec" (spec, "Coach
  /// Home, lesson cards and earnings data, 8 Dec 2026").
  final String? privateFrom;

  /// The same for [forStudent].
  final String? forStudentFrom;

  /// Whether the student's page leaves that previous note out.
  final bool forStudentHidden;

  // The two "from" days and forStudentHidden are read only when sent, so a
  // response from before they existed still loads.
  factory LessonNotes.fromJson(Map<String, dynamic> json) => LessonNotes(
    private: jsonOptString(json, 'private'),
    forStudent: jsonOptString(json, 'for_student'),
    fromStudent: jsonOptString(json, 'from_student'),
    privateFrom: json.containsKey('private_from')
        ? jsonOptString(json, 'private_from')
        : null,
    forStudentFrom: json.containsKey('for_student_from')
        ? jsonOptString(json, 'for_student_from')
        : null,
    forStudentHidden:
        json.containsKey('for_student_hidden') &&
        jsonBool(json, 'for_student_hidden'),
  );
}

class UntilChoice {
  const UntilChoice({
    required this.date,
    required this.label,
    required this.caption,
  });

  /// Midnight UTC of the Singapore date.
  final DateTime date;
  final String label;
  final String caption;

  factory UntilChoice.fromJson(Map<String, dynamic> json) => UntilChoice(
    date: jsonDate(json, 'date'),
    label: jsonString(json, 'label'),
    caption: jsonString(json, 'caption'),
  );
}

/// A week of the series the coach can skip.
class SkipChoice {
  const SkipChoice({
    required this.date,
    required this.label,
    this.penaltyLine,
    this.shown,
  });

  /// The week's usual date (midnight UTC of the Singapore date).
  final DateTime date;

  /// "Sat 19 Dec".
  final String label;

  /// What skipping it does to the coach's penalty points, or null. An older
  /// backend doesn't send it.
  final String? penaltyLine;

  /// Goes back with the week when it is skipped, as it is. Null from an older
  /// backend.
  final String? shown;

  factory SkipChoice.fromJson(Map<String, dynamic> json) => SkipChoice(
    date: jsonDate(json, 'date'),
    label: jsonString(json, 'label'),
    penaltyLine: json.containsKey('penalty_line')
        ? jsonOptString(json, 'penalty_line')
        : null,
    shown: json['shown'] as String?,
  );
}

/// The repeat rule of a series lesson, with the dates a series change can end
/// on and the weeks the coach can skip.
class LessonSeriesInfo {
  const LessonSeriesInfo({
    required this.id,
    required this.weekday,
    required this.startTime,
    required this.repeatsLine,
    required this.untilChoices,
    required this.skipChoices,
  });

  /// The series id ("Skip a week" posts to it).
  final String id;

  /// 1 = Monday .. 7 = Sunday.
  final int weekday;

  /// `HH:MM`, Singapore time.
  final String startTime;
  final String repeatsLine;
  final List<UntilChoice> untilChoices;

  /// Up to 12 weeks that can be skipped, this lesson's own week first.
  final List<SkipChoice> skipChoices;

  factory LessonSeriesInfo.fromJson(Map<String, dynamic> json) {
    final weekday = jsonInt(json, 'weekday');
    if (weekday < 1 || weekday > 7) {
      throw FormatException('series.weekday out of range: $weekday');
    }
    return LessonSeriesInfo(
      id: jsonString(json, 'id'),
      weekday: weekday,
      startTime: jsonString(json, 'start_time'),
      repeatsLine: jsonString(json, 'repeats_line'),
      untilChoices: jsonList(json, 'until_choices', UntilChoice.fromJson),
      skipChoices: jsonList(json, 'skip_choices', SkipChoice.fromJson),
    );
  }
}

enum RescheduleBy {
  coach('coach'),
  student('student');

  const RescheduleBy(this.wire);
  final String wire;

  static RescheduleBy fromWire(String value) {
    for (final v in values) {
      if (v.wire == value) return v;
    }
    throw FormatException('Unknown requested_by "$value"');
  }
}

enum RescheduleScope {
  thisLesson('this_lesson'),
  until('until'),
  allLater('all_later');

  const RescheduleScope(this.wire);
  final String wire;

  static RescheduleScope fromWire(String value) {
    for (final v in values) {
      if (v.wire == value) return v;
    }
    throw FormatException('Unknown reschedule scope "$value"');
  }
}

enum RescheduleStatus {
  waiting('waiting'),
  accepted('accepted'),
  declined('declined'),
  lapsed('lapsed');

  const RescheduleStatus(this.wire);
  final String wire;

  static RescheduleStatus fromWire(String value) {
    for (final v in values) {
      if (v.wire == value) return v;
    }
    throw FormatException('Unknown reschedule status "$value"');
  }
}

/// The latest reschedule request on the lesson, whatever its status.
class RescheduleInfo {
  const RescheduleInfo({
    required this.id,
    required this.requestedBy,
    this.requestedByName,
    required this.newStartsAt,
    required this.newEndsAt,
    required this.scope,
    required this.untilOn,
    required this.skippedDates,
    required this.status,
    required this.answeredAt,
    this.answeredByName,
    required this.lines,
    this.times,
  });

  final String id;
  final RescheduleBy requestedBy;

  /// The first name of whoever asked: either parent, for a child's lesson.
  /// Null from a backend from before it.
  final String? requestedByName;
  final DateTime newStartsAt;
  final DateTime newEndsAt;
  final RescheduleScope scope;

  /// Midnight UTC of the Singapore date; only for scope `until`.
  final DateTime? untilOn;
  final List<DateTime> skippedDates;
  final RescheduleStatus status;
  final DateTime? answeredAt;

  /// The first name of whoever answered, as [requestedByName].
  final String? answeredByName;

  /// What the request covers and what happens next, written by the backend.
  final List<String> lines;

  /// Every time it offered, when it offered several (one lesson only); null
  /// for one time.
  final List<({DateTime startsAt, DateTime endsAt, String label})>? times;

  factory RescheduleInfo.fromJson(Map<String, dynamic> json) => RescheduleInfo(
    id: jsonString(json, 'id'),
    requestedBy: RescheduleBy.fromWire(jsonString(json, 'requested_by')),
    requestedByName: json.containsKey('requested_by_name')
        ? jsonOptString(json, 'requested_by_name')
        : null,
    newStartsAt: jsonInstant(json, 'new_starts_at'),
    newEndsAt: jsonInstant(json, 'new_ends_at'),
    scope: RescheduleScope.fromWire(jsonString(json, 'scope')),
    untilOn: jsonOptDate(json, 'until_on'),
    skippedDates: [
      for (final d in jsonStrings(json, 'skipped_dates'))
        parseJsonDate(d, 'skipped_dates'),
    ],
    status: RescheduleStatus.fromWire(jsonString(json, 'status')),
    answeredAt: jsonOptInstant(json, 'answered_at'),
    answeredByName: json.containsKey('answered_by_name')
        ? jsonOptString(json, 'answered_by_name')
        : null,
    lines: jsonStrings(json, 'lines'),
    times: switch (json['times']) {
      null => null,
      final List<dynamic> list => [
        for (final t in list)
          if (t is Map<String, dynamic>)
            (
              startsAt: jsonInstant(t, 'starts_at'),
              endsAt: jsonInstant(t, 'ends_at'),
              label: jsonString(t, 'label'),
            )
          else
            throw FormatException('"times" entries must be objects, got $t'),
      ],
      final other => throw FormatException(
        '"times" must be a list or null, got $other',
      ),
    },
  );
}

/// One step of the waiver stepper. [button] is null for the amount already
/// given.
class WaiverOption {
  const WaiverOption({
    required this.minutes,
    required this.label,
    required this.button,
    required this.lines,
  });

  final int minutes;
  final String label;
  final String? button;
  final List<String> lines;

  factory WaiverOption.fromJson(Map<String, dynamic> json) => WaiverOption(
    minutes: jsonInt(json, 'minutes'),
    label: jsonString(json, 'label'),
    button: jsonOptString(json, 'button'),
    lines: jsonStrings(json, 'lines'),
  );
}

/// Credit the coach can still give back, in 5-minute steps.
class WaiverInfo {
  const WaiverInfo({
    required this.maxMinutes,
    required this.ofLine,
    required this.currentMinutes,
    required this.options,
  });

  final int maxMinutes;

  /// "of 1 h", under the stepper.
  final String ofLine;

  /// What has been given so far, or null.
  final int? currentMinutes;
  final List<WaiverOption> options;

  factory WaiverInfo.fromJson(Map<String, dynamic> json) => WaiverInfo(
    maxMinutes: jsonInt(json, 'max_minutes'),
    ofLine: jsonString(json, 'of_line'),
    currentMinutes: jsonOptInt(json, 'current_minutes'),
    options: jsonList(json, 'options', WaiverOption.fromJson),
  );
}

/// What the cancel sheet offers while the lesson can be cancelled.
class CancelInfo {
  const CancelInfo({required this.withdraw, required this.reasons});

  /// A lesson link the student has not accepted: it is taken back with no
  /// reason, no charge and no penalty point.
  final bool withdraw;

  /// The reason codes offered (`weather`, `student_asked`, `other`), in the
  /// sheet's order, for each scope the lesson has (`this_lesson`, `all_later`).
  final Map<String, List<String>> reasons;

  /// The reasons for one scope; none when the scope is not offered.
  List<String> reasonsFor(String scope) => reasons[scope] ?? const [];

  factory CancelInfo.fromJson(Map<String, dynamic> json) {
    final reasons = jsonMap(json, 'reasons');
    return CancelInfo(
      withdraw: jsonBool(json, 'withdraw'),
      reasons: {
        for (final scope in reasons.keys) scope: jsonStrings(reasons, scope),
      },
    );
  }
}

class CancellationInfo {
  const CancellationInfo({
    required this.reason,
    required this.note,
    this.detailLabel,
    required this.cancelledAt,
    required this.cancelledBy,
    this.cancelledByName,
    this.reasonLine,
    required this.insideWindow,
    required this.windowHours,
    required this.chargedLine,
    required this.waivedMinutes,
    required this.waivedAt,
    required this.waivedLine,
    required this.waiver,
  });

  /// `student`, `coach`, `weather`, ...
  final String reason;

  /// What the coach typed when cancelling, else null.
  final String? note;

  /// Why, as the coach picked it when cancelling ("Sick", "Feeling
  /// unwell"), else null.
  final String? detailLabel;
  final DateTime cancelledAt;

  /// `student`, `coach`, or null when nobody did.
  final String? cancelledBy;

  /// The first name of whoever cancelled: either parent, for a child's lesson.
  /// Null when nobody did, and from a backend from before it.
  final String? cancelledByName;

  /// When the coach cancelled because the student asked or for their own
  /// reason: whose cancellation it counts as ("Lisa asked to cancel: Feeling
  /// unwell. Counts as Lisa's late cancellation."), else null.
  final String? reasonLine;
  final bool insideWindow;
  final int windowHours;
  final String? chargedLine;
  final int? waivedMinutes;
  final DateTime? waivedAt;
  final String? waivedLine;
  final WaiverInfo? waiver;

  /// The student reported that the coach didn't show up, and the coach agreed
  /// or didn't answer.
  bool get noShow => reason == 'coach_no_show';

  factory CancellationInfo.fromJson(Map<String, dynamic> json) {
    final waiver = jsonOptMap(json, 'waiver');
    return CancellationInfo(
      reason: jsonString(json, 'reason'),
      note: jsonOptString(json, 'note'),
      detailLabel: jsonOptString(json, 'detail_label'),
      cancelledAt: jsonInstant(json, 'cancelled_at'),
      cancelledBy: jsonOptString(json, 'cancelled_by'),
      cancelledByName: json.containsKey('cancelled_by_name')
          ? jsonOptString(json, 'cancelled_by_name')
          : null,
      reasonLine: jsonOptString(json, 'reason_line'),
      insideWindow: jsonBool(json, 'inside_window'),
      windowHours: jsonInt(json, 'window_hours'),
      chargedLine: jsonOptString(json, 'charged_line'),
      waivedMinutes: jsonOptInt(json, 'waived_minutes'),
      waivedAt: jsonOptInstant(json, 'waived_at'),
      waivedLine: jsonOptString(json, 'waived_line'),
      waiver: waiver == null ? null : WaiverInfo.fromJson(waiver),
    );
  }
}

/// A weather report on the lesson. The lesson stays confirmed.
class WeatherInfo {
  const WeatherInfo({
    required this.stoppedAt,
    required this.playedMinutes,
    required this.unplayedMinutes,
    required this.line,
    required this.waivedMinutes,
    required this.waivedAt,
    required this.waivedLine,
    required this.waiver,
  });

  final DateTime stoppedAt;
  final int playedMinutes;
  final int unplayedMinutes;
  final String line;
  final int? waivedMinutes;
  final DateTime? waivedAt;
  final String? waivedLine;
  final WaiverInfo? waiver;

  factory WeatherInfo.fromJson(Map<String, dynamic> json) {
    final waiver = jsonOptMap(json, 'waiver');
    return WeatherInfo(
      stoppedAt: jsonInstant(json, 'stopped_at'),
      playedMinutes: jsonInt(json, 'played_minutes'),
      unplayedMinutes: jsonInt(json, 'unplayed_minutes'),
      line: jsonString(json, 'line'),
      waivedMinutes: jsonOptInt(json, 'waived_minutes'),
      waivedAt: jsonOptInstant(json, 'waived_at'),
      waivedLine: jsonOptString(json, 'waived_line'),
      waiver: waiver == null ? null : WaiverInfo.fromJson(waiver),
    );
  }
}

/// What the coach is asked about a lesson besides a request, and where the
/// answer is sent (`POST /api/v1/coach/lessons/:id/[path]/agree` or
/// `/decline`).
enum StudentReportKind {
  weather('weather_report'),

  /// The coach didn't show up.
  noShow('no_show_report'),

  /// The student's card hold was lost close to the lesson: agreeing teaches
  /// it, declining calls it off.
  lostHold('lost_hold');

  const StudentReportKind(this.path);
  final String path;
}

/// A student's report waiting for the coach's answer. Both sentences are
/// written by the API.
class StudentReportInfo {
  const StudentReportInfo({
    required this.kind,
    required this.line,
    required this.answerByLine,
  });

  final StudentReportKind kind;

  /// What was reported, and what agreeing does.
  final String line;

  /// "Answer by 1:00 pm. If you don't, it is accepted."
  final String answerByLine;

  factory StudentReportInfo.fromJson(
    StudentReportKind kind,
    Map<String, dynamic> json,
  ) => StudentReportInfo(
    kind: kind,
    line: jsonString(json, 'line'),
    answerByLine: jsonString(json, 'answer_by_line'),
  );
}

/// The credit the coach can give back, or gave back, for a lesson they taught.
/// [waiver] is null once the 2 weeks are over.
class RefundInfo {
  const RefundInfo({
    required this.waivedMinutes,
    required this.waivedLine,
    required this.waiver,
  });

  final int? waivedMinutes;

  /// "Given back Sat 12 Dec: 0.5 credits refunded to Marcus."
  final String? waivedLine;
  final WaiverInfo? waiver;

  factory RefundInfo.fromJson(Map<String, dynamic> json) {
    final waiver = jsonOptMap(json, 'waiver');
    return RefundInfo(
      waivedMinutes: jsonOptInt(json, 'waived_minutes'),
      waivedLine: jsonOptString(json, 'waived_line'),
      waiver: waiver == null ? null : WaiverInfo.fromJson(waiver),
    );
  }
}

/// The answer of `GET /api/v1/coach/lessons/:id` (docs/api/README.md), parsed
/// strictly: a missing key or a wrong type is a [FormatException]. Every
/// sentence (payment, reschedule, waiver and weather lines) is written by the
/// backend; the app shows it as given.
/// What editing a lesson's details may cover.
class LessonEdit {
  const LessonEdit({required this.allLater, this.rateCents, this.priceHint});

  /// True for a lesson of an active series: this lesson or all later ones.
  final bool allLater;

  /// The lesson's price an hour, and what lowering it does. Null when it can't
  /// be lowered, and from a server older than this app.
  final int? rateCents;
  final String? priceHint;

  factory LessonEdit.fromJson(Map<String, dynamic> j) {
    final price = j.containsKey('price') ? jsonOptMap(j, 'price') : null;
    return LessonEdit(
      allLater: jsonStrings(j, 'scopes').contains('all_later'),
      rateCents: price == null ? null : jsonInt(price, 'hourly_rate_cents'),
      priceHint: price == null ? null : jsonString(price, 'hint'),
    );
  }
}

/// A disagreement about the lesson, every sentence ready-made by the backend
/// (docs/requirements.md, "Weather reports, coach no-show and contests").
class DisagreementInfo {
  const DisagreementInfo({
    required this.title,
    required this.line,
    required this.messages,
    this.addFiles,
  });

  final String title;

  /// Where it stands: "Lisa disagrees about this lesson. Send your side, then
  /// HiCoach decides."
  final String line;

  /// Who wrote what ("Lisa wrote", "HiCoach wrote"), oldest first.
  final List<DisagreementMessage> messages;

  /// Adding photos and PDFs to what the coach has sent; null when none can be.
  final AddFilesForm? addFiles;

  factory DisagreementInfo.fromJson(Map<String, dynamic> json) =>
      DisagreementInfo(
        title: jsonString(json, 'title'),
        line: jsonString(json, 'line'),
        messages: jsonList(json, 'messages', DisagreementMessage.fromJson),
        addFiles: AddFilesForm.maybe(json, 'add_files'),
      );
}

/// What one side wrote ("Lisa wrote"), with the photos and PDFs they sent.
class DisagreementMessage {
  const DisagreementMessage({
    required this.label,
    required this.text,
    required this.files,
  });

  final String label;
  final String text;

  /// Each with what it is called: "Photo 1", or a PDF's own name. The
  /// student's API names where it opens ([apiPath]); the coach's doesn't.
  final List<({String id, String label, String? apiPath})> files;

  factory DisagreementMessage.fromJson(Map<String, dynamic> json) =>
      DisagreementMessage(
        label: jsonString(json, 'label'),
        text: jsonString(json, 'text'),
        // Not sent by a backend from before 11 Dec 2026.
        files: json.containsKey('files')
            ? jsonList(
                json,
                'files',
                (f) => (
                  id: jsonString(f, 'id'),
                  label: jsonString(f, 'label'),
                  apiPath: f.containsKey('api_path')
                      ? jsonString(f, 'api_path')
                      : null,
                ),
              )
            : const [],
      );
}

/// Adding photos and PDFs that show what happened: what the form says, and how
/// many more the coach can add.
class AddFilesForm {
  const AddFilesForm({
    required this.label,
    required this.line,
    required this.left,
    required this.maxBytes,
  });

  final String label;
  final String line;
  final int left;
  final int maxBytes;

  /// Null when the coach can't add any, or the backend doesn't know of it yet.
  static AddFilesForm? maybe(Map<String, dynamic> json, String key) {
    final form = json.containsKey(key) ? jsonOptMap(json, key) : null;
    if (form == null) return null;
    return AddFilesForm(
      label: jsonString(form, 'label'),
      line: jsonString(form, 'line'),
      left: jsonInt(form, 'left'),
      maxBytes: jsonInt(form, 'max_bytes'),
    );
  }
}

/// What the form to disagree, or to answer the student, says.
class DisagreeForm {
  const DisagreeForm({
    required this.label,
    required this.title,
    required this.lines,
    required this.field,
    required this.maxLength,
    this.files,
  });

  /// The button that opens it: "Report", or "Send your side".
  final String label;
  final String title;
  final List<String> lines;
  final String field;
  final int maxLength;

  /// The photos and PDFs that can go with the words.
  final AddFilesForm? files;

  factory DisagreeForm.fromJson(Map<String, dynamic> json) => DisagreeForm(
    label: jsonString(json, 'label'),
    title: jsonString(json, 'title'),
    lines: jsonStrings(json, 'lines'),
    field: jsonString(json, 'field'),
    maxLength: jsonInt(json, 'max_length'),
    files: AddFilesForm.maybe(json, 'files'),
  );
}

class LessonDetails {
  const LessonDetails({
    required this.card,
    required this.place,
    required this.title,
    required this.sportName,
    required this.courtBooker,
    required this.payment,
    this.surcharge,
    required this.notes,
    required this.originalStartsAt,
    this.makeUpLine,
    required this.series,
    required this.reschedule,
    required this.cancellation,
    required this.weather,
    this.studentReport,
    this.studentNoShow,
    this.disagreement,
    this.disagree,
    this.refund,
    required this.cancel,
    required this.link,
    required this.edit,
    required this.actions,
    this.learner,
    this.calendarFileUrl,
    this.cardMissingLine,
  });

  final LessonCard card;

  /// Under "Card missing": what the coach can do and what happens to the
  /// lesson. Null when no card is missing, and from a backend that sends none.
  final String? cardMissingLine;

  /// The picked place behind the card's words, and the "Court or meeting
  /// point" line.
  final LessonPlace place;

  /// The lesson's own title, or "Tennis lesson". Never empty.
  final String title;
  final String sportName;
  final CourtBooker? courtBooker;
  final LessonPayment? payment;

  /// The lesson's distance charge; null when it has none.
  final LessonSurcharge? surcharge;
  final LessonNotes notes;

  /// Where the lesson was first booked, when it has moved.
  final DateTime? originalStartsAt;

  /// Which skipped lesson this one is in place of ("Instead of Chloe's Sat 26
  /// Dec lesson, which was skipped."). Null for any other lesson, and from a
  /// server from before 23 Dec 2026.
  final String? makeUpLine;
  final LessonSeriesInfo? series;
  final RescheduleInfo? reschedule;
  final CancellationInfo? cancellation;
  final WeatherInfo? weather;

  /// A student's report the coach hasn't answered (only one waits at a time);
  /// null otherwise.
  final StudentReportInfo? studentReport;

  /// What the coach recorded about the student not showing up, and who knows
  /// of it, both written by the API; null with nothing recorded, and from a
  /// backend that sends none.
  final ({String line, String note})? studentNoShow;

  /// What each side wrote when one disagrees about the lesson; null when
  /// nobody does.
  final DisagreementInfo? disagreement;

  /// The form to disagree in, or to answer the student in; null while the
  /// coach can't send anything.
  final DisagreeForm? disagree;

  /// A lesson that was taught: what the coach can give back, or gave back.
  final RefundInfo? refund;

  /// Null unless the lesson can be cancelled now.
  final CancelInfo? cancel;

  /// A lesson link waiting for the student: who it waits for and how to
  /// share it again. Null otherwise.
  final LessonLinkInfo? link;

  /// Whether the coach can change the title, notes, place and who books the
  /// court now, and for which lessons. Null when they can't.
  final LessonEdit? edit;
  final List<LessonAction> actions;

  /// Who the lesson is for; null from a backend that sends none.
  final ({String id, String name})? learner;

  /// "Add to calendar": the lesson's calendar file, for a coach whose
  /// lessons don't go into Google Calendar by themselves. Null otherwise, and
  /// from a backend that sends none.
  final String? calendarFileUrl;

  String? get paymentLine => payment?.line;

  factory LessonDetails.fromJson(Map<String, dynamic> json) {
    final courtBooker = jsonOptString(json, 'court_booker');
    final payment = jsonOptMap(json, 'payment');
    // Newer than the rest: a backend from before it sends none.
    final surcharge = json.containsKey('surcharge')
        ? jsonOptMap(json, 'surcharge')
        : null;
    final series = jsonOptMap(json, 'series');
    final reschedule = jsonOptMap(json, 'reschedule');
    final cancellation = jsonOptMap(json, 'cancellation');
    final weather = jsonOptMap(json, 'weather');
    // Newer than the rest: a backend from before it sends none.
    final studentWeather = json.containsKey('student_weather')
        ? jsonOptMap(json, 'student_weather')
        : null;
    final noShow = json.containsKey('no_show')
        ? jsonOptMap(json, 'no_show')
        : null;
    // Newer than the rest: a backend from before it sends none.
    final studentNoShow = json.containsKey('student_no_show')
        ? jsonOptMap(json, 'student_no_show')
        : null;
    // Newer than the rest: a backend from before it sends none.
    final lostHold = json.containsKey('lost_hold')
        ? jsonOptMap(json, 'lost_hold')
        : null;
    final disagreement = json.containsKey('disagreement')
        ? jsonOptMap(json, 'disagreement')
        : null;
    final disagree = json.containsKey('disagree')
        ? jsonOptMap(json, 'disagree')
        : null;
    // Newer than the rest: a backend from before it sends none.
    final refund = json.containsKey('refund')
        ? jsonOptMap(json, 'refund')
        : null;
    final cancel = jsonOptMap(json, 'cancel');
    final link = jsonOptMap(json, 'link');
    final edit = jsonOptMap(json, 'edit');
    final actions = jsonStrings(json, 'actions');
    // Newer than the rest: a backend from before it sends none.
    final learner = json.containsKey('learner')
        ? jsonOptMap(json, 'learner')
        : null;
    return LessonDetails(
      // Newer than the rest: a backend from before it sends none.
      calendarFileUrl: json.containsKey('calendar_file_url')
          ? jsonOptString(json, 'calendar_file_url')
          : null,
      learner: learner == null
          ? null
          : (id: jsonString(learner, 'id'), name: jsonString(learner, 'name')),
      card: LessonCard.fromJson(jsonMap(json, 'lesson')),
      cardMissingLine: json.containsKey('card_missing_line')
          ? jsonOptString(json, 'card_missing_line')
          : null,
      place: LessonPlace.fromJson(jsonOptMap(json, 'place')),
      title: jsonString(json, 'title'),
      sportName: jsonString(json, 'sport_name'),
      courtBooker: courtBooker == null
          ? null
          : CourtBooker.fromWire(courtBooker),
      payment: payment == null ? null : LessonPayment.fromJson(payment),
      surcharge: surcharge == null ? null : LessonSurcharge.fromJson(surcharge),
      notes: LessonNotes.fromJson(jsonMap(json, 'notes')),
      originalStartsAt: jsonOptInstant(json, 'original_starts_at'),
      makeUpLine: json.containsKey('make_up_line')
          ? jsonOptString(json, 'make_up_line')
          : null,
      series: series == null ? null : LessonSeriesInfo.fromJson(series),
      reschedule: reschedule == null
          ? null
          : RescheduleInfo.fromJson(reschedule),
      cancellation: cancellation == null
          ? null
          : CancellationInfo.fromJson(cancellation),
      weather: weather == null ? null : WeatherInfo.fromJson(weather),
      studentReport: noShow != null
          ? StudentReportInfo.fromJson(StudentReportKind.noShow, noShow)
          : lostHold != null
          ? StudentReportInfo.fromJson(StudentReportKind.lostHold, lostHold)
          : studentWeather != null
          ? StudentReportInfo.fromJson(
              StudentReportKind.weather,
              studentWeather,
            )
          : null,
      studentNoShow: studentNoShow == null
          ? null
          : (
              line: jsonString(studentNoShow, 'line'),
              note: jsonString(studentNoShow, 'note'),
            ),
      disagreement: disagreement == null
          ? null
          : DisagreementInfo.fromJson(disagreement),
      disagree: disagree == null ? null : DisagreeForm.fromJson(disagree),
      refund: refund == null ? null : RefundInfo.fromJson(refund),
      cancel: cancel == null ? null : CancelInfo.fromJson(cancel),
      link: link == null ? null : LessonLinkInfo.fromJson(link),
      edit: edit == null ? null : LessonEdit.fromJson(edit),
      actions: [for (final a in actions) ?LessonAction.fromWire(a)],
    );
  }
}
