import '../../core/models/json_fields.dart';

// What GET /api/v1/student/account and /api/v1/student/children answer
// (docs/api/README.md, piece A9). Every word is the server's.

/// A row of the Account tab: its name, the line beside it (null: nothing),
/// and hicoach.app's page for the rows the app has no screen for yet.
typedef AccountRow = ({String label, String? line, String? webUrl});

/// The Account tab, in the drawing's order.
class StudentAccount {
  StudentAccount.fromJson(Map<String, dynamic> j)
    : name = jsonString(j, 'name'),
      children = _row(jsonMap(j, 'children')),
      // Its `web_url` stays for older app builds; this one opens its own
      // screen.
      holidays = _row(jsonMap(j, 'holidays')),
      googleCalendar = switch (jsonOptMap(j, 'google_calendar')) {
        final row? => _row(row, web: true),
        null => null,
      },
      whatsapp = _row(jsonMap(j, 'whatsapp'));

  static AccountRow _row(Map<String, dynamic> j, {bool web = false}) => (
    label: jsonString(j, 'label'),
    line: jsonOptString(j, 'line'),
    webUrl: web ? jsonString(j, 'web_url') : null,
  );

  final String name;

  /// "Chloe and Ethan"; no line without a child.
  final AccountRow children;

  /// "Sat 19 Dec – Sat 2 Jan" or "No holidays set.".
  final AccountRow holidays;

  /// Null while Google Calendar is switched off on the server: no row.
  final AccountRow? googleCalendar;

  /// "+65 9123 4567"; no line without a number.
  final AccountRow whatsapp;
}

/// "Your children": every child of the login, and the form to add one.
class ChildrenScreen {
  ChildrenScreen.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      intro = jsonString(j, 'intro'),
      noneLine = jsonOptString(j, 'none_line'),
      children = jsonList(j, 'children', ChildEntry.fromJson),
      years = _years(j),
      nameMax = jsonInt(j, 'name_max'),
      words = ChildrenWords.fromJson(jsonMap(j, 'words'));

  final String title;
  final String intro;

  /// "You haven't added a child yet.", only with no child.
  final String? noneLine;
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

/// One child, with what this login may do with them.
class ChildEntry {
  ChildEntry.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      name = jsonString(j, 'name'),
      birthYear = jsonOptInt(j, 'birth_year'),
      ageLine = jsonString(j, 'age_line'),
      years = _years(j),
      removeLabel = jsonBool(j, 'removable')
          ? jsonString(j, 'remove_label')
          : null,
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

  /// "Remove Chloe"; null when the child can't be removed.
  final String? removeLabel;

  /// Why the child stays on the list; null when it can be removed.
  final String? keptLine;

  /// "Parents: you and Tom Lee."
  final String? parentsLine;

  /// The other parents; [removeLabel] is set for one this login may remove.
  final List<({String id, String name, String? removeLabel})> parents;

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
