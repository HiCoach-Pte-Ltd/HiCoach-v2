import '../../core/models/class_card.dart';
import '../../core/models/lesson_card.dart';
import '../setup/setup_models.dart';

/// The answer of `GET /api/v1/coach/home` (docs/api/README.md), parsed
/// strictly: a missing key or a wrong type is a [FormatException]. Money is
/// whole cents; times are instants (show them through `SgFormat.toSingapore`).
class HomeSummary {
  const HomeSummary({
    required this.firstName,
    required this.photoUrl,
    required this.date,
    required this.lessons,
    this.groupClasses = const [],
    required this.nextLesson,
    this.nextClass,
    required this.walletCents,
    this.pendingCents = 0,
    this.canWithdraw = false,
    this.failedLine,
    required this.withdrawBy,
    required this.paidOn,
    required this.monthName,
    required this.earnedCents,
    required this.bookedCents,
    required this.bestMonthCents,
    this.bestSinceMoving = false,
    this.oldAppLine,
    required this.students,
    required this.requestsWaiting,
    required this.unreadMessages,
    required this.calendarConnected,
    required this.setup,
    this.rainLoading = false,
  });

  final String firstName;
  final String? photoUrl;

  /// Today's Singapore date, as midnight UTC of that date (read year, month,
  /// day and weekday from it directly).
  final DateTime date;

  /// Today's lessons, in start order.
  final List<LessonCard> lessons;

  /// The first lesson on a later day than today, or null when there is none.
  /// The API always sends it; the screen shows it when today is free.
  final LessonCard? nextLesson;

  /// Today's group classes, in start order; the screen shows them with the
  /// lessons, by start time.
  final List<ClassCard> groupClasses;

  /// A class with a student in it on a later day that comes before
  /// [nextLesson]; the screen then shows it as what is next.
  final ClassCard? nextClass;

  /// What can be withdrawn now: the Wallet tab's available amount.
  final int walletCents;

  /// Money still in its 48-hour wait, shown beside the wallet.
  final int pendingCents;

  /// False when there is nothing to withdraw, so Home drops its prompt.
  final bool canWithdraw;

  /// "S$228.36 couldn't be paid: check your bank account." while a withdrawal
  /// waits for the coach to put the account right; null otherwise, and from an
  /// older backend.
  final String? failedLine;
  final DateTime withdrawBy;

  /// The Sunday pay day, as midnight UTC of that date.
  final DateTime paidOn;
  final String monthName;

  /// Earned this month to date, after HiCoach's fee, worked out by the backend.
  /// Null when the coach has never earned: show no figure, never S$0.
  final int? earnedCents;

  /// Booked this month but not yet earned, after the fee; 0 when nothing is.
  final int bookedCents;

  /// The best earlier month. Null when there is no earlier month.
  final int? bestMonthCents;

  /// The coach moved from the old app, whose months aren't in
  /// [bestMonthCents]. False from a backend that doesn't send it.
  final bool bestSinceMoving;

  /// "What you earned in the old app isn't counted here." in the month a coach
  /// was moved from it; null in any other, and from an older backend.
  final String? oldAppLine;

  /// The "Your students" card. Null when there is nothing to show (and from a
  /// server that doesn't send it yet): Home then draws no card.
  final HomeStudents? students;
  final int requestsWaiting;

  /// Chat messages the coach hasn't read, for the Messages tab's badge.
  final int unreadMessages;
  final bool calendarConnected;

  /// The set-up path; Home shows "Get set up" while it isn't complete.
  final SetupProgress setup;

  /// The server is reading the weather for these lessons right now, so loading
  /// Home again in a moment shows it.
  final bool rainLoading;

  factory HomeSummary.fromJson(Map<String, dynamic> json) {
    final coach = _map(json, 'coach');
    final today = _map(json, 'today');
    final money = _map(json, 'money');
    final month = _map(json, 'month');
    final lessons = today['lessons'];
    if (lessons is! List) {
      throw FormatException('"lessons" must be a list, got $lessons');
    }
    return HomeSummary(
      firstName: _string(coach, 'first_name'),
      photoUrl: _optString(coach, 'photo_url'),
      date: _date(today, 'date'),
      lessons: [
        for (final l in lessons)
          if (l is Map<String, dynamic>)
            LessonCard.fromJson(l)
          else
            throw FormatException('a lesson must be an object, got $l'),
      ],
      nextLesson: _optLesson(today, 'next_lesson'),
      groupClasses: ClassCard.listFromJson(today, 'group_classes'),
      nextClass: ClassCard.optFromJson(today, 'next_class'),
      walletCents: _signedCents(money, 'wallet_cents'),
      pendingCents: _signedCents(money, 'pending_cents'),
      canWithdraw: _bool(money, 'can_withdraw'),
      withdrawBy: _instant(money, 'withdraw_by'),
      failedLine: money['failed_line'] as String?,
      paidOn: _date(money, 'paid_on'),
      monthName: _string(month, 'name'),
      earnedCents: _optCents(month, 'earned_cents'),
      bookedCents: _cents(month, 'booked_cents'),
      bestMonthCents: _optCents(month, 'best_month_cents'),
      bestSinceMoving:
          month.containsKey('best_since_moving') &&
          _bool(month, 'best_since_moving'),
      oldAppLine: month['old_app_line'] == null
          ? null
          : _string(month, 'old_app_line'),
      students: json['students'] == null
          ? null
          : HomeStudents.fromJson(_map(json, 'students')),
      requestsWaiting: _count(json, 'requests_waiting'),
      // An answer from before chat was built has none.
      unreadMessages: json['unread_messages'] == null
          ? 0
          : _count(json, 'unread_messages'),
      calendarConnected: _bool(json, 'calendar_connected'),
      setup: SetupProgress.fromJson(_map(json, 'setup')),
      // Not sent by a server older than it.
      rainLoading: json['rain_loading'] != null && _bool(json, 'rain_loading'),
    );
  }
}

/// Home's "Your students" card (docs/requirements.md, "Coach Home, lesson
/// cards and earnings data, 8 Dec 2026"), worked out by the backend.
class HomeStudents {
  const HomeStudents({
    required this.heading,
    required this.top,
    required this.lines,
  });

  /// "Top by earnings in December".
  final String heading;

  /// Up to five students, the one the coach earned most from first.
  final List<TopStudent> top;

  /// Sentences the coach can act on, shown as sent; empty when none apply.
  final List<String> lines;

  factory HomeStudents.fromJson(Map<String, dynamic> json) {
    final top = json['top'];
    final lines = json['lines'];
    if (top is! List) {
      throw FormatException('"top" must be a list, got $top');
    }
    if (lines is! List) {
      throw FormatException('"lines" must be a list, got $lines');
    }
    return HomeStudents(
      heading: _string(json, 'heading'),
      top: [
        for (final s in top)
          if (s is Map<String, dynamic>)
            TopStudent(
              name: _string(s, 'name'),
              earnedCents: _cents(s, 'earned_cents'),
              note: s.containsKey('note') ? _optString(s, 'note') : null,
            )
          else
            throw FormatException('a student must be an object, got $s'),
      ],
      lines: [
        for (final l in lines)
          if (l is String)
            l
          else
            throw FormatException('a line must be a string, got $l'),
      ],
    );
  }
}

/// One student in the ranking, with what the coach earned from their lessons
/// this month, after HiCoach's fee.
class TopStudent {
  const TopStudent({required this.name, required this.earnedCents, this.note});

  final String name;
  final int earnedCents;

  /// "Last lesson Sat 5 Dec", only when another in the ranking has the name.
  final String? note;
}

// Strict readers: a missing key or a wrong type is a FormatException.

Map<String, dynamic> _map(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is Map<String, dynamic>) return v;
  throw FormatException('"$key" must be an object, got $v');
}

LessonCard? _optLesson(Map<String, dynamic> j, String key) {
  if (!j.containsKey(key)) throw FormatException('"$key" is missing');
  final v = j[key];
  if (v == null) return null;
  if (v is Map<String, dynamic>) return LessonCard.fromJson(v);
  throw FormatException('"$key" must be a lesson or null, got $v');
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

int _cents(Map<String, dynamic> j, String key) => _count(j, key);

/// Below zero when payments that went back took more than came in.
int _signedCents(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is int) return v;
  throw FormatException('"$key" must be whole cents, got $v');
}

int? _optCents(Map<String, dynamic> j, String key) {
  if (!j.containsKey(key)) throw FormatException('"$key" is missing');
  return j[key] == null ? null : _signedCents(j, key);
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
