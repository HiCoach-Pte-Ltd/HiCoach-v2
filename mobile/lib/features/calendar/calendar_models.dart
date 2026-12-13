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

/// The Apple Calendar part of the calendar screen (`apple`,
/// docs/api/README.md; spec, "Slice 9's choices"): whether it is on, here or
/// on another iPhone, and every word the part shows.
class AppleCalendarPart {
  const AppleCalendarPart({
    required this.title,
    required this.line,
    required this.changesLine,
    required this.useLabel,
    required this.rowLabel,
    required this.blocksLabel,
    required this.on,
    required this.onThisIphone,
    required this.busyLine,
    required this.otherIphone,
    required this.replaceGoogle,
    required this.replaceApple,
    required this.turnOff,
    required this.doneLine,
    required this.refusedLine,
    required this.settingsLabel,
    required this.addOnlyLine,
  });

  factory AppleCalendarPart.fromJson(Map<String, dynamic> json) {
    final other = json['other_iphone'] as Map<String, dynamic>?;
    final turnOff = json['turn_off'] as Map<String, dynamic>;
    final permission = json['permission'] as Map<String, dynamic>;
    return AppleCalendarPart(
      title: json['title'] as String,
      line: json['line'] as String,
      changesLine: json['changes_line'] as String,
      useLabel: json['use_label'] as String,
      rowLabel: json['row_label'] as String,
      blocksLabel: json['blocks_label'] as String?,
      on: json['on'] as bool? ?? false,
      onThisIphone: json['on_this_iphone'] as bool? ?? false,
      busyLine: json['busy_line'] as String?,
      otherIphone: other == null
          ? null
          : (line: other['line'] as String, button: other['button'] as String),
      replaceGoogle: CalendarSheetWords.fromJson(
        json['replace_google'] as Map<String, dynamic>,
      ),
      replaceApple: CalendarSheetWords.fromJson(
        json['replace_apple'] as Map<String, dynamic>,
      ),
      turnOff: CalendarSheetWords.fromJson(turnOff),
      doneLine: turnOff['done_line'] as String,
      refusedLine: permission['refused_line'] as String,
      settingsLabel: permission['settings_label'] as String,
      addOnlyLine: permission['add_only_line'] as String,
    );
  }

  final String title;
  final String line;
  final String changesLine;
  final String useLabel;

  /// The Settings row's name on an iPhone.
  final String rowLabel;

  /// Over the coach's ticks of the iPhone's calendars.
  final String? blocksLabel;

  /// On, on one of the login's iPhones.
  final bool on;

  /// On, and turned on in this sign-in.
  final bool onThisIphone;

  /// When busy times were last sent; null before the first.
  final String? busyLine;

  /// On, but in another sign-in: the line and "Use this iPhone".
  final ({String line, String button})? otherIphone;

  /// The sheet before replacing Google Calendar.
  final CalendarSheetWords replaceGoogle;

  /// The sheet before connecting Google Calendar while Apple Calendar is on.
  final CalendarSheetWords replaceApple;

  /// The sheet before turning it off, and the line after.
  final CalendarSheetWords turnOff;
  final String doneLine;

  /// iOS's answers: refused (with [settingsLabel]), or "Add events only".
  final String refusedLine;
  final String settingsLabel;
  final String addOnlyLine;
}

/// The words of a sheet that asks first.
class CalendarSheetWords {
  const CalendarSheetWords({
    required this.title,
    required this.line,
    required this.confirmLabel,
    required this.keepLabel,
  });

  factory CalendarSheetWords.fromJson(Map<String, dynamic> json) =>
      CalendarSheetWords(
        title: json['title'] as String,
        line: json['line'] as String,
        confirmLabel: json['confirm_label'] as String,
        keepLabel: json['keep_label'] as String,
      );

  final String title;
  final String line;
  final String confirmLabel;
  final String keepLabel;
}

/// What happened on Google's page, as the coach app is told when Google
/// sends the coach back (`?calendar=` on the calendar screen's address).
String? calendarResultLine(String? result) => switch (result) {
  'connected' => 'Google Calendar connected.',
  'cancelled' => 'Nothing was connected. You can connect any time.',
  'not_allowed' =>
    'HiCoach needs every box ticked on Google’s page. Connect again and '
        'leave them all ticked.',
  'expired' => 'That took too long. Connect again.',
  'unavailable' => 'Google didn’t answer just now. Try again in a minute.',
  _ => null,
};
