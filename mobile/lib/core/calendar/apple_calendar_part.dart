/// The Apple Calendar part of the coach's and the student's calendar screens
/// (`apple`, docs/api/README.md; spec, "Slice 9's choices"): whether it is
/// on, here or on another iPhone, and every word the part shows.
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
    this.ownEventsLine,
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
          : (
              line: other['line'] as String,
              button: other['button'] as String,
              replace: switch (other['replace']) {
                final Map<String, dynamic> sheet => CalendarSheetWords.fromJson(
                  sheet,
                ),
                _ => null,
              },
            ),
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
      ownEventsLine: json['own_events_line'] as String?,
    );
  }

  final String title;
  final String line;
  final String changesLine;
  final String useLabel;

  /// The Settings or Account row's name on an iPhone.
  final String rowLabel;

  /// Over the coach's ticks of the iPhone's calendars; null for a student,
  /// who has none.
  final String? blocksLabel;

  /// On, on one of the login's iPhones.
  final bool on;

  /// On, and turned on in this sign-in.
  final bool onThisIphone;

  /// When busy times were last sent; null before the first.
  final String? busyLine;

  /// On, but in another sign-in: the line, "Use this iPhone" and the
  /// sheet before it leaves the other one (null from a server without it).
  final ({String line, String button, CalendarSheetWords? replace})?
  otherIphone;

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

  /// Said before the HiCoach calendar goes, when it can hold events the person
  /// added; null from a server without it.
  final String? ownEventsLine;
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

  /// The same, with [more] after the line.
  CalendarSheetWords and(String more) => CalendarSheetWords(
    title: title,
    line: '$line $more',
    confirmLabel: confirmLabel,
    keepLabel: keepLabel,
  );
}
