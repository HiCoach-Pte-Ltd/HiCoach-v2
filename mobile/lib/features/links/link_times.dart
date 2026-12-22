import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';

/// The lengths a lesson link can have: 30 minutes to 3 hours.
const linkLengths = [30, 60, 90, 120, 150, 180];

/// The start times offered: every hour and half hour of the day, 12:00 am to
/// 11:30 pm (Joshua, 9 Dec 2026). A late lesson may run past midnight.
final linkStartMinutes = [for (var m = 0; m < 24 * 60; m += 30) m];

/// "2026-12-16T08:00:00+08:00" for a Singapore date and a time of day.
String sgStartsAt(DateTime day, int minutes) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}'
      'T${two(minutes ~/ 60)}:${two(minutes % 60)}:00+08:00';
}

/// "2026-12-16" for a Singapore date.
String sgDateIso(DateTime day) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}';
}

/// "Mondays" .. "Sundays", for `DateTime.weekday` 1 to 7.
const weekdayPlurals = [
  'Mondays',
  'Tuesdays',
  'Wednesdays',
  'Thursdays',
  'Fridays',
  'Saturdays',
  'Sundays',
];

/// "8:00 am" for minutes after midnight.
String clock(int minutes) => SgFormat.time(_atMinute(minutes));

/// "8:00 to 9:00 am" for a start in minutes after midnight and a length.
String clockTimes(int start, int length) =>
    SgFormat.times(_atMinute(start), _atMinute(start + length));

DateTime _atMinute(int minutes) =>
    DateTime.utc(2000, 1, 1, minutes ~/ 60, minutes % 60);

/// Where a new lesson or class starts: the coach's next free time inside
/// their weekly hours (`GET /api/v1/coach/lesson_links/next_free`), as a
/// Singapore date (midnight UTC) and minutes after midnight. Null when the
/// API has none or can't be read: the form keeps 9:00 am tomorrow.
Future<(DateTime, int)?> nextFreeTime(ApiClient api, int length) async {
  try {
    final json = await api.get(
      '/api/v1/coach/lesson_links/next_free',
      query: {'duration_minutes': '$length'},
    );
    final at = json['starts_at'];
    if (at is! String) return null;
    final sg = SgFormat.toSingapore(DateTime.parse(at));
    return (DateTime.utc(sg.year, sg.month, sg.day), sg.hour * 60 + sg.minute);
  } on ApiError {
    return null;
  } on FormatException {
    return null;
  }
}
