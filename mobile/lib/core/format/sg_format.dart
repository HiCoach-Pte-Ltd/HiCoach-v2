import 'package:intl/intl.dart';

/// Singapore time and SGD formatting. Never reads the device time zone.
abstract final class SgFormat {
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Converts any instant to Singapore wall-clock time: UTC + 8 hours (no
  /// daylight saving). The result is flagged UTC only so that its fields are
  /// not shifted again; read its hour, day and so on as Singapore time.
  static DateTime toSingapore(DateTime instant) =>
      instant.toUtc().add(const Duration(hours: 8));

  static final _dateOrTime = RegExp(
    '(?:${_weekdays.join('|')}) \\d{1,2} (?:${_months.join('|')})'
    r'|\d{1,2}:\d{2} [ap]m',
  );

  /// One of the API's sentences with each date ("Sat 23 Jan") and time
  /// ("5:00 pm") in it kept on one line; the sentence still wraps between
  /// them.
  static String wholeDates(String sentence) => sentence.replaceAllMapped(
    _dateOrTime,
    (found) => found[0]!.replaceAll(' ', '\u00A0'),
  );

  /// [line] with each time's "am" or "pm" kept beside it, and a length's "h" or
  /// "min": a line never breaks after "11:00" or "1".
  static String wholeTimes(String line) => line.replaceAllMapped(
    RegExp(r'(\d) ([ap]m|h|min)\b'),
    (found) => '${found[1]}\u00A0${found[2]}',
  );

  /// "9:00 am" for a value from [toSingapore].
  static String time(DateTime sg) {
    final h = sg.hour % 12 == 0 ? 12 : sg.hour % 12;
    final m = sg.minute.toString().padLeft(2, '0');
    return '$h:$m ${sg.hour < 12 ? 'am' : 'pm'}';
  }

  /// "4:00 to 5:00 pm", or "11:00 am to 12:00 pm" across noon: the way the
  /// server writes it. For two values from [toSingapore].
  static String times(DateTime start, DateTime end) {
    final from = time(start);
    final to = time(end);
    final sameHalf = from.endsWith(to.substring(to.length - 2));
    return sameHalf
        ? '${from.substring(0, from.length - 3)} to $to'
        : '$from to $to';
  }

  /// "Sat 12 Dec" for a value from [toSingapore].
  static String day(DateTime sg) =>
      '${_weekdays[sg.weekday - 1]} ${sg.day} ${_months[sg.month - 1]}';

  /// The same for a day that can be long ago: one of an earlier year than [now]
  /// (an instant) says its year, "Fri 12 Dec 2025".
  static String pastDay(DateTime sg, DateTime now) =>
      sg.year < toSingapore(now).year ? '${day(sg)} ${sg.year}' : day(sg);

  /// "1 h", "45 min", "1 h 30 min": the way the server writes credit
  /// ("1 h 30 min of credit"), so a lesson's length and its credit match.
  static String length(Duration d) {
    final hours = d.inMinutes ~/ 60;
    final minutes = d.inMinutes % 60;
    if (hours == 0) return '$minutes min';
    if (minutes == 0) return '$hours h';
    return '$hours h $minutes min';
  }

  /// "Every Mon" .. "Every Sun" for a series weekday (Monday = 1).
  static String everyWeekday(int weekday) {
    if (weekday < 1 || weekday > 7) {
      throw ArgumentError.value(
        weekday,
        'weekday',
        'must be 1 (Mon) to 7 (Sun)',
      );
    }
    return 'Every ${_weekdays[weekday - 1]}';
  }

  static final _dollars = NumberFormat('#,##0', 'en_US');

  /// SGD from integer cents: "S$80", "S$1,486", "S$96.50".
  static String money(int cents) {
    if (cents < 0) {
      throw ArgumentError.value(cents, 'cents', 'must not be negative');
    }
    final whole = _dollars.format(cents ~/ 100);
    final rest = cents % 100;
    return rest == 0
        ? 'S\$$whole'
        : 'S\$$whole.${rest.toString().padLeft(2, '0')}';
  }

  /// As [money], and "-S$80" below zero: what a payment that went back leaves.
  static String signedMoney(int cents) =>
      cents < 0 ? '-${money(-cents)}' : money(cents);

  static final _minus = RegExp(r'(?<!\w)[-−](?=S\$)');

  /// [text] for a screen reader, which can pass over the sign of "-S$80":
  /// "minus S$80".
  static String spoken(String text) => text.replaceAll(_minus, 'minus ');
}
