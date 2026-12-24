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
  const LessonReschedule({
    required this.newStartsAt,
    required this.newEndsAt,
    this.byCoach = false,
  });

  final DateTime newStartsAt;
  final DateTime newEndsAt;

  /// The coach sent the request, so it waits for the student. False for a
  /// request from the student, which the coach has to answer (and for a
  /// server that doesn't say who asked).
  final bool byCoach;

  factory LessonReschedule.fromJson(Map<String, dynamic> json) =>
      LessonReschedule(
        newStartsAt: _time(json, 'new_starts_at'),
        newEndsAt: _time(json, 'new_ends_at'),
        byCoach: json['requested_by'] == 'coach',
      );
}

/// The message the coach can send a student when it has rained near the
/// lesson's place.
class RainAsk {
  const RainAsk({required this.label, required this.message});

  /// The button: "Ask Marcus about the court".
  final String label;

  /// The draft put in the chat with that student; the coach can change it
  /// before sending.
  final String message;

  factory RainAsk.fromJson(Map<String, dynamic> json) =>
      RainAsk(label: _string(json, 'label'), message: _string(json, 'message'));
}

/// Whether rain fell near the lesson's place in the last hour. Sent from
/// 1 hour before the lesson starts until it ends.
class RainCheck {
  const RainCheck({required this.rained, required this.line, this.ask});

  final bool rained;

  /// "Rain near Farrer Park Tennis Centre in the last hour", or "No rain near
  /// Farrer Park Tennis Centre as of 8:45 am".
  final String line;

  /// Null unless it rained.
  final RainAsk? ask;

  factory RainCheck.fromJson(Map<String, dynamic> json) {
    final ask = _optMap(json, 'ask');
    return RainCheck(
      rained: _bool(json, 'rained'),
      line: _string(json, 'line'),
      ask: ask == null ? null : RainAsk.fromJson(ask),
    );
  }
}

/// What a lesson card says about rain (docs/api/README.md, "Rain on a lesson
/// card"). Every sentence is written by the backend.
class LessonRain {
  const LessonRain({this.forecast, this.line, this.cardLine, this.check});

  /// NEA's forecast for the lesson's time, as the card shows it:
  /// "Thundery showers" or "No rain forecast".
  final String? forecast;

  /// What the lesson's page shows: "NEA's forecast: thundery showers".
  final String? line;

  /// The card's one line, the forecast and the rain check together:
  /// "Thundery showers · no rain as of 8:45 am". Null from a server older
  /// than it.
  final String? cardLine;
  final RainCheck? check;

  factory LessonRain.fromJson(Map<String, dynamic> json) {
    final check = _optMap(json, 'check');
    return LessonRain(
      forecast: _optString(json, 'forecast', required: false),
      line: _optString(json, 'line'),
      cardLine: _optString(json, 'card_line', required: false),
      check: check == null ? null : RainCheck.fromJson(check),
    );
  }
}

/// What a card-paid lesson earns (docs/api/README.md, "Money on a lesson
/// card"). The amounts and the sentence come from the backend; the app never
/// works them out.
class LessonMoney {
  const LessonMoney({
    required this.line,
    required this.cardCents,
    required this.coachReceivesCents,
  });

  /// What the card shows: "You earn S$76.12".
  final String line;

  /// What the student's card pays for the lesson.
  final int cardCents;

  /// What reaches the coach after HiCoach's fee.
  final int coachReceivesCents;

  factory LessonMoney.fromJson(Map<String, dynamic> json) => LessonMoney(
    line: _string(json, 'line'),
    cardCents: _int(json, 'card_cents'),
    coachReceivesCents: _int(json, 'coach_receives_cents'),
  );
}

/// Who "Send a package" opens for, from a lesson near the end of a package.
class PackageOffer {
  const PackageOffer({required this.learnerId, required this.payerId});

  final String learnerId;
  final String payerId;

  factory PackageOffer.fromJson(Map<String, dynamic> json) => PackageOffer(
    learnerId: _string(json, 'learner_id'),
    payerId: _string(json, 'payer_id'),
  );
}

/// What a lesson card says about the credit that pays for the lesson
/// (spec, "Money on the lesson card"): how far its package is, and what the
/// lesson puts in the wallet. The lines come ready to show.
class LessonCredit {
  const LessonCredit({
    required this.line,
    required this.doneMinutes,
    required this.totalMinutes,
    this.partLine,
    required this.walletLine,
    required this.offerLine,
    required this.unlockLine,
    required this.offer,
  });

  /// "3 hours left after this lesson", or "Paid with 1 h of credit" for
  /// credit that came from no package.
  final String line;

  /// The package's credit done once this lesson is taught, and all of it;
  /// both null for credit that came from no package.
  final int? doneMinutes;
  final int? totalMinutes;

  /// "Paid with 30 min of credit, then by card", for a package's lesson that
  /// a card pays for too; null otherwise, and from a server older than
  /// 24 Dec 2026.
  final String? partLine;

  /// "S$92.15 to your wallet", "Paid upfront", or null.
  final String? walletLine;

  /// "A good time to offer Marcus the next package", or null.
  final String? offerLine;

  /// "Finishing this package unlocks Paid upfront", or null.
  final String? unlockLine;

  /// Who to send the next package to; null when it isn't time.
  final PackageOffer? offer;

  /// How full the bar is, 0 to 1; null when there is no bar.
  double? get fraction {
    final done = doneMinutes;
    final total = totalMinutes;
    if (done == null || total == null || total <= 0) return null;
    return (done / total).clamp(0, 1).toDouble();
  }

  /// This lesson is the package's last.
  bool get finishes => totalMinutes != null && doneMinutes == totalMinutes;

  factory LessonCredit.fromJson(Map<String, dynamic> json) {
    final offer = _optMap(json, 'offer');
    return LessonCredit(
      line: _string(json, 'line'),
      doneMinutes: _optInt(json, 'done_minutes'),
      totalMinutes: _optInt(json, 'total_minutes'),
      partLine: _optString(json, 'part_line', required: false),
      walletLine: _optString(json, 'wallet_line'),
      offerLine: _optString(json, 'offer_line'),
      unlockLine: _optString(json, 'unlock_line'),
      offer: offer == null ? null : PackageOffer.fromJson(offer),
    );
  }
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
    this.learnerAge,
    String? placeLine,
    this.privateNoteFrom,
    this.rain,
    this.money,
    this.credit,
    this.weatherStopped = false,
    this.expired = false,
    this.newStudentTitle,
    this.cardMissing = false,
  }) : placeLine = placeLine ?? locationName;

  final String id;
  final DateTime startsAt;
  final DateTime endsAt;
  final String learnerName;

  /// The age a child reaches this year, "9 this year"; null for an adult, and
  /// for a child whose birth year the parent hasn't given.
  final String? learnerAge;
  final String? payerName;
  final String? locationName;

  /// The place with its court or meeting point: "Kallang Tennis Centre · Court
  /// 3". The place alone from a server from before it was sent.
  final String? placeLine;

  /// [placeLine], or "No place yet" on a booked lesson still to come, so the
  /// coach sees in a list that one has to be agreed.
  String? get placeOrMissing =>
      placeLine ??
      (status == LessonStatus.confirmed && !weatherStopped
          ? 'No place yet'
          : null);
  final String? privateNote;

  /// Set when [privateNote] is the note from the student's previous lesson,
  /// not this lesson's own: that lesson's day, "Sat 5 Dec".
  final String? privateNoteFrom;
  final LessonStatus status;
  final bool lateCancellation;

  /// Cancelled because nobody answered in time: the lesson was never booked.
  final bool expired;

  /// The title the coach typed for a lesson with somebody new who has no name
  /// yet, which tells one "New student" from another; null otherwise.
  final String? newStudentTitle;

  /// Weather stopped play. The chip says "Stopped by weather" in place of
  /// "Confirmed", and of "Completed" once the lesson is charged.
  final bool weatherStopped;

  /// The payer's card didn't move from the old app and the lesson's payment
  /// is waiting for one, so the coach can remind them.
  final bool cardMissing;
  final LessonSeries? series;
  final LessonReschedule? reschedule;

  /// The chance of rain and the rain check; null when there is nothing to say.
  final LessonRain? rain;

  /// What the lesson earns, for a card-paid lesson still to be taught; null
  /// when the card shows no money.
  final LessonMoney? money;

  /// How far the lesson's package is, for a lesson that credit pays for and
  /// that is still to be taught; null otherwise.
  final LessonCredit? credit;

  Duration get duration => endsAt.difference(startsAt);

  /// "Chloe (Lisa Moh)" when someone else pays, else the learner's name.
  String get nameLabel =>
      payerName == null ? learnerName : '$learnerName ($payerName)';

  /// [nameLabel] for a list, where two new students must differ: "New student
  /// · Mei's first lesson".
  String get whoLabel =>
      newStudentTitle == null ? nameLabel : '$nameLabel · $newStudentTitle';

  factory LessonCard.fromJson(Map<String, dynamic> json) {
    final series = _optMap(json, 'series');
    final reschedule = _optMap(json, 'reschedule');
    // Read only when sent, so a response from before it existed still loads.
    final rain = json.containsKey('rain') ? _optMap(json, 'rain') : null;
    final money = json.containsKey('money') ? _optMap(json, 'money') : null;
    final credit = json.containsKey('credit') ? _optMap(json, 'credit') : null;
    return LessonCard(
      id: _string(json, 'id'),
      startsAt: _time(json, 'starts_at'),
      endsAt: _time(json, 'ends_at'),
      learnerName: _string(json, 'learner_name'),
      // Read only when sent, so a response from before it existed still loads.
      learnerAge: _optString(json, 'learner_age', required: false),
      payerName: _optString(json, 'payer_name'),
      locationName: _optString(json, 'location_name'),
      placeLine: _optString(json, 'place_line', required: false),
      privateNote: _optString(json, 'private_note'),
      // Read only when sent, so a response from before it existed still loads.
      privateNoteFrom: json.containsKey('private_note_from')
          ? _optString(json, 'private_note_from')
          : null,
      status: LessonStatus.fromWire(_string(json, 'status')),
      lateCancellation: _bool(json, 'late_cancellation'),
      // Read only when sent, so a response from before it existed still loads.
      weatherStopped:
          json.containsKey('weather_stopped') && _bool(json, 'weather_stopped'),
      // Read only when sent, so a response from before they existed still loads.
      expired: json.containsKey('expired') && _bool(json, 'expired'),
      newStudentTitle: _optString(json, 'new_student_title', required: false),
      // Read only when sent, so a response from before it existed still loads.
      cardMissing:
          json.containsKey('card_missing') && _bool(json, 'card_missing'),
      series: series == null ? null : LessonSeries.fromJson(series),
      reschedule: reschedule == null
          ? null
          : LessonReschedule.fromJson(reschedule),
      rain: rain == null ? null : LessonRain.fromJson(rain),
      money: money == null ? null : LessonMoney.fromJson(money),
      credit: credit == null ? null : LessonCredit.fromJson(credit),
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

int? _optInt(Map<String, dynamic> j, String key) {
  if (!j.containsKey(key)) throw FormatException('"$key" is missing');
  final v = j[key];
  if (v == null || v is int) return v as int?;
  throw FormatException('"$key" must be a whole number or null, got $v');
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
