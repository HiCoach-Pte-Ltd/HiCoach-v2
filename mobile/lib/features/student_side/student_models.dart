import '../../core/models/json_fields.dart';

// What GET /api/v1/student/... answers (docs/api/README.md). Every sentence is
// written by the backend and shown as it is.

/// Where a lesson on Home or Lessons stands.
enum CardState {
  booked('booked'),
  waitingForYou('waiting_for_you'),
  waitingForCoach('waiting_for_coach'),
  skipped('skipped'),
  waitingList('waiting_list');

  const CardState(this.wire);
  final String wire;

  static CardState fromWire(String value) => values.firstWhere(
    (s) => s.wire == value,
    orElse: () => throw FormatException('Unknown card state "$value"'),
  );
}

/// A lesson, a request, a skipped week or a group class, on Home and Lessons.
class AgendaCard {
  AgendaCard.fromJson(Map<String, dynamic> j)
    : kind = jsonString(j, 'kind'),
      id = jsonString(j, 'id'),
      state = CardState.fromWire(jsonString(j, 'state')),
      day = jsonString(j, 'day'),
      time = jsonString(j, 'time'),
      length = jsonString(j, 'length'),
      title = jsonString(j, 'title'),
      who = jsonOptString(j, 'who'),
      place = jsonOptString(j, 'place'),
      line = jsonOptString(j, 'line'),
      status = jsonOptString(j, 'status');

  final String kind;
  final String id;
  final CardState state;

  /// "Today", or "Sat 19 Dec".
  final String day;
  final String time;

  /// "1 h", or "No lesson" for a skipped week.
  final String length;

  /// "Tennis with Daniel".
  final String title;

  /// Whose lesson it is; null for a student HiCoach doesn't know yet.
  final String? who;
  final String? place;

  /// "Move to Mon 14 Dec, 5:00 pm?": shown instead of the place.
  final String? line;

  /// "Waiting for Daniel".
  final String? status;

  /// A lesson's own page is the only one the app has so far.
  bool get opensLesson => kind == 'lesson';
}

class StudentHome {
  StudentHome.fromJson(Map<String, dynamic> j)
    : today = jsonString(j, 'today'),
      nextLesson = switch (jsonOptMap(j, 'next_lesson')) {
        final card? => AgendaCard.fromJson(card),
        null => null,
      },
      waitingForYou = jsonList(j, 'waiting_for_you', AgendaCard.fromJson),
      waitingForCoach = jsonList(j, 'waiting_for_coach', AgendaCard.fromJson),
      coaches = jsonList(j, 'coaches', StudentCoach.fromJson);

  /// "Sat 12 Dec".
  final String today;
  final AgendaCard? nextLesson;
  final List<AgendaCard> waitingForYou;
  final List<AgendaCard> waitingForCoach;
  final List<StudentCoach> coaches;

  /// Nothing booked or asked for, and no coach.
  bool get isNew =>
      nextLesson == null &&
      waitingForYou.isEmpty &&
      waitingForCoach.isEmpty &&
      coaches.isEmpty;
}

class StudentCoach {
  StudentCoach.fromJson(Map<String, dynamic> j)
    : name = jsonString(j, 'name'),
      photoUrl = jsonOptString(j, 'photo_url'),
      creditLines = jsonStrings(j, 'credit_lines');

  final String name;
  final String? photoUrl;

  /// "3 h of credit until 1 Oct 2027", one for each sport.
  final List<String> creditLines;
}

/// The lessons that are over or were cancelled, newest first.
class PastLessons {
  const PastLessons({required this.months, required this.nextPage});

  PastLessons.fromJson(Map<String, dynamic> j)
    : months = jsonList(j, 'months', PastMonth.fromJson),
      nextPage = jsonOptInt(j, 'next_page');

  final List<PastMonth> months;
  final int? nextPage;

  /// With the next page under it. A month that goes on there stays one month,
  /// and a lesson already shown is left out: one that ended since the last
  /// page was read moves the rest down.
  PastLessons followedBy(PastLessons older) {
    final all = [...months];
    final shown = {for (final m in months) ...m.lessons.map((l) => l.key)};
    for (final month in older.months) {
      final fresh = [
        for (final l in month.lessons)
          if (!shown.contains(l.key)) l,
      ];
      if (fresh.isEmpty) continue;
      if (all.isNotEmpty && all.last.name == month.name) {
        all.last = PastMonth(month.name, [...all.last.lessons, ...fresh]);
      } else {
        all.add(PastMonth(month.name, fresh));
      }
    }
    return PastLessons(months: all, nextPage: older.nextPage);
  }
}

class PastMonth {
  const PastMonth(this.name, this.lessons);

  PastMonth.fromJson(Map<String, dynamic> j)
    : name = jsonString(j, 'name'),
      lessons = jsonList(j, 'lessons', PastLesson.fromJson);

  /// "December", with the year when it isn't this year.
  final String name;
  final List<PastLesson> lessons;
}

class PastLesson {
  PastLesson.fromJson(Map<String, dynamic> j)
    : id = jsonOptString(j, 'id'),
      when = jsonString(j, 'when'),
      title = jsonString(j, 'title'),
      who = jsonOptString(j, 'who'),
      cost = jsonOptString(j, 'cost');

  /// Null for a group class, which opens nothing.
  final String? id;
  final String when;
  final String title;
  final String? who;

  /// "1 h of credit", "S$80" or "Cancelled".
  final String? cost;

  /// Tells one row from another, a class included.
  String get key => id ?? '$when $title $who';
}

/// A lesson's own page.
class StudentLesson {
  StudentLesson.fromJson(Map<String, dynamic> j)
    : status = jsonString(j, 'status'),
      booked = jsonBool(j, 'booked'),
      when = jsonString(j, 'when'),
      title = jsonString(j, 'title'),
      who = jsonString(j, 'who'),
      alerts = jsonStrings(j, 'alerts'),
      lines = jsonStrings(j, 'lines'),
      rows = jsonList(j, 'rows', LessonFact.fromJson),
      notes = jsonList(
        j,
        'notes',
        (n) => (label: jsonString(n, 'label'), text: jsonString(n, 'text')),
      );

  final String status;

  /// Still to come, and booked.
  final bool booked;
  final String when;
  final String title;

  /// "Chloe, 1 h".
  final String who;

  /// A payment that needs the person now.
  final List<String> alerts;
  final List<String> lines;
  final List<LessonFact> rows;
  final List<({String label, String text})> notes;
}

class LessonFact {
  LessonFact.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      value = jsonString(j, 'value'),
      mapsUrl = jsonOptString(j, 'maps_url');

  final String label;
  final String value;

  /// Opens the place in Google Maps.
  final String? mapsUrl;
}
