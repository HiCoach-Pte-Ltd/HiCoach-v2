import '../../core/models/json_fields.dart';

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

  /// "Parent of Chloe", or null when the learner pays.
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

/// What New lesson starts with besides the student, when it is opened for
/// a lesson that was cancelled (a holiday change's "Stays cancelled"): its
/// sport, place, time and length. The coach can change any of it. It goes
/// in the address, so New lesson opens the same way after a reload.
class LinkPrefill {
  const LinkPrefill({
    this.sportId,
    this.placeId,
    this.placeName,
    this.placeDetail,
    this.startsAt,
    this.minutes,
  });

  final String? sportId;

  /// The saved place; null for a place that was only typed.
  final String? placeId;
  final String? placeName;
  final String? placeDetail;
  final DateTime? startsAt;
  final int? minutes;

  Map<String, String> toQuery() => {
    'sport': ?sportId,
    'place': ?placeId,
    'place_name': ?placeName,
    'detail': ?placeDetail,
    if (startsAt != null) 'starts_at': startsAt!.toUtc().toIso8601String(),
    if (minutes != null) 'minutes': '$minutes',
  };

  /// Null when the address carries none of it.
  static LinkPrefill? fromQuery(Map<String, String> q) {
    final prefill = LinkPrefill(
      sportId: q['sport'],
      placeId: q['place'],
      placeName: q['place_name'],
      placeDetail: q['detail'],
      startsAt: DateTime.tryParse(q['starts_at'] ?? ''),
      minutes: int.tryParse(q['minutes'] ?? ''),
    );
    return prefill.toQuery().isEmpty ? null : prefill;
  }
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
  });

  /// Why the link can't be sent for this time (the API's sentence), or null.
  final String? refusal;
  final List<String> warnings;

  /// "S$80".
  final String price;
  final String priceLine;

  /// The rate [price] is at: the one sent for this link, or the coach's.
  final int hourlyRateCents;

  /// The coach's rate for the sport, which the rate box starts with.
  final int usualHourlyRateCents;

  factory LinkCheck.fromJson(Map<String, dynamic> j) {
    final refusal = jsonOptMap(j, 'refusal');
    return LinkCheck(
      refusal: refusal == null ? null : jsonString(refusal, 'message'),
      warnings: jsonStrings(j, 'warnings'),
      price: jsonString(j, 'price'),
      priceLine: jsonString(j, 'price_line'),
      hourlyRateCents: jsonInt(j, 'hourly_rate_cents'),
      usualHourlyRateCents: jsonInt(j, 'usual_hourly_rate_cents'),
    );
  }
}

/// The lowest and highest hourly rate, in cents: S$1.04 (the minimum
/// charge) to S$1,000, as the API allows.
const minRateCents = 104;
const maxRateCents = 100000;

/// A rate as the rate box shows it: 8000 is "80", 9250 is "92.50".
String rateBoxText(int cents) => cents % 100 == 0
    ? '${cents ~/ 100}'
    : '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

/// What the coach typed in the rate box, in cents ("80", "92.5", "S$1,000"),
/// or null when it isn't a rate from S$1.04 to S$1,000.
int? parseRateCents(String text) {
  final cents = parsePriceCents(text);
  return cents != null && cents >= minRateCents && cents <= maxRateCents
      ? cents
      : null;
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

  /// "Waiting for Lisa Moh to confirm".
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
  });

  final String slug;
  final String url;
  final String shown;
  final String message;

  factory BookingPage.fromJson(Map<String, dynamic> j) => BookingPage(
    slug: jsonString(j, 'slug'),
    url: jsonString(j, 'url'),
    shown: jsonString(j, 'shown'),
    message: jsonString(j, 'message'),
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
