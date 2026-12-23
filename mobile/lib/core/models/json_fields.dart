/// Strict readers for API answers: a missing key or a wrong type is a
/// [FormatException], never a silent default. A key that may be `null` must
/// still be present.
library;

import '../api/api_error.dart';

/// An answer that came but that the app can't read.
const unexpectedAnswer = ApiError('unexpected_response', unreadableAnswer, 200);

/// What [read] makes of an answer; [unexpectedAnswer] when it can't be read.
T readAnswer<T>(T Function() read) {
  try {
    return read();
  } on FormatException {
    throw unexpectedAnswer;
  }
}

Map<String, dynamic> jsonMap(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is Map<String, dynamic>) return v;
  throw FormatException('"$key" must be an object, got $v');
}

Map<String, dynamic>? jsonOptMap(Map<String, dynamic> j, String key) {
  if (!j.containsKey(key)) throw FormatException('"$key" is missing');
  final v = j[key];
  if (v == null) return null;
  if (v is Map<String, dynamic>) return v;
  throw FormatException('"$key" must be an object or null, got $v');
}

String jsonString(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is String) return v;
  throw FormatException('"$key" must be a string, got $v');
}

String? jsonOptString(Map<String, dynamic> j, String key) {
  if (!j.containsKey(key)) throw FormatException('"$key" is missing');
  final v = j[key];
  if (v == null || v is String) return v as String?;
  throw FormatException('"$key" must be a string or null, got $v');
}

int jsonInt(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is int) return v;
  throw FormatException('"$key" must be a whole number, got $v');
}

int? jsonOptInt(Map<String, dynamic> j, String key) {
  if (!j.containsKey(key)) throw FormatException('"$key" is missing');
  return j[key] == null ? null : jsonInt(j, key);
}

/// `shown_cents`: what the screen says the card pays. The app sends it back as
/// it came, and the server takes nothing when it is no longer that. Read only
/// when sent, so an answer from before it existed loads.
int? jsonShownCents(Map<String, dynamic> j) =>
    j.containsKey('shown_cents') ? jsonOptInt(j, 'shown_cents') : null;

bool jsonBool(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is bool) return v;
  throw FormatException('"$key" must be true or false, got $v');
}

List<T> jsonList<T>(
  Map<String, dynamic> j,
  String key,
  T Function(Map<String, dynamic>) read,
) {
  final v = j[key];
  if (v is! List) throw FormatException('"$key" must be a list, got $v');
  return [
    for (final e in v)
      if (e is Map<String, dynamic>)
        read(e)
      else
        throw FormatException('"$key" must hold objects, got $e'),
  ];
}

List<String> jsonStrings(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is! List || v.any((e) => e is! String)) {
    throw FormatException('"$key" must be a list of strings, got $v');
  }
  return List<String>.from(v);
}

/// An instant (UTC).
DateTime jsonInstant(Map<String, dynamic> j, String key) {
  final text = jsonString(j, key);
  final t = DateTime.tryParse(text);
  if (t == null) throw FormatException('"$key" is not a date and time: $text');
  return t.toUtc();
}

DateTime? jsonOptInstant(Map<String, dynamic> j, String key) =>
    jsonOptString(j, key) == null ? null : jsonInstant(j, key);

final _dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// A `YYYY-MM-DD` date as midnight UTC of that date (read year, month and day
/// directly).
DateTime jsonDate(Map<String, dynamic> j, String key) =>
    parseJsonDate(jsonString(j, key), key);

DateTime? jsonOptDate(Map<String, dynamic> j, String key) =>
    jsonOptString(j, key) == null ? null : jsonDate(j, key);

DateTime parseJsonDate(String text, String what) {
  final t = _dateOnly.hasMatch(text)
      ? DateTime.tryParse('${text}T00:00:00Z')
      : null;
  if (t == null) throw FormatException('"$what" is not a date: $text');
  return t;
}
