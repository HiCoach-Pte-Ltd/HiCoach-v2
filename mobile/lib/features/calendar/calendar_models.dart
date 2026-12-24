import '../../core/calendar/apple_calendar_part.dart';

/// The coach's calendar screen, from `GET /api/v1/coach/calendar`
/// (docs/api/README.md, "Google Calendar"): Google Calendar, and the Apple
/// Calendar part.
class CalendarPage {
  const CalendarPage({
    required this.available,
    required this.connected,
    required this.googleAccount,
    required this.accessLost,
    required this.lessonsWritten,
    required this.calendars,
    this.calendarLabel,
    this.apple,
  });

  factory CalendarPage.fromJson(Map<String, dynamic> json) => CalendarPage(
    calendarLabel: json['calendar_label'] as String?,
    apple: switch (json['apple']) {
      final Map<String, dynamic> a => AppleCalendarPart.fromJson(a),
      _ => null,
    },
    available: json['available'] as bool? ?? false,
    connected: json['connected'] as bool? ?? false,
    googleAccount: json['google_account'] as String?,
    accessLost: json['access_lost'] as bool? ?? false,
    lessonsWritten: json['lessons_written'] as bool? ?? false,
    calendars: [
      for (final c in json['calendars'] as List<dynamic>? ?? const [])
        GoogleCalendarInfo.fromJson(c as Map<String, dynamic>),
    ],
  );

  /// Whether Google Calendar can be connected on this server.
  final bool available;
  final bool connected;
  final String? googleAccount;

  /// Google stopped HiCoach's access: busy times no longer block lesson
  /// times until the coach connects again.
  final bool accessLost;

  /// Lessons are written into a calendar called HiCoach in the account.
  final bool lessonsWritten;
  final List<GoogleCalendarInfo> calendars;

  /// "Google Calendar connected", "Apple Calendar connected", or null with
  /// nothing connected or a Google Calendar that lost its access.
  final String? calendarLabel;

  /// The Apple Calendar part, for this sign-in; null from a server without
  /// it.
  final AppleCalendarPart? apple;

  /// Whether the screen shows Google Calendar's part, and Settings its row
  /// away from an iPhone.
  bool get shown => available || connected;

  List<String> get blockingIds => [
    for (final c in calendars)
      if (c.blocks) c.id,
  ];
}

/// One of the calendars in the coach's Google account.
class GoogleCalendarInfo {
  const GoogleCalendarInfo({
    required this.id,
    required this.name,
    required this.main,
    required this.blocks,
  });

  factory GoogleCalendarInfo.fromJson(Map<String, dynamic> json) =>
      GoogleCalendarInfo(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        main: json['main'] as bool? ?? false,
        blocks: json['blocks'] as bool? ?? false,
      );

  final String id;
  final String name;

  /// The account's own calendar.
  final bool main;

  /// Whether its busy times block lesson times.
  final bool blocks;
}

/// Whether [result] says Google Calendar is connected; `connected_soon` and
/// `connected_left` also say lessons are still in the account it replaced.
bool calendarConnected(String? result) =>
    result != null && result.startsWith('connected');

/// What happened on Google's page, as the coach app is told when Google
/// sends the coach back (`?calendar=` on the calendar screen's address).
String? calendarResultLine(String? result) => switch (result) {
  'connected' => 'Google Calendar connected.',
  'connected_soon' =>
    'Google Calendar connected. Your coming lessons are also still in the '
        'Google account you used before. HiCoach takes them out once Google '
        'answers.',
  'connected_left' =>
    'Google Calendar connected, but your coming lessons may still be in the '
        'Google account you used before too. To remove them, delete the '
        'calendar called HiCoach in that account\'s Google Calendar.',
  'cancelled' => 'Nothing was connected. You can connect any time.',
  'not_allowed' =>
    'HiCoach needs every box ticked on Google\'s page. Connect again and '
        'leave them all ticked.',
  'expired' => 'That took too long. Connect again.',
  'other_login' =>
    'That was started from a different sign-in, so nothing was connected. '
        'Connect again here.',
  'unavailable' => 'Google didn\'t answer just now. Try again in a minute.',
  _ => null,
};
