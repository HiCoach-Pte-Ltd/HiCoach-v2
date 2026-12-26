import '../../core/models/json_fields.dart';
import '../student_holiday/student_holiday_models.dart' show StudentHolidayLine;

// What /api/v1/student/holidays answers (docs/api/README.md, "Holidays",
// piece A9, 3). Every word is the server's; the app sends back the dates and
// people it was given.

/// "Holidays": the holidays of the login and its children that haven't
/// ended, and the form that adds one.
class MyHolidays {
  MyHolidays.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      intro = jsonString(j, 'intro'),
      holidays = jsonList(j, 'holidays', MyHoliday.fromJson),
      noneLine = jsonOptString(j, 'none_line'),
      noneHint = jsonOptString(j, 'none_hint'),
      nobodyLine = jsonOptString(j, 'nobody_line'),
      add = switch (jsonOptMap(j, 'add')) {
        final a? => MyHolidayForm.fromJson(a),
        null => null,
      },
      earliestDay = jsonDate(j, 'earliest_day'),
      words = MyHolidayWords.fromJson(jsonMap(j, 'words'));

  final String title;
  final String intro;
  final List<MyHoliday> holidays;

  /// "No holidays set", only with none.
  final String? noneLine;

  /// What to do with none, for a login that has someone to set one for.
  final String? noneHint;

  /// "A holiday is for lessons you have booked...", with nobody to set one
  /// for.
  final String? nobodyLine;

  /// Null when there is nobody to set a holiday for.
  final MyHolidayForm? add;

  /// Today in Singapore: no first day before it, nor a last day of a change.
  final DateTime earliestDay;
  final MyHolidayWords words;
}

/// The labels of the dates and of a holiday's two buttons.
class MyHolidayWords {
  MyHolidayWords.fromJson(Map<String, dynamic> j)
    : firstDay = jsonString(j, 'first_day'),
      lastDay = jsonString(j, 'last_day'),
      change = jsonString(j, 'change'),
      remove = jsonString(j, 'remove');

  final String firstDay;
  final String lastDay;
  final String change;
  final String remove;
}

/// A holiday set: its dates, who is away and who set it.
class MyHoliday {
  MyHoliday.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      dates = jsonString(j, 'dates'),
      who = jsonString(j, 'who'),
      setByLine = jsonOptString(j, 'set_by_line'),
      startsOn = jsonDate(j, 'starts_on'),
      endsOn = jsonDate(j, 'ends_on'),
      firstDayStays = jsonBool(j, 'first_day_stays'),
      mayChange = jsonBool(j, 'may_change');

  final String id;

  /// "Sat 19 Dec – Sat 9 Jan".
  final String dates;

  /// "You" or the child's name.
  final String who;

  /// "Set by Daniel Reyes, for lessons with Daniel only."; null when this
  /// login set it.
  final String? setByLine;

  /// Midnight UTC of the Singapore date.
  final DateTime startsOn;
  final DateTime endsOn;

  /// It has started: new dates keep its first day.
  final bool firstDayStays;

  /// Change dates and Remove holiday are offered.
  final bool mayChange;
}

/// "Add a holiday": who can be away, and whether to ask.
class MyHolidayForm {
  MyHolidayForm.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      whoLabel = jsonString(j, 'who_label'),
      askWho = jsonBool(j, 'ask_who'),
      people = jsonList(
        j,
        'people',
        (p) => (
          id: jsonString(p, 'id'),
          name: jsonString(p, 'name'),
          ticked: jsonBool(p, 'ticked'),
        ),
      ),
      button = jsonString(j, 'button');

  final String title;

  /// "Who is away?"
  final String whoLabel;

  /// False with one person, who is away without being picked.
  final bool askWho;

  /// "Me" or a child's name; [ticked] to start.
  final List<({String id, String name, bool ticked})> people;

  /// "See what it changes".
  final String button;
}

/// What setting a holiday, changing its dates or removing it would do,
/// before anything is done: `preview` or `change_preview`.
class MyHolidayReview {
  MyHolidayReview.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      introLines = j.containsKey('intro_lines')
          ? jsonStrings(j, 'intro_lines')
          : [jsonString(j, 'away_line')],
      warning = jsonOptString(j, 'warning'),
      lines = jsonList(j, 'lines', StudentHolidayLine.fromJson),
      nothingLine = jsonOptString(j, 'nothing_line'),
      rejoins = j.containsKey('rejoins')
          ? jsonList(
              j,
              'rejoins',
              (r) => (
                line: jsonString(r, 'line'),
                label: jsonString(r, 'label'),
                webUrl: jsonString(r, 'web_url'),
              ),
            )
          : const [],
      resumeLines = jsonStrings(j, 'resume_lines'),
      toldLine = jsonOptString(j, 'told_line'),
      button = jsonString(j, 'button'),
      keepLabel = j.containsKey('keep_label')
          ? jsonString(j, 'keep_label')
          : jsonString(j, 'back_label'),
      removing = j.containsKey('removing') && jsonBool(j, 'removing'),
      startsOn = jsonOptString(j, 'starts_on'),
      endsOn = jsonOptString(j, 'ends_on'),
      seen = {
        for (final day in ['seen_starts_on', 'seen_ends_on'])
          if (j.containsKey(day)) day: jsonString(j, day),
      },
      shown = j['shown'] as String?,
      learnerIds = j.containsKey('learner_ids')
          ? jsonStrings(j, 'learner_ids')
          : const [];

  final String title;

  /// "Away: Chloe.", or the change's "From Sat 19 Dec – Sat 9 Jan to ...".
  final List<String> introLines;

  /// For more than a month, in case the dates were a slip.
  final String? warning;
  final List<StudentHolidayLine> lines;

  /// Only when nothing is booked in the dates.
  final String? nothingLine;

  /// Places in one-off classes that stay given up, with the class on
  /// hicoach.app.
  final List<({String line, String label, String webUrl})> rejoins;
  final List<String> resumeLines;
  final String? toldLine;
  final String button;

  /// "Go back", or "Keep the holiday as it is".
  final String keepLabel;

  /// The button is the Danger one.
  final bool removing;

  /// What to send to do it, as given (null when removing).
  final String? startsOn;
  final String? endsOn;

  /// The dates the holiday had when this was asked, to send back: changed by
  /// somebody since, nothing is done. Empty for a new holiday.
  final Map<String, String> seen;

  /// What this review says, to send back: when setting, changing or removing
  /// would do something else by now, nothing is done (`shown_changed`).
  final String? shown;
  final List<String> learnerIds;
}
