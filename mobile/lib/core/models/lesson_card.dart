/// Where a lesson stands. Comes from the backend; the app never works it out.
enum LessonStatus {
  waitingForCoach('waiting_for_coach'),
  waitingForStudent('waiting_for_student'),
  confirmed('confirmed'),
  completed('completed'),
  cancelled('cancelled'),
  declined('declined');

  const LessonStatus(this.wire);
  final String wire;

  /// An unknown value is a [FormatException], never a silent default.
  static LessonStatus fromWire(String value) {
    for (final s in values) {
      if (s.wire == value) return s;
    }
    throw FormatException('Unknown lesson status "$value"');
  }
}

/// The repeat rule of a series lesson. [startsOn] (`YYYY-MM-DD`) is only on
/// series requests.
class LessonSeries {
  const LessonSeries({required this.weekday, this.startsOn});

  /// 1 = Monday .. 7 = Sunday.
  final int weekday;
  final String? startsOn;

  factory LessonSeries.fromJson(Map<String, dynamic> json) {
    final weekday = _int(json, 'weekday');
    if (weekday < 1 || weekday > 7) {
      throw FormatException('series.weekday out of range: $weekday');
    }
    return LessonSeries(
      weekday: weekday,
      startsOn: _optString(json, 'starts_on', required: false),
    );
  }
}

/// A proposed new time while a reschedule request waits for an answer.
class LessonReschedule {
  const LessonReschedule({required this.newStartsAt, required this.newEndsAt});

  final DateTime newStartsAt;
  final DateTime newEndsAt;

  factory LessonReschedule.fromJson(Map<String, dynamic> json) =>
      LessonReschedule(
        newStartsAt: _time(json, 'new_starts_at'),
        newEndsAt: _time(json, 'new_ends_at'),
      );
}

/// The lesson card every coach endpoint returns (docs/api/README.md).
/// Times are instants (UTC); show them through `SgFormat.toSingapore`.
class LessonCard {
  const LessonCard({
    required this.id,
    required this.startsAt,
    required this.endsAt,
    required this.learnerName,
    required this.payerName,
    required this.locationName,
    required this.privateNote,
    required this.status,
    required this.lateCancellation,
    required this.series,
    required this.reschedule,
    this.privateNoteFrom,
  });

  final String id;
  final DateTime startsAt;
  final DateTime endsAt;
  final String learnerName;
  final String? payerName;
  final String? locationName;
  final String? privateNote;

  /// Set when [privateNote] is the note from the student's previous lesson,
  /// not this lesson's own: that lesson's day, "Sat 5 Dec".
  final String? privateNoteFrom;
  final LessonStatus status;
  final bool lateCancellation;
  final LessonSeries? series;
  final LessonReschedule? reschedule;

  Duration get duration => endsAt.difference(startsAt);

  /// "Chloe (Lisa Moh)" when someone else pays, else the learner's name.
  String get whoLabel =>
      payerName == null ? learnerName : '$learnerName ($payerName)';

  factory LessonCard.fromJson(Map<String, dynamic> json) {
    final series = _optMap(json, 'series');
    final reschedule = _optMap(json, 'reschedule');
    return LessonCard(
      id: _string(json, 'id'),
      startsAt: _time(json, 'starts_at'),
      endsAt: _time(json, 'ends_at'),
      learnerName: _string(json, 'learner_name'),
      payerName: _optString(json, 'payer_name'),
      locationName: _optString(json, 'location_name'),
      privateNote: _optString(json, 'private_note'),
      // Read only when sent, so a response from before it existed still loads.
      privateNoteFrom: json.containsKey('private_note_from')
          ? _optString(json, 'private_note_from')
          : null,
      status: LessonStatus.fromWire(_string(json, 'status')),
      lateCancellation: _bool(json, 'late_cancellation'),
      series: series == null ? null : LessonSeries.fromJson(series),
      reschedule: reschedule == null
          ? null
          : LessonReschedule.fromJson(reschedule),
    );
  }
}

// Strict readers: a missing key or a wrong type is a FormatException.

String _string(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is String) return v;
  throw FormatException('"$key" must be a string, got $v');
}

String? _optString(Map<String, dynamic> j, String key, {bool required = true}) {
  if (required && !j.containsKey(key)) {
    throw FormatException('"$key" is missing');
  }
  final v = j[key];
  if (v == null || v is String) return v as String?;
  throw FormatException('"$key" must be a string or null, got $v');
}

int _int(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is int) return v;
  throw FormatException('"$key" must be a whole number, got $v');
}

bool _bool(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is bool) return v;
  throw FormatException('"$key" must be true or false, got $v');
}

Map<String, dynamic>? _optMap(Map<String, dynamic> j, String key) {
  if (!j.containsKey(key)) throw FormatException('"$key" is missing');
  final v = j[key];
  if (v == null) return null;
  if (v is Map<String, dynamic>) return v;
  throw FormatException('"$key" must be an object or null, got $v');
}

DateTime _time(Map<String, dynamic> j, String key) {
  final text = _string(j, key);
  final t = DateTime.tryParse(text);
  if (t == null) throw FormatException('"$key" is not a date and time: $text');
  return t.toUtc();
}
