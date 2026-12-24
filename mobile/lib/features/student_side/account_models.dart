import '../../core/calendar/apple_calendar_part.dart';
import '../../core/models/json_fields.dart';

// What GET /api/v1/student/account, /api/v1/student/children and
// /api/v1/student/calendar answer (docs/api/README.md, piece A9). Every word
// is the server's.

/// A row of the Account tab: its name and the line beside it (null:
/// nothing). Each row opens the app's own screen.
typedef AccountRow = ({String label, String? line});

/// The Account tab, in the drawing's order.
class StudentAccount {
  StudentAccount.fromJson(Map<String, dynamic> j)
    : name = jsonString(j, 'name'),
      // A server from before 24 Dec 2026 doesn't send it.
      emailLine = j.containsKey('email_line')
          ? jsonString(j, 'email_line')
          : null,
      // Its `browser_line` and `web_url` are the card screen's own too: the
      // screen shows them.
      card = switch (jsonOptMap(j, 'card')) {
        final row? => _row(row),
        null => null,
      },
      // An older server doesn't send it: no row.
      payments = switch (j['payments']) {
        final Map<String, dynamic> row => _row(row),
        _ => null,
      },
      children = _row(jsonMap(j, 'children')),
      // Holidays and Google Calendar still send `web_url` for older app
      // builds; this one opens its own screens.
      holidays = _row(jsonMap(j, 'holidays')),
      googleCalendar = switch (jsonOptMap(j, 'google_calendar')) {
        final row? => _row(row),
        null => null,
      },
      calendarLine = switch (jsonOptMap(j, 'google_calendar')) {
        final row? =>
          jsonOptString(row, 'calendar_label') ??
              (jsonOptString(row, 'state') == 'access_lost'
                  ? jsonOptString(row, 'line')
                  : null),
        null => null,
      },
      whatsapp = _row(jsonMap(j, 'whatsapp'));

  static AccountRow _row(Map<String, dynamic> j) =>
      (label: jsonString(j, 'label'), line: jsonOptString(j, 'line'));

  final String name;

  /// The email they signed in with, or "Signed in with Apple".
  final String? emailLine;

  /// "Your card", with "Visa ending 4242" or no line before one is saved.
  /// Null while payments are off on the server: no row.
  final AccountRow? card;

  /// "Payments", with no line. Null while payments are off on the server.
  final AccountRow? payments;

  /// "Chloe and Ethan"; no line without a child.
  final AccountRow children;

  /// "Sat 19 Dec – Sat 2 Jan" or "No holidays set".
  final AccountRow holidays;

  /// Null while Google Calendar is switched off on the server and Apple
  /// Calendar isn't on: no row, except on an iPhone.
  final AccountRow? googleCalendar;

  /// The calendar row's line on an iPhone, under `apple.row_label`: the
  /// calendar connected (`calendar_label`, "Apple Calendar connected"), the
  /// row's "Access lost. Connect again" for a Google Calendar that lost its
  /// access, or null with none.
  final String? calendarLine;

  /// "+65 9123 4567"; no line without a number.
  final AccountRow whatsapp;
}

/// The student's calendar screen: Google Calendar as hicoach.app's page
/// shows it, in one of its three parts, the others null; and the Apple
/// Calendar part ([apple]), which an iPhone shows.
class StudentCalendar {
  StudentCalendar.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      intro = jsonString(j, 'intro'),
      state = jsonString(j, 'state'),
      statusLine = jsonString(j, 'status_line'),
      apple = switch (jsonOptMap(j, 'apple')) {
        final a? => AppleCalendarPart.fromJson(a),
        null => null,
      },
      resultLine = jsonOptString(j, 'result_line'),
      connected = switch (jsonOptMap(j, 'connected')) {
        final p? => CalendarConnected.fromJson(p),
        null => null,
      },
      connect = switch (jsonOptMap(j, 'connect')) {
        final p? => (
          lostLine: jsonOptString(p, 'lost_line'),
          button: jsonString(p, 'button'),
        ),
        null => null,
      },
      off = switch (jsonOptMap(j, 'off')) {
        final p? => (
          line: jsonString(p, 'line'),
          nextLine: jsonString(p, 'next_line'),
          nextLabel: jsonString(p, 'next_label'),
        ),
        null => null,
      };

  final String title;
  final String intro;

  /// `connected`, `apple` (Apple Calendar on and no Google Calendar),
  /// `access_lost` or `not_connected`.
  final String state;

  /// "Not connected", "Access lost. Connect again" or "Apple Calendar on":
  /// the heading over the connect button.
  final String statusLine;

  /// The Apple Calendar part, for this sign-in; null from a server without
  /// it.
  final AppleCalendarPart? apple;

  /// A Google Calendar is connected, also one that lost its access: turning
  /// Apple Calendar on replaces it.
  bool get googleConnected => connected != null || state == 'access_lost';

  /// What happened on Google's page, in the server's words; null without a
  /// result.
  final String? resultLine;
  final CalendarConnected? connected;

  /// Nothing connected, or Google stopped HiCoach's access ([lostLine], the
  /// alert over the button).
  final ({String? lostLine, String button})? connect;

  /// Connecting is switched off on the server: [nextLabel] opens Lessons.
  final ({String line, String nextLine, String nextLabel})? off;
}

/// A connection Google still lets HiCoach use.
class CalendarConnected {
  CalendarConnected.fromJson(Map<String, dynamic> j)
    : line = jsonString(j, 'line'),
      keepLine = jsonString(j, 'keep_line'),
      appleLine = jsonString(j, 'apple_line'),
      appleLabel = jsonString(j, 'apple_label'),
      appleUrl = jsonString(j, 'apple_url'),
      disconnectLine = jsonString(j, 'disconnect_line'),
      disconnectLabel = jsonString(j, 'disconnect_label');

  /// "Connected to lisa.moh@gmail.example."
  final String line;

  /// Deleting a lesson in Google Calendar doesn't cancel it.
  final String keepLine;

  /// For Apple's Calendar app, with [appleLabel] opening [appleUrl].
  final String appleLine;
  final String appleLabel;
  final String appleUrl;
  final String disconnectLine;
  final String disconnectLabel;
}

/// "Your children": every child of the login, and the form to add one.
class ChildrenScreen {
  ChildrenScreen.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      intro = jsonString(j, 'intro'),
      noneLine = jsonOptString(j, 'none_line'),
      noneHint = jsonOptString(j, 'none_hint'),
      children = jsonList(j, 'children', ChildEntry.fromJson),
      years = _years(j),
      nameMax = jsonInt(j, 'name_max'),
      words = ChildrenWords.fromJson(jsonMap(j, 'words'));

  final String title;
  final String intro;

  /// "You haven't added a child yet", only with no child.
  final String? noneLine;

  /// What adding one does, under [noneLine].
  final String? noneHint;
  final List<ChildEntry> children;

  /// The birth years to offer a new child, this year first.
  final List<int> years;
  final int nameMax;
  final ChildrenWords words;
}

List<int> _years(Map<String, dynamic> j) {
  final v = j['years'];
  if (v is! List || v.any((e) => e is! int)) {
    throw FormatException('"years" must be a list of whole numbers, got $v');
  }
  return List<int>.from(v);
}

/// The page's labels ("Name", "Save", "Add child"...).
class ChildrenWords {
  ChildrenWords.fromJson(Map<String, dynamic> j)
    : name = jsonString(j, 'name'),
      birthYear = jsonString(j, 'birth_year'),
      yearPrompt = jsonString(j, 'year_prompt'),
      save = jsonString(j, 'save'),
      addTitle = jsonString(j, 'add_title'),
      newName = jsonString(j, 'new_name'),
      add = jsonString(j, 'add');

  final String name;
  final String birthYear;

  /// "Choose a year": the birth year list with nothing picked.
  final String yearPrompt;
  final String save;
  final String addTitle;
  final String newName;
  final String add;
}

/// Read only when sent, so an answer from before it existed loads.
String? _removeLine(Map<String, dynamic> j) =>
    j.containsKey('remove_line') ? jsonOptString(j, 'remove_line') : null;

/// One child, with what this login may do with them.
class ChildEntry {
  ChildEntry.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      name = jsonString(j, 'name'),
      birthYear = jsonOptInt(j, 'birth_year'),
      ageLine = jsonString(j, 'age_line'),
      years = _years(j),
      editable = !j.containsKey('editable') || jsonBool(j, 'editable'),
      removeLabel = jsonBool(j, 'removable')
          ? jsonString(j, 'remove_label')
          : null,
      removeLine = _removeLine(j),
      keptLine = jsonOptString(j, 'kept_line'),
      parentsLine = jsonOptString(j, 'parents_line'),
      parents = jsonList(
        j,
        'parents',
        (p) => (
          id: jsonString(p, 'id'),
          name: jsonString(p, 'name'),
          removeLabel: jsonBool(p, 'removable')
              ? jsonString(p, 'remove_label')
              : null,
          removeLine: _removeLine(p),
        ),
      ),
      addParent = switch (jsonOptMap(j, 'add_parent')) {
        final a? => (
          label: jsonString(a, 'label'),
          hint: jsonString(a, 'hint'),
        ),
        null => null,
      },
      fullLine = jsonOptString(j, 'full_line'),
      invite = switch (jsonOptMap(j, 'invite')) {
        final i? => ParentInvite.fromJson(i),
        null => null,
      };

  final String id;
  final String name;

  /// Null for a child added before birth years were asked.
  final int? birthYear;

  /// "9 this year", or "Birth year not given yet".
  final String ageLine;

  /// The years to offer when changing it, with the child's own.
  final List<int> years;

  /// Whether this login may change the name and year: not once another parent
  /// has removed them as a parent. True in an answer from before it was sent.
  final bool editable;

  /// "Remove Chloe"; null when the child can't be removed.
  final String? removeLabel;

  /// What removing the child does, for the question before it.
  final String? removeLine;

  /// Why the child stays on the list; null when it can be removed.
  final String? keptLine;

  /// "Parents: you and Tom Lee."
  final String? parentsLine;

  /// The other parents; [removeLabel] and [removeLine] are set for one this
  /// login may remove.
  final List<
    ({String id, String name, String? removeLabel, String? removeLine})
  >
  parents;

  /// "Add another parent", with what it does; null while a link is open or
  /// once the child has 4 parents.
  final ({String label, String hint})? addParent;

  /// "Chloe already has 4 parents, the most a child can have."
  final String? fullLine;

  /// The link still open for another parent.
  final ParentInvite? invite;
}

/// The link that makes someone else a parent of the child.
class ParentInvite {
  ParentInvite.fromJson(Map<String, dynamic> j)
    : line = jsonString(j, 'line'),
      url = jsonString(j, 'url'),
      shown = jsonString(j, 'shown'),
      whatsappUrl = jsonString(j, 'whatsapp_url'),
      sendLabel = jsonString(j, 'send_label');

  /// "Send this link to the other parent. It works once, until Sat 19 Dec."
  final String line;
  final String url;

  /// The address without `https://`.
  final String shown;

  /// WhatsApp with the message ready.
  final String whatsappUrl;

  /// "Send on WhatsApp".
  final String sendLabel;
}
