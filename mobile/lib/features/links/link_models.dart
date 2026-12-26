import '../../core/api/api_client.dart';
import '../../core/api/send_once.dart';
import '../../core/models/json_fields.dart';
import '../schedule/schedule_models.dart' show ScheduleData;
import '../setup/setup_models.dart' show ToBook;

/// One of the coach's students, for New lesson's picker
/// (`GET /api/v1/coach/students`): who pays, and who learns.
class StudentOption {
  const StudentOption({
    required this.learnerId,
    required this.payerId,
    required this.name,
    required this.learnerName,
    required this.line,
    required this.forChild,
    this.learnerAge,
  });

  final String learnerId;
  final String payerId;

  /// Who pays ("Lisa Moh").
  final String name;
  final String learnerName;

  /// The age a child reaches this year, "9 this year"; null when not known.
  final String? learnerAge;

  /// "Parent of Chloe", or null when the learner pays. When two of the coach's
  /// students have the same name it says when their last lesson was too.
  final String? line;
  final bool forChild;

  /// Under the payer's name: "Parent of Chloe · 9 this year".
  String? get detail {
    final parts = [?line, ?learnerAge];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  factory StudentOption.fromJson(Map<String, dynamic> j) => StudentOption(
    learnerId: jsonString(j, 'learner_id'),
    payerId: jsonString(j, 'payer_id'),
    name: jsonString(j, 'name'),
    learnerName: jsonString(j, 'learner_name'),
    line: jsonOptString(j, 'line'),
    forChild: jsonBool(j, 'for_child'),
    // Read only when sent, so a response from before it existed still loads.
    learnerAge: j.containsKey('learner_age')
        ? jsonOptString(j, 'learner_age')
        : null,
  );

  static List<StudentOption> listFromJson(Map<String, dynamic> j) =>
      jsonList(j, 'students', StudentOption.fromJson);
}

/// The coach's students as the API sends them, matching [name] when it isn't
/// empty. The name goes in the body, out of the address, which servers log.
/// [forLesson] leaves out who a lesson can't be sent to.
Future<Map<String, dynamic>> findStudents(
  ApiClient api,
  String name, {
  bool forLesson = false,
}) => name.isEmpty
    ? api.get(
        '/api/v1/coach/students',
        query: forLesson ? {'for_lesson': 'true'} : null,
      )
    : api.post(
        '/api/v1/coach/students/search',
        body: {'query': name, if (forLesson) 'for_lesson': true},
        asks: true,
      );

/// How many of the coach's students a form lists before they search.
const studentsShown = 8;

/// Under a search for one of the coach's people that finds nobody. Every such
/// search looks at the students' names and at those of the parents who pay.
const noStudentFound = 'No student or parent with that name.';

/// Under a list of people that the API cut short ([json]'s `more`): how many
/// are on show, of how many isn't said. Null when everybody is there.
String? notEverybodyLine(Map<String, dynamic> json, {required int shown}) =>
    json['more'] == true
    ? 'Showing $shown people. Search by name to find the rest.'
    : null;

/// What the list of students leaves unsaid: that nobody matches the [name]
/// typed, or that only the first [studentsShown] of the [found] are on show.
/// Null when the list speaks for itself. No total: the API sends 50 at most.
String? studentListLine({required int found, required String name}) {
  final searched = name.trim().isNotEmpty;
  if (found == 0) return searched ? noStudentFound : null;
  if (found <= studentsShown) return null;
  return searched
      ? 'Showing the first $studentsShown. Type more of the name to find the '
            'rest.'
      : 'Showing the first $studentsShown. Search by name to find the rest.';
}

/// The ids of what the coach's schedule has at [startsAt] (as the form sends
/// it), of the kind [pick] takes: whether a lesson link or a class whose
/// answer was lost was made ([SendOnce]).
Future<Set<String>> scheduledAt(
  ApiClient api,
  String startsAt,
  Iterable<(String id, DateTime startsAt)> Function(ScheduleData schedule) pick,
) async {
  final day = startsAt.substring(0, 10);
  final schedule = ScheduleData.fromJson(
    await api.get('/api/v1/coach/schedule', query: {'from': day, 'to': day}),
  );
  final at = DateTime.parse(startsAt);
  return {
    for (final (id, starts) in pick(schedule))
      if (starts.isAtSameMomentAs(at)) id,
  };
}

/// What `GET /api/v1/coach/lesson_links/check` says about a time.
class LinkCheck {
  const LinkCheck({
    required this.refusal,
    required this.warnings,
    required this.price,
    required this.priceLine,
    required this.hourlyRateCents,
    required this.usualHourlyRateCents,
    this.pickStart = false,
    this.confirm,
    this.shown,
  });

  /// Why the link can't be sent for this time (the API's sentence), or null.
  final String? refusal;
  final List<String> warnings;

  /// "S$80".
  final String price;
  final String priceLine;

  /// [priceLine] sends the coach to pick where their trips start.
  final bool pickStart;

  /// The rate [price] is at: the one sent for this link, or the coach's.
  final int hourlyRateCents;

  /// The coach's rate for the sport, which the rate box starts with.
  final int usualHourlyRateCents;

  /// What the API says about booking it as confirmed for the student picked;
  /// null when it says nothing.
  final ConfirmOffer? confirm;

  /// The weeks this says are left out, sent back as it is with the form: when
  /// they have changed since, nothing is made ([shownChanged]).
  final String? shown;

  factory LinkCheck.fromJson(Map<String, dynamic> j) {
    final refusal = jsonOptMap(j, 'refusal');
    return LinkCheck(
      refusal: refusal == null ? null : jsonString(refusal, 'message'),
      warnings: jsonStrings(j, 'warnings'),
      price: jsonString(j, 'price'),
      priceLine: jsonString(j, 'price_line'),
      pickStart: j['price_line_opens'] == 'trips_start',
      hourlyRateCents: jsonInt(j, 'hourly_rate_cents'),
      usualHourlyRateCents: jsonInt(j, 'usual_hourly_rate_cents'),
      // Read only when sent, so a response from before it existed still loads.
      confirm: j['confirm'] is Map<String, dynamic>
          ? ConfirmOffer.fromJson(j['confirm'] as Map<String, dynamic>)
          : null,
      shown: j['shown'] as String?,
    );
  }
}

/// Booking a lesson as confirmed, paid with the student's credit, as the
/// check words it (docs/requirements.md, "Lessons the coach confirms"). Every
/// sentence is the API's.
class ConfirmOffer {
  const ConfirmOffer({
    required this.allowed,
    required this.line,
    this.button,
    this.question,
    this.lines = const [],
    this.heading,
    this.priceNote,
  });

  /// False: [line] says why it goes out as a lesson link instead.
  final bool allowed;
  final String line;

  /// The button's words, and the sheet that asks first: its question and
  /// what it says. Sent only when [allowed].
  final String? button;
  final String? question;
  final List<String> lines;

  /// The form's heading, which then speaks of sending it and of booking it as
  /// confirmed. Sent only when [allowed].
  final String? heading;

  /// The note under the price: what the credit pays for, both ways when
  /// [allowed]. Null when the student can't be booked in right now.
  final String? priceNote;

  factory ConfirmOffer.fromJson(Map<String, dynamic> j) {
    final allowed = jsonBool(j, 'allowed');
    return ConfirmOffer(
      allowed: allowed,
      line: jsonString(j, 'line'),
      button: allowed ? jsonString(j, 'button') : null,
      question: allowed ? jsonString(j, 'question') : null,
      lines: allowed ? jsonStrings(j, 'lines') : const [],
      heading: allowed ? jsonString(j, 'heading') : null,
      priceNote: j.containsKey('price_note')
          ? jsonString(j, 'price_note')
          : null,
    );
  }
}

/// The highest hourly rate, in cents: S$1,000. The lowest follows HiCoach's
/// fee, which can change, so only the API knows it: a rate under it is sent
/// and the API's own sentence says what the lowest is.
const maxRateCents = 100000;

/// A rate as the rate box shows it: 8000 is "80", 9250 is "92.50".
String rateBoxText(int cents) => cents % 100 == 0
    ? '${cents ~/ 100}'
    : '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

/// What the coach typed in the rate box, in cents ("80", "92.5", "S$1,000"),
/// or null when it isn't an amount above zero, up to S$1,000.
int? parseRateCents(String text) {
  final cents = parsePriceCents(text);
  return cents != null && cents > 0 && cents <= maxRateCents ? cents : null;
}

/// An amount the coach typed, in cents, or null when it isn't one. What it
/// may be is the API's to say.
int? parsePriceCents(String text) {
  final plain = text
      .trim()
      .replaceFirst(RegExp(r'^(S\$|\$)', caseSensitive: false), '')
      .replaceAll(',', '')
      .trim();
  final m = RegExp(r'^(\d{1,5})(?:\.(\d{1,2}))?$').firstMatch(plain);
  if (m == null) return null;
  return int.parse(m[1]!) * 100 + int.parse((m[2] ?? '0').padRight(2, '0'));
}

/// How to share a lesson link: its address and the ready-made message.
class LinkShare {
  const LinkShare({
    required this.url,
    required this.shown,
    required this.code,
    required this.heading,
    required this.message,
  });

  final String url;

  /// The address without `https://` ("hicoach.app/l/K7QM4-XP2RD").
  final String shown;
  final String code;

  /// "Chloe's serve with Daniel Reyes".
  final String heading;

  /// The message, with the address at its end.
  final String message;

  factory LinkShare.fromJson(Map<String, dynamic> j) => LinkShare(
    url: jsonString(j, 'url'),
    shown: jsonString(j, 'shown'),
    code: jsonString(j, 'code'),
    heading: jsonString(j, 'heading'),
    message: jsonString(j, 'message'),
  );
}

/// A lesson link still waiting for the student, on the lesson's details.
class LessonLinkInfo {
  const LessonLinkInfo({
    required this.share,
    required this.waitingLine,
    required this.lines,
  });

  final LinkShare share;

  /// "Waiting for Lisa Moh to accept".
  final String waitingLine;

  /// What waiting means: others can still book; when the link closes.
  final List<String> lines;

  factory LessonLinkInfo.fromJson(Map<String, dynamic> j) => LessonLinkInfo(
    share: LinkShare.fromJson(j),
    waitingLine: jsonString(j, 'waiting_line'),
    lines: jsonStrings(j, 'lines'),
  );
}

/// The coach's booking page address (`GET /api/v1/coach/booking_page`).
class BookingPage {
  const BookingPage({
    required this.slug,
    required this.url,
    required this.shown,
    required this.message,
    this.toBook,
    this.findCoachLine,
  });

  final String slug;
  final String url;
  final String shown;
  final String message;

  /// That strangers find the coach in Find a coach, and where to turn it
  /// off. Null while they can't, and from an older server.
  final String? findCoachLine;

  /// What is missing before students can book here, or null when they can.
  final ToBook? toBook;

  factory BookingPage.fromJson(Map<String, dynamic> j) => BookingPage(
    slug: jsonString(j, 'slug'),
    url: jsonString(j, 'url'),
    shown: jsonString(j, 'shown'),
    message: jsonString(j, 'message'),
    toBook: ToBook.maybe(j),
    findCoachLine: j['find_coach_line'] as String?,
  );
}

/// Someone on the Invite list.
class InvitedStudent {
  const InvitedStudent({
    required this.id,
    required this.name,
    required this.mobile,
    required this.sent,
    required this.message,
    required this.whatsappUrl,
  });

  final String id;
  final String name;

  /// "+6591234567".
  final String mobile;
  final bool sent;

  /// The message with this student's own name.
  final String message;

  /// Opens this student's WhatsApp chat with [message] ready.
  final String whatsappUrl;

  factory InvitedStudent.fromJson(Map<String, dynamic> j) => InvitedStudent(
    id: jsonString(j, 'id'),
    name: jsonString(j, 'name'),
    mobile: jsonString(j, 'mobile'),
    sent: jsonBool(j, 'sent'),
    message: jsonString(j, 'message'),
    whatsappUrl: jsonString(j, 'whatsapp_url'),
  );
}

/// The Invite screen: the booking page and the students to invite
/// (`GET /api/v1/coach/invited_students`).
class InviteList {
  const InviteList({
    required this.bookingPage,
    required this.students,
    required this.sentCount,
  });

  final BookingPage bookingPage;
  final List<InvitedStudent> students;
  final int sentCount;

  factory InviteList.fromJson(Map<String, dynamic> j) => InviteList(
    bookingPage: BookingPage.fromJson(jsonMap(j, 'booking_page')),
    students: jsonList(j, 'students', InvitedStudent.fromJson),
    sentCount: jsonInt(j, 'sent_count'),
  );
}

/// "+6591234567" as "+65 9123 4567"; other numbers as given.
String showMobile(String mobile) {
  final sg = RegExp(r'^\+65(\d{4})(\d{4})$').firstMatch(mobile);
  return sg == null ? mobile : '+65 ${sg[1]} ${sg[2]}';
}
