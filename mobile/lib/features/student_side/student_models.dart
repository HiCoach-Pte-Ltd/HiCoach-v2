import '../../core/format/sg_format.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/status_chip.dart' show StatusChipKind;
import '../lesson/lesson_details.dart' show DisagreeForm, DisagreementInfo;
import '../links/link_models.dart' show LinkShare;
import 'card_models.dart' show ApproveLink;
import 'review_models.dart';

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
  /// [anotherDay]: the card is from a copy kept on another day, whose "Today"
  /// is no longer today: it says the date.
  AgendaCard.fromJson(Map<String, dynamic> j, {bool anotherDay = false})
    : kind = jsonString(j, 'kind'),
      id = jsonString(j, 'id'),
      state = CardState.fromWire(jsonString(j, 'state')),
      day = switch (jsonString(j, 'day')) {
        'Today' when anotherDay => SgFormat.day(
          SgFormat.toSingapore(DateTime.parse(jsonString(j, 'starts_at'))),
        ),
        final day => day,
      },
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

  /// A lesson's, a weekly request's, a lesson link's, a group class's and a
  /// skipped week's own pages are the ones the app has so far.
  bool get opensPage =>
      isWeeklyRequest ||
      isLink ||
      isGroupClass ||
      isSkippedWeek ||
      kind == 'lesson';

  bool get isWeeklyRequest => kind == 'weekly_request';

  /// A week of a weekly lesson with no lesson, for which another time can be
  /// picked.
  bool get isSkippedWeek => kind == 'skipped_week';

  /// A lesson the coach sent: [id] is the link's code.
  bool get isLink => kind == 'lesson_link';

  /// A group class the family has a place in, or is in line for.
  bool get isGroupClass => kind == 'group_class';
}

class StudentHome {
  StudentHome.fromJson(Map<String, dynamic> j, {bool anotherDay = false})
    : today = jsonString(j, 'today'),
      // A copy kept from before 22 Dec 2026 doesn't have it.
      toPay = switch (j.containsKey('to_pay')
          ? jsonOptMap(j, 'to_pay')
          : null) {
        final p? => (
          title: jsonString(p, 'title'),
          line: jsonString(p, 'line'),
          button: jsonString(p, 'button'),
        ),
        null => null,
      },
      // Nor a copy from before 23 Dec 2026 these two.
      toApprove = switch (j.containsKey('to_approve')
          ? jsonOptMap(j, 'to_approve')
          : null) {
        final a? => (
          title: jsonString(a, 'title'),
          payments: jsonList(
            a,
            'payments',
            (p) => (
              line: jsonString(p, 'line'),
              approve: ApproveLink.fromJson(jsonMap(p, 'approve')),
            ),
          ),
        ),
        null => null,
      },
      expiredCard = switch (j.containsKey('expired_card')
          ? jsonOptMap(j, 'expired_card')
          : null) {
        final e? => (
          title: jsonString(e, 'title'),
          line: jsonString(e, 'line'),
          button: jsonString(e, 'button'),
        ),
        null => null,
      },
      nextLesson = switch (jsonOptMap(j, 'next_lesson')) {
        final card? => AgendaCard.fromJson(card, anotherDay: anotherDay),
        null => null,
      },
      waitingForYou = jsonList(
        j,
        'waiting_for_you',
        (c) => AgendaCard.fromJson(c, anotherDay: anotherDay),
      ),
      waitingForCoach = jsonList(
        j,
        'waiting_for_coach',
        (c) => AgendaCard.fromJson(c, anotherDay: anotherDay),
      ),
      coaches = jsonList(j, 'coaches', StudentCoach.fromJson),
      unreadMessages = jsonInt(j, 'unread_messages'),
      findCoach = switch (jsonOptMap(j, 'find_coach')) {
        final f? => (
          title: jsonString(f, 'title'),
          line: jsonString(f, 'line'),
          button: jsonString(f, 'button'),
        ),
        null => null,
      };

  /// "Sat 12 Dec".
  final String today;

  /// "S$80 to pay", while they can't book until it is; null otherwise.
  final ({String title, String line, String button})? toPay;

  /// "2 payments to approve": what the bank wants to approve with them, each
  /// with the button that opens its approval screen; null with none.
  final ({String title, List<({String line, ApproveLink approve})> payments})?
  toApprove;

  /// "Your card has expired", while something booked is still to be held on
  /// it; null otherwise.
  final ({String title, String line, String button})? expiredCard;
  final AgendaCard? nextLesson;
  final List<AgendaCard> waitingForYou;
  final List<AgendaCard> waitingForCoach;
  final List<StudentCoach> coaches;

  /// The number on the Messages tab.
  final int unreadMessages;

  /// "No lessons yet" and its "Find a coach" button, for someone with no
  /// coach at all (the server's `Student::HasCoach`); null otherwise.
  final ({String title, String line, String button})? findCoach;

  /// Nothing booked or asked for, and no coach.
  bool get isNew =>
      nextLesson == null &&
      waitingForYou.isEmpty &&
      waitingForCoach.isEmpty &&
      coaches.isEmpty;
}

class StudentCoach {
  StudentCoach.fromJson(Map<String, dynamic> j)
    : slug = jsonString(j, 'slug'),
      name = jsonString(j, 'name'),
      photoUrl = jsonOptString(j, 'photo_url'),
      creditLines = jsonStrings(j, 'credit_lines'),
      closedLine = jsonOptString(j, 'closed_line'),
      packagesLabel = switch (jsonOptMap(j, 'packages')) {
        final p? => jsonString(p, 'label'),
        null => null,
      },
      review = ReviewLink.of(j);

  /// Their address, which opens their booking screen.
  final String slug;
  final String name;
  final String? photoUrl;

  /// "3 h of credit until 1 Oct 2027", one for each sport.
  final List<String> creditLines;

  /// Null, or what to say in place of Book for a coach who can't be booked
  /// now ("This coach isn't taking bookings on HiCoach right now.").
  final String? closedLine;

  /// "Your packages", which opens that screen, while the login has a package
  /// with this coach whose auto-renew can be switched; else null.
  final String? packagesLabel;

  /// "Rate Daniel" or "Change your review"; null while the login can't rate
  /// the coach.
  final ReviewLink? review;
}

/// The lessons that are over or were cancelled, newest first.
class PastLessons {
  const PastLessons({required this.months, required this.nextPage});

  PastLessons.fromJson(Map<String, dynamic> j)
    : months = jsonList(j, 'months', PastMonth.fromJson),
      nextPage = jsonOptInt(j, 'next_page');

  final List<PastMonth> months;
  final int? nextPage;

  /// How many lessons it holds.
  int get count => months.fold(0, (sum, month) => sum + month.lessons.length);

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
      // An older server doesn't send it: a class then opens nothing.
      classId = j.containsKey('class_id') ? jsonOptString(j, 'class_id') : null,
      when = jsonString(j, 'when'),
      title = jsonString(j, 'title'),
      who = jsonOptString(j, 'who'),
      cost = jsonOptString(j, 'cost');

  /// The lesson to open, or null for a group class.
  final String? id;

  /// The group class to open. Null for a lesson, and for a class with no page
  /// left to show (a place given up), which opens nothing.
  final String? classId;
  final String when;
  final String title;
  final String? who;

  /// "1 credit used, 9 left", "S$80" or "Cancelled".
  final String? cost;

  /// Tells one row from another, a class included.
  String get key => id ?? '$when $title $who';
}

/// A lesson's own page.
class StudentLesson {
  /// [notice] is what the API said about a change just made to it.
  StudentLesson.fromJson(Map<String, dynamic> j, {this.notice})
    : status = jsonString(j, 'status'),
      chip = switch (jsonString(j, 'tone')) {
        'booked' => StatusChipKind.confirmed,
        'waiting' => StatusChipKind.waitingForConfirmation,
        'ask' => StatusChipKind.waitingForYou,
        'stopped' => StatusChipKind.stoppedByWeather,
        'cancelled' => StatusChipKind.cancelled,
        _ => StatusChipKind.completed,
      },
      booked = jsonBool(j, 'booked'),
      when = jsonString(j, 'when'),
      title = jsonString(j, 'title'),
      who = jsonString(j, 'who'),
      coachSlug = jsonString(jsonMap(j, 'coach'), 'slug'),
      alerts = jsonStrings(j, 'alerts'),
      // A weekly request's page has no `approve`.
      approve = switch (j.containsKey('approve')
          ? jsonOptMap(j, 'approve')
          : null) {
        final a? => ApproveLink.fromJson(a),
        null => null,
      },
      lines = jsonStrings(j, 'lines'),
      rows = jsonList(j, 'rows', LessonFact.fromJson),
      notes = jsonList(
        j,
        'notes',
        (n) => (label: jsonString(n, 'label'), text: jsonString(n, 'text')),
      ),
      buttons = LessonButtons.fromJson(jsonMap(j, 'buttons')),
      takeBackShown = j['take_back_shown'] as String?,
      coachRequest = switch (jsonOptMap(j, 'coach_request')) {
        final r? => CoachRequest.fromJson(r),
        null => null,
      },
      ownRequest = switch (jsonOptMap(j, 'own_request')) {
        final r? => OwnRequest.fromJson(r),
        null => null,
      },
      otherTimes = switch (j.containsKey('other_times')
          ? jsonOptMap(j, 'other_times')
          : null) {
        final o? => (
          label: jsonString(o, 'label'),
          address: jsonString(o, 'address'),
        ),
        null => null,
      },
      reportWeather = switch (jsonOptMap(j, 'report_weather')) {
        final r? => jsonString(r, 'label'),
        null => null,
      },
      reportNoShow = switch (jsonOptMap(j, 'report_no_show')) {
        final r? => jsonString(r, 'label'),
        null => null,
      },
      takeBackNoShow = switch (jsonOptMap(j, 'take_back_no_show')) {
        final r? => jsonString(r, 'label'),
        null => null,
      },
      disagreement = switch (jsonOptMap(j, 'disagreement')) {
        final d? => DisagreementInfo.fromJson(d),
        null => null,
      },
      reportDisagreement = switch (jsonOptMap(j, 'report_disagreement')) {
        final r? => jsonString(r, 'label'),
        null => null,
      },
      addDisagreementFiles = switch (jsonOptMap(j, 'add_disagreement_files')) {
        final r? => jsonString(r, 'label'),
        null => null,
      },
      review = ReviewLink.of(j);

  /// A change's answer: `{"notice", "lesson"}`.
  StudentLesson.changed(Map<String, dynamic> j)
    : this.fromJson(jsonMap(j, 'lesson'), notice: jsonString(j, 'notice'));

  /// A weekly request's page (`GET /api/v1/student/weekly_requests/:id`),
  /// shaped like a lesson's without Move, Cancel or a request to move it.
  StudentLesson.weeklyRequest(Map<String, dynamic> j, {String? notice})
    : this.fromJson({
        ...j,
        'buttons': {
          'move': null,
          'cancel': null,
          'no_moves_line': null,
          ...jsonMap(j, 'buttons'),
        },
        'coach_request': null,
        'own_request': null,
        'report_weather': null,
        'report_no_show': null,
        'take_back_no_show': null,
        'disagreement': null,
        'report_disagreement': null,
        'add_disagreement_files': null,
      }, notice: notice);

  /// Taking a weekly request back answers `{"notice", "weekly_request"}`.
  StudentLesson.weeklyRequestChanged(Map<String, dynamic> j)
    : this.weeklyRequest(
        jsonMap(j, 'weekly_request'),
        notice: jsonString(j, 'notice'),
      );

  /// "The lesson is cancelled. Daniel has been told."
  final String? notice;
  final String status;

  /// How the chip with [status] is drawn, as on hicoach.app.
  final StatusChipKind chip;

  /// Still to come, and booked.
  final bool booked;
  final String when;
  final String title;

  /// "Chloe, 1 h".
  final String who;

  /// The coach's address, which opens the chat with them.
  final String coachSlug;

  /// A payment that needs the person now.
  final List<String> alerts;

  /// The button under [alerts] ("Approve the payment", "Fix the payment"),
  /// opening the app's approval screen; null without an alert.
  final ApproveLink? approve;
  final List<String> lines;
  final List<LessonFact> rows;
  final List<({String label, String text})> notes;
  final LessonButtons buttons;

  /// Sent back with "Take back request" as it is ([shownChanged]). Null from an
  /// older server.
  final String? takeBackShown;
  final CoachRequest? coachRequest;
  final OwnRequest? ownRequest;

  /// "Pick another time", for a request the coach declined or didn't answer,
  /// and the app's booking screen it opens, with times near the one asked for.
  final ({String label, String address})? otherTimes;

  /// "Report weather", while weather can be reported on the lesson; it opens
  /// the screen at its `api_path` (`weatherPath`).
  final String? reportWeather;

  /// "My coach didn't show up", while a no-show can be reported; it opens the
  /// screen at its `api_path` (`noShowPath`).
  final String? reportNoShow;

  /// "Daniel is here now" ("Daniel did come" after the end), while a no-show
  /// report waits for the coach; it takes the report back at once.
  final String? takeBackNoShow;

  /// What each side wrote about the lesson, with their files and HiCoach's
  /// decision last; null until someone writes.
  final DisagreementInfo? disagreement;

  /// "Report", or "Send your side" once the coach wrote first, while the
  /// family can write; it opens the screen at its `api_path`
  /// (`disagreementPath`).
  final String? reportDisagreement;

  /// "Add photos or PDFs", while the family can add files to what it sent;
  /// it opens the same screen.
  final String? addDisagreementFiles;

  /// "Rate Daniel" or "Change your review" on a lesson that was taught, while
  /// the login may rate the coach; else null.
  final ReviewLink? review;
}

/// A report on a lesson, read before it is sent (`GET .../no_show`, and
/// `.../weather` as [WeatherScreen]): the top of the lesson's page, the
/// question, what follows from it, the button and the way back.
class LessonReportScreen {
  LessonReportScreen.fromJson(Map<String, dynamic> j)
    : this._(
        j,
        title: jsonString(j, 'title'),
        introLines: jsonStrings(j, 'intro_lines'),
        button: jsonString(j, 'button'),
      );

  LessonReportScreen._(
    Map<String, dynamic> j, {
    required this.title,
    required this.introLines,
    required this.button,
  }) : when = jsonString(j, 'when'),
       about = jsonString(j, 'about'),
       who = jsonString(j, 'who'),
       coachName = jsonString(jsonMap(j, 'coach'), 'name'),
       coachPhotoUrl = jsonOptString(jsonMap(j, 'coach'), 'photo_url'),
       backLabel = jsonString(j, 'back_label');

  /// "Today, 11:00 am".
  final String when;

  /// "Chloe's backhand with Daniel".
  final String about;

  /// "Chloe, 1 h".
  final String who;
  final String coachName;
  final String? coachPhotoUrl;

  /// "Daniel didn't show up?".
  final String title;
  final List<String> introLines;

  /// "Yes, report it"; null when nothing can be sent from the screen.
  final String? button;

  /// "Back to the lesson".
  final String backLabel;
}

/// GET /api/v1/student/lessons/:id/disagreement: hicoach.app's Report page
/// and its page for adding files in one, with the top of the lesson's. Its
/// two parts are shaped as the coach's lesson details has them: [disagree]
/// while the family can write, [disagreement] once anyone has written. The
/// heading is the form's title, else the disagreement's.
class DisagreementScreen extends LessonReportScreen {
  factory DisagreementScreen.fromJson(Map<String, dynamic> j) =>
      DisagreementScreen._(
        j,
        switch (jsonOptMap(j, 'disagree')) {
          final f? => DisagreeForm.fromJson(f),
          null => null,
        },
        switch (jsonOptMap(j, 'disagreement')) {
          final d? => DisagreementInfo.fromJson(d),
          null => null,
        },
      );

  DisagreementScreen._(super.j, this.disagree, this.disagreement)
    : filesPath = jsonString(j, 'files_api_path'),
      super._(
        title: disagree?.title ?? disagreement?.title ?? '',
        // The form's lines go under the coach's words, when he wrote first.
        introLines: const [],
        button: jsonOptString(j, 'button'),
      );

  /// The form, while the family can write: "Report a problem with this
  /// lesson", or "Your side" when the coach wrote first.
  final DisagreeForm? disagree;

  /// What each side wrote, with `add_files` while files can still be added.
  final DisagreementInfo? disagreement;

  /// Where upload links are asked for.
  final String filesPath;
}

/// GET /api/v1/student/lessons/:id/weather: hicoach.app's "Report weather"
/// page with the top of the lesson's. Before the start it asks the coach to
/// cancel and has no [choices]; during the lesson one of [choices] is picked.
class WeatherScreen extends LessonReportScreen {
  // Its title is "When did weather stop play?", or before the start "Ask
  // Daniel to cancel for the weather?"; its button "Report weather", or "Ask
  // to cancel".
  WeatherScreen.fromJson(super.j)
    : beforeStart = jsonBool(j, 'before_start'),
      choices = jsonList(
        j,
        'choices',
        (c) => (value: jsonString(c, 'value'), label: jsonString(c, 'label')),
      ),
      super.fromJson();

  final bool beforeStart;

  /// The times play could have stopped: "11:20 am · 30 min back", with the
  /// [value] sent back as `stopped_at`.
  final List<({String value, String label})> choices;
}

/// The sheet Decline opens. `shown` goes back with the press as it is
/// ([shownChanged]); null from an older server.
typedef DeclineQuestion = ({
  String question,
  String line,
  String button,
  String keep,
  String? shown,
});

/// A lesson, or a weekly lesson, the coach sent
/// (`GET /api/v1/student/lesson_links/:code`), in whatever state it is: open,
/// booked, declined, closed or taken back. What it offers says which: only an
/// open link this login may answer has a [question], [acceptLabel] and
/// [decline].
class LessonLinkPage {
  LessonLinkPage.fromJson(Map<String, dynamic> j)
    : when = jsonString(j, 'when'),
      title = jsonString(j, 'title'),
      question = jsonOptString(j, 'question'),
      lines = jsonStrings(j, 'lines'),
      rows = jsonList(j, 'rows', LessonFact.fromJson),
      notes = jsonList(
        j,
        'notes',
        (n) => (label: jsonString(n, 'label'), text: jsonString(n, 'text')),
      ),
      paymentLine = jsonOptString(j, 'payment_line'),
      acceptLabel = jsonOptString(jsonMap(j, 'buttons'), 'accept'),
      messageLabel = j.containsKey('chat_url') && j['chat_url'] == null
          ? null
          : jsonString(jsonMap(j, 'buttons'), 'message'),
      decline = switch (jsonOptMap(j, 'decline')) {
        final d? => (
          question: jsonString(d, 'question'),
          line: jsonString(d, 'line'),
          button: jsonString(d, 'button'),
          keep: jsonString(d, 'keep'),
          shown: d['shown'] as String?,
        ),
        null => null,
      },
      accept = switch (jsonOptMap(j, 'accept')) {
        final a? => LinkAccept.fromJson(a),
        null => null,
      },
      lesson = switch (j.containsKey('lesson')
          ? jsonOptMap(j, 'lesson')
          : null) {
        final l? => (id: jsonString(l, 'id'), label: jsonString(l, 'label')),
        null => null,
      },
      coachSlug = jsonString(jsonMap(j, 'coach'), 'slug');

  /// "Wed 16 Dec, 8:00 am", or "Wednesdays at 8:00 am, from Wed 16 Dec".
  final String when;

  /// "Chloe's serve with Daniel Reyes", or how it stands ("This link has
  /// closed").
  final String title;

  /// "Accept this lesson?"
  final String? question;
  final List<String> lines;
  final List<LessonFact> rows;
  final List<({String label, String text})> notes;
  final String? paymentLine;
  final String? acceptLabel;

  /// "Message Daniel".
  /// Null when the chat can't be opened any more: the coach's account is shut.
  final String? messageLabel;

  /// What Decline asks first: "Decline this lesson?".
  final DeclineQuestion? decline;

  /// What Accept asks for first, or why it can't be accepted yet; null
  /// unless the link waits for this login.
  final LinkAccept? accept;

  /// "See the lesson", once this login accepted it: the lesson it opens, the
  /// next one of a weekly lesson.
  final ({String id, String label})? lesson;

  /// The coach's address, which opens the chat with them ("Message Daniel").
  final String coachSlug;
}

/// The link's `accept`: the inputs hicoach.app's form has (each null when it
/// isn't asked for), or in [blocked] what stops this login accepting for now.
class LinkAccept {
  LinkAccept.fromJson(Map<String, dynamic> j)
    : blocked = switch (jsonOptMap(j, 'blocked')) {
        final b? => (
          line: jsonString(b, 'line'),
          button: jsonOptString(b, 'button'),
          webUrl: jsonOptString(b, 'web_url'),
        ),
        null => null,
      },
      shownCents = j.containsKey('shown_cents')
          ? jsonInt(j, 'shown_cents')
          : null,
      shown = j['shown'] as String?,
      name = switch (jsonOptMap(j, 'name')) {
        final n? => (
          label: jsonString(n, 'label'),
          hint: jsonString(n, 'hint'),
          value: jsonOptString(n, 'value'),
          max: jsonInt(n, 'max_length'),
        ),
        null => null,
      },
      birthYear = switch (jsonOptMap(j, 'birth_year')) {
        final y? => (
          label: jsonString(y, 'label'),
          years: switch (y['years']) {
            final List<dynamic> v when v.every((y) => y is int) =>
              v.cast<int>(),
            final v => throw FormatException(
              '"years" must be whole numbers: $v',
            ),
          },
        ),
        null => null,
      },
      place = switch (jsonOptMap(j, 'place')) {
        final p? => LinkPlace.fromJson(p),
        null => null,
      };

  /// "Lessons are paid by card. …", with "Add a card" and hicoach.app's card
  /// page; an account that can't book has no button.
  final ({String line, String? button, String? webUrl})? blocked;

  /// What the page said the card pays, sent back with Accept: when it has
  /// changed since, the API holds nothing. Null from a server without it.
  final int? shownCents;

  /// Where the lesson is and who books the court, sent back the same way.
  final String? shown;

  /// A new student's own name, or a new child's, with the name to offer.
  final ({String label, String hint, String? value, int max})? name;

  /// A new child's, one of [years].
  final ({String label, List<int> years})? birthYear;
  final LinkPlace? place;
}

/// A place the student chooses: picked from the search while [search] is
/// on (`POST .../place`), otherwise typed.
class LinkPlace {
  LinkPlace.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      search = jsonBool(j, 'search'),
      hint = jsonOptString(j, 'hint'),
      picked = switch (jsonOptMap(j, 'picked')) {
        final p? => (
          name: jsonString(p, 'name'),
          address: jsonOptString(p, 'address'),
        ),
        null => null,
      },
      typeHint = jsonString(j, 'type_hint'),
      detailLabel = jsonString(j, 'detail_label'),
      detailMax = jsonInt(j, 'detail_max_length');

  /// "Where would you like the lesson?"
  final String label;
  final bool search;

  /// The coach's distance charge, said before a place is picked.
  final String? hint;

  /// The place picked so far; it is kept, and a typed one is ignored.
  final ({String name, String? address})? picked;

  /// "For example, Condo court, East Coast", under a place that is typed.
  final String typeHint;
  final String detailLabel;
  final int detailMax;
}

/// A button about one learner's report in a class: weather, or that the coach
/// didn't show up.
typedef ClassNoShowAction = ({String learnerId, String label, String apiPath});

/// What was written about one of the family's places in a class, as on a
/// lesson, and the button under it: "Send your side", or "Add photos or PDFs".
typedef ClassDisagreement = ({
  DisagreementInfo said,
  ClassDisagreeAction? report,
  ClassDisagreeAction? addFiles,
});

/// "Report" about the place [placeId], or what follows it: its own screen.
typedef ClassDisagreeAction = ({String placeId, String label, String apiPath});

/// A group class the family is in (`GET /api/v1/student/group_classes/:id`),
/// as hicoach.app's class page has it: open, joined, waiting, full, started,
/// taken or cancelled. What it offers says which: only a place that can be
/// cancelled now is in [learners], and [joinLabel] and [waitLabel] are null
/// when they aren't offered.
class GroupClassPage {
  GroupClassPage.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      when = jsonString(j, 'when'),
      title = jsonString(j, 'title'),
      lines = jsonStrings(j, 'lines'),
      waits = jsonList(
        j,
        'waits',
        (w) => (
          learnerId: jsonString(w, 'learner_id'),
          line: jsonString(w, 'line'),
          button: jsonString(w, 'button'),
          otherWay: switch (jsonOptMap(w, 'other_way')) {
            final o? => (
              way: jsonString(o, 'way'),
              button: jsonString(o, 'button'),
              apiPath: jsonString(o, 'api_path'),
              shown: o['shown'] as String?,
            ),
            null => null,
          },
        ),
      ),
      approvals = jsonList(
        j,
        'approvals',
        (a) => (
          line: jsonString(a, 'line'),
          button: jsonString(a, 'button'),
          webUrl: jsonString(a, 'web_url'),
        ),
      ),
      reportWeather = switch (j.containsKey('report_weather')
          ? jsonOptMap(j, 'report_weather')
          : null) {
        final a? => _noShowAction(a),
        null => null,
      },
      reportNoShow = _noShowActions(j, 'report_no_show'),
      takeBackNoShow = _noShowActions(j, 'take_back_no_show'),
      reportDisagreement = _sentSince(
        j,
        'report_disagreement',
        _disagreeAction,
      ),
      disagreements = _sentSince(
        j,
        'disagreements',
        (d) => (
          said: DisagreementInfo.fromJson(d),
          report: switch (jsonOptMap(d, 'report')) {
            final a? => _disagreeAction(a),
            null => null,
          },
          // A lesson's box has the form here; a class's has its button.
          addFiles: switch (jsonOptMap(d, 'add_files_button')) {
            final a? => _disagreeAction(a),
            null => null,
          },
        ),
      ),
      description = jsonOptString(j, 'description'),
      rows = jsonList(j, 'rows', LessonFact.fromJson),
      notes = jsonList(
        j,
        'notes',
        (n) => (label: jsonString(n, 'label'), lines: jsonStrings(n, 'lines')),
      ),
      learners = jsonList(j, 'learners', ClassLearner.fromJson),
      joinLabel = jsonOptString(jsonMap(j, 'buttons'), 'join'),
      waitLabel = jsonOptString(jsonMap(j, 'buttons'), 'wait'),
      join = switch (jsonOptMap(j, 'join')) {
        final s? => ClassJoinStep.fromJson(s),
        null => null,
      },
      wait = switch (jsonOptMap(j, 'wait')) {
        final s? => ClassJoinStep.fromJson(s),
        null => null,
      },
      invite = switch (jsonOptMap(j, 'invite')) {
        final i? => (
          title: jsonString(i, 'title'),
          line: jsonString(i, 'line'),
          button: jsonString(i, 'button'),
          share: LinkShare.fromJson(jsonMap(i, 'share')),
        ),
        null => null,
      },
      messageLabel = jsonOptString(jsonMap(j, 'buttons'), 'message'),
      coachPageLabel = jsonMap(j, 'buttons').containsKey('coach_page')
          ? jsonOptString(jsonMap(j, 'buttons'), 'coach_page')
          : null,
      bookingPageLabel = jsonOptString(jsonMap(j, 'buttons'), 'booking_page'),
      coachSlug = jsonString(jsonMap(j, 'coach'), 'slug');

  /// None from a server of before 23 Dec 2026, which doesn't send them.
  static List<T> _sentSince<T>(
    Map<String, dynamic> j,
    String key,
    T Function(Map<String, dynamic>) read,
  ) => j.containsKey(key) ? jsonList(j, key, read) : const [];

  static List<ClassNoShowAction> _noShowActions(
    Map<String, dynamic> j,
    String key,
  ) => _sentSince(j, key, _noShowAction);

  static ClassNoShowAction _noShowAction(Map<String, dynamic> a) => (
    learnerId: jsonString(a, 'learner_id'),
    label: jsonString(a, 'label'),
    apiPath: jsonString(a, 'api_path'),
  );

  static ClassDisagreeAction _disagreeAction(Map<String, dynamic> a) => (
    placeId: jsonString(a, 'place_id'),
    label: jsonString(a, 'label'),
    apiPath: jsonString(a, 'api_path'),
  );

  final String id;

  /// "Wed 16 Dec, 8:00 am": the week the card opened, for a weekly class.
  final String when;

  /// "Your place is booked", or how it stands ("Daniel cancelled this class").
  final String title;
  final List<String> lines;

  /// The family's learners in line: "1 person is ahead of Chloe.", "Leave the
  /// waiting list", and the other way to wait they can change to, while the
  /// API offers it.
  final List<ClassWait> waits;

  /// A place whose payment the bank wants approved, on hicoach.app.
  final List<({String line, String button, String webUrl})> approvals;

  /// "Report weather", while it can be reported for the class; it opens its own
  /// screen.
  final ClassNoShowAction? reportWeather;

  /// "My coach didn't show up", once for each of the family's places it can be
  /// reported for now; each opens its own screen.
  final List<ClassNoShowAction> reportNoShow;

  /// "Daniel is here now": takes that learner's report back.
  final List<ClassNoShowAction> takeBackNoShow;

  /// "Report", once for each of the family's places it can be used for now
  /// with nothing written yet.
  final List<ClassDisagreeAction> reportDisagreement;

  /// What was written about the family's places, each with its button.
  final List<ClassDisagreement> disagreements;
  final String? description;
  final List<LessonFact> rows;
  final List<({String label, List<String> lines})> notes;
  final List<ClassLearner> learners;

  /// "Join the class" or "Add to the class", which opens [join].
  final String? joinLabel;

  /// "Join the waiting list", which opens [wait].
  final String? waitLabel;

  /// What joining the class asks first; null with [joinLabel].
  final ClassJoinStep? join;

  /// What joining its waiting list asks first; null with [waitLabel].
  final ClassJoinStep? wait;

  /// "Bring a friend", for a student with a place while there is space.
  final ({String title, String line, String button, LinkShare share})? invite;

  /// "Message Daniel"; null when the coach opens the link of their own class.
  final String? messageLabel;

  /// "Daniel's page", as on a lesson; null once [bookingPageLabel] goes there,
  /// and from a server from before it was sent.
  final String? coachPageLabel;

  /// "Go to Daniel's booking page", once another booking took the time.
  final String? bookingPageLabel;

  /// The coach's address, which opens the chat with them and their booking
  /// page.
  final String coachSlug;
}

/// One of the family's learners whose place in a class can be cancelled now,
/// and what cancelling it asks first.
class ClassLearner {
  ClassLearner.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      button = jsonString(j, 'button'),
      question = jsonString(j, 'question'),
      note = jsonOptString(j, 'note'),
      cost = jsonOptString(j, 'cost'),
      choices = jsonList(
        j,
        'choices',
        (c) => (
          scope: jsonString(c, 'scope'),
          label: jsonString(c, 'label'),
          // Not sent by a server from before 26 Dec 2026.
          shownCost: c['shown_cost'] as String?,
        ),
      ),
      keep = jsonString(j, 'keep'),
      line = jsonString(j, 'line');

  /// Sent back as `learner_id`.
  final String id;

  /// "Cancel Chloe's place".
  final String button;

  /// "Cancel Chloe's place in this class?"
  final String question;
  final String? note;

  /// What cancelling now costs; null while it is free.
  final String? cost;

  /// "Yes, cancel the place", or for a weekly class "Just this class" and
  /// "The entire series"; `scope` and `shownCost` go back as they came: when
  /// what it costs has changed since, nothing is cancelled.
  final List<({String scope, String label, String? shownCost})> choices;

  /// "Keep the place".
  final String keep;

  /// "You aren't charged for cancelling. Daniel is told."
  final String line;
}

/// One of the family's learners in line (GroupClassPage.waits).
typedef ClassWait = ({
  String learnerId,
  String line,
  String button,
  ({String way, String button, String apiPath, String? shown})? otherWay,
});

/// What joining a class, or its waiting list, asks first: who, the lines
/// under it, the button, or what stops it for now on hicoach.app.
class ClassJoinStep {
  ClassJoinStep.fromJson(Map<String, dynamic> j)
    : apiPath = jsonString(j, 'api_path'),
      lines = jsonStrings(j, 'lines'),
      oneWeek = j['one_week'] == null ? const [] : jsonStrings(j, 'one_week'),
      oneWeekClass = jsonOptString(j, 'one_week_class'),
      shown = j['shown'] as String?,
      shownCard = j['shown_card'] as String?,
      button = jsonString(j, 'button'),
      blocked = switch (jsonOptMap(j, 'blocked')) {
        final b? => (
          line: jsonString(b, 'line'),
          button: jsonString(b, 'button'),
          webUrl: jsonString(b, 'web_url'),
        ),
        null => null,
      },
      ways = switch (jsonOptMap(j, 'ways')) {
        final w? => (
          label: jsonString(w, 'label'),
          options: jsonList(
            w,
            'options',
            (o) => (
              way: jsonString(o, 'way'),
              label: jsonString(o, 'label'),
              line: jsonString(o, 'line'),
            ),
          ),
        ),
        null => null,
      },
      who = ClassJoinWho.fromJson(jsonMap(j, 'who'));

  /// Where the answer is sent.
  final String apiPath;

  /// What is held on the card and when; what the waiting list means.
  final List<String> lines;

  /// The learners [lines] say this week of a weekly class only for. Sent back
  /// as `one_week`, so joining never gives, or costs, more than was read.
  final List<String> oneWeek;

  /// The class [lines] speak of, sent back: once it has started, joining for
  /// that week only, or its waiting list, is refused rather than made for the
  /// week after.
  final String? oneWeekClass;

  /// What the class cost, and when and where it was, as it was read. Sent back
  /// as it is: when that has changed since, nobody joins ([shownChanged]).
  /// Null from an older server.
  final String? shown;

  /// The same for the card [lines] name; null when none is saved.
  final String? shownCard;

  /// "Add to the class", "Join the waiting list".
  final String button;

  /// A card to add, or a lesson to pay for, on hicoach.app first.
  final ({String line, String button, String webUrl})? blocked;

  /// The waiting list's two ways, one of which is sent as `way`: "When a
  /// place opens", "Join automatically" or "Tell me when there's a place",
  /// each with what it means. Null for joining the class.
  final ({
    String label,
    List<({String way, String label, String line})> options,
  })?
  ways;
  final ClassJoinWho who;
}

/// "Who is joining?": the login itself, its children by name, and a new
/// child with a birth year.
class ClassJoinWho {
  ClassJoinWho.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      myself = jsonString(jsonMap(j, 'myself'), 'label'),
      myselfTicked = jsonBool(jsonMap(j, 'myself'), 'ticked'),
      myselfIn = jsonBool(jsonMap(j, 'myself'), 'in'),
      children = jsonList(
        j,
        'children',
        (c) => (name: jsonString(c, 'name'), isIn: jsonBool(c, 'in')),
      ),
      newChild = _newChild(jsonMap(j, 'new_child')),
      mostChildren = jsonInt(j, 'most_children');

  final String label;

  /// "Me, Lisa Moh", and whether it starts ticked.
  final String myself;
  final bool myselfTicked;

  /// Whether the login has a place already: shown ticked, and not sent.
  final bool myselfIn;

  /// The login's children, sent back by name, and whether each has a place
  /// already (shown ticked, and not sent).
  final List<({String name, bool isIn})> children;
  final ({
    String button,
    String nameLabel,
    String birthYearLabel,
    String birthYearHint,
    List<int> years,
    int maxLength,
  })
  newChild;

  /// How many children the form takes at once.
  final int mostChildren;

  static ({
    String button,
    String nameLabel,
    String birthYearLabel,
    String birthYearHint,
    List<int> years,
    int maxLength,
  })
  _newChild(Map<String, dynamic> n) => (
    button: jsonString(n, 'button'),
    nameLabel: jsonString(n, 'name_label'),
    birthYearLabel: jsonString(n, 'birth_year_label'),
    birthYearHint: jsonString(n, 'birth_year_hint'),
    years: switch (n['years']) {
      final List<dynamic> v when v.every((y) => y is int) => v.cast<int>(),
      final v => throw FormatException('"years" must be whole numbers: $v'),
    },
    maxLength: jsonInt(n, 'max_length'),
  );
}

class LessonFact {
  LessonFact.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      value = jsonString(j, 'value'),
      mapsUrl = jsonOptString(j, 'maps_url');

  /// A row that is no place (the approval screen's When, For and Amount).
  const LessonFact(this.label, this.value) : mapsUrl = null;

  final String label;
  final String value;

  /// Opens the place in Google Maps.
  final String? mapsUrl;
}

/// The changes a lesson's page offers now (piece A4): each button's words, or
/// null when it isn't offered.
class LessonButtons {
  LessonButtons.fromJson(Map<String, dynamic> j)
    : message = j.containsKey('message')
          ? jsonOptString(j, 'message')
          : 'Message',
      coachPage = j.containsKey('coach_page')
          ? jsonOptString(j, 'coach_page')
          : null,
      move = jsonOptString(j, 'move'),
      cancel = jsonOptString(j, 'cancel'),
      takeBack = jsonOptString(j, 'take_back'),
      noMovesLine = jsonOptString(j, 'no_moves_line');

  /// Null when the chat can't be opened any more: the coach's account is
  /// shut. A server from before it was sent always has a chat.
  final String? message;

  /// "Daniel's page", which opens the coach's booking page; null while the
  /// coach's account is shut, and from a server from before it was sent.
  final String? coachPage;
  final String? move;
  final String? cancel;

  /// A booking the coach hasn't answered.
  final String? takeBack;

  /// Why there is no Move, for a coach who takes no requests.
  final String? noMovesLine;
}

/// The coach asks to move the lesson, and waits for this login's answer.
class CoachRequest {
  CoachRequest.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      title = jsonString(j, 'title'),
      lines = jsonStrings(j, 'lines'),
      choices = jsonList(
        j,
        'choices',
        (c) => (
          startsAt: jsonString(c, 'starts_at'),
          shown: c['shown'] as String?,
          free: jsonBool(c, 'free'),
          label: jsonString(c, 'label'),
        ),
      ),
      declineLabel = jsonString(j, 'decline_label');

  final String id;
  final String title;
  final List<String> lines;

  /// One button each while [free]; [startsAt] and [shown] go back as they came
  /// (null from an older server).
  final List<({String startsAt, String? shown, bool free, String label})>
  choices;
  final String declineLabel;
}

/// The family's own request to move the lesson, not answered yet.
class OwnRequest {
  OwnRequest.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      title = jsonString(j, 'title'),
      lines = jsonStrings(j, 'lines'),
      takeBackLabel = jsonString(j, 'take_back_label');

  final String id;
  final String title;
  final List<String> lines;
  final String takeBackLabel;
}

/// GET .../cancel: what to cancel first (a weekly lesson), then what it costs.
class CancelSheet {
  CancelSheet.fromJson(Map<String, dynamic> j)
    : scope = jsonOptString(j, 'scope'),
      keepLabel = jsonString(j, 'keep_label'),
      scopeQuestion = jsonOptString(j, 'scope_question'),
      scopeChoices = jsonList(
        j,
        'scope_choices',
        (c) => (scope: jsonString(c, 'scope'), label: jsonString(c, 'label')),
      ),
      question = jsonOptString(j, 'question'),
      introLines = jsonStrings(j, 'intro_lines'),
      lines = jsonList(
        j,
        'lines',
        (l) => (
          when: jsonString(l, 'when'),
          cost: jsonString(l, 'cost'),
          charged: jsonBool(l, 'charged'),
        ),
      ),
      noteLabel = jsonOptString(j, 'note_label'),
      noteMax = jsonInt(j, 'note_max'),
      button = jsonOptString(j, 'button'),
      shownCost = jsonOptString(j, 'shown_cost');

  final String? scope;
  final String keepLabel;
  final String? scopeQuestion;
  final List<({String scope, String label})> scopeChoices;

  /// "Cancel Sat 19 Dec, 11:00 am?"
  final String? question;

  /// What it costs, said first.
  final List<String> introLines;

  /// For every later lesson: each one's own cost.
  final List<({String when, String cost, bool charged})> lines;
  final String? noteLabel;
  final int noteMax;
  final String? button;

  /// What the sheet said it costs, to send back as it is: when that has
  /// changed since, nothing is cancelled (`cancel_cost_changed`).
  final String? shownCost;

  bool get asksScope => scopeChoices.isNotEmpty;
}

/// GET .../move: what to move and until when (a weekly lesson), then the
/// coach's free times.
class MoveSheet {
  MoveSheet.fromJson(Map<String, dynamic> j)
    : scope = jsonOptString(j, 'scope'),
      untilOn = jsonOptString(j, 'until_on'),
      title = jsonString(j, 'title'),
      keepLabel = jsonString(j, 'keep_label'),
      coachSlug = j.containsKey('coach_slug')
          ? jsonString(j, 'coach_slug')
          : null,
      shown = j['shown'] as String?,
      scopeChoices = jsonList(
        j,
        'scope_choices',
        (c) => (
          scope: jsonString(c, 'scope'),
          label: jsonString(c, 'label'),
          hint: jsonOptString(c, 'hint'),
        ),
      ),
      untilHint = jsonOptString(j, 'until_hint'),
      untilLabel = jsonOptString(j, 'until_label'),
      untilChoices = jsonList(
        j,
        'until_choices',
        (c) => (value: jsonString(c, 'value'), label: jsonString(c, 'label')),
      ),
      introLines = jsonStrings(j, 'intro_lines'),
      oneTime = jsonBool(j, 'one_time'),
      busyLine = _busyWords(j, 'busy_line'),
      suggested = switch (jsonOptMap(j, 'suggested')) {
        final day? => moveDay(day),
        null => null,
      },
      days = jsonList(j, 'days', moveDay),
      fold = dayFold(j),
      noneLine = jsonOptString(j, 'none_line'),
      messageLabel = jsonOptString(j, 'message_label'),
      noteLabel = jsonOptString(j, 'note_label'),
      noteMax = jsonInt(j, 'note_max'),
      button = jsonOptString(j, 'button');

  final String? scope;

  /// `YYYY-MM-DD`, once picked.
  final String? untilOn;

  /// When the lesson is, sent back as it came: when it was moved since, nothing
  /// is asked ([shownChanged]). Null from an older server.
  final String? shown;

  /// "Move Sat 19 Dec, 11:00 am", or the question being asked.
  final String title;
  final String keepLabel;

  /// Opens the chat with the coach; null from a server from before it was
  /// sent (22 Dec 2026).
  final String? coachSlug;
  final List<({String scope, String label, String? hint})> scopeChoices;
  final String? untilHint;
  final String? untilLabel;
  final List<({String value, String label})> untilChoices;
  final List<String> introLines;

  /// Only one time can be picked; else several, up to the coach's limit.
  final bool oneTime;

  /// What "Busy for you" means, while a time is marked so.
  final String? busyLine;

  /// "Suggested", the times near the lesson: shown first. They are on their
  /// own day as well.
  final MoveDay? suggested;
  final List<MoveDay> days;
  final DayFold? fold;

  /// No free time: said instead of the days, with [messageLabel] to open the
  /// chat with the coach.
  final String? noneLine;
  final String? messageLabel;
  final String? noteLabel;
  final int noteMax;
  final String? button;

  /// Every time offered, once.
  Set<String> get offered => {
    for (final day in days)
      for (final slot in day.slots) slot.value,
  };
}

/// A day of the move sheet: "Sun 13 Dec", and its free times. A time's
/// `note` names the weeks a change to the weekly lesson leaves out; its `busy`
/// is "Busy for you" when the login's own calendar has something then.
typedef MoveDay = ({
  String label,
  List<({String label, String value, String? note, String? busy})> slots,
});

/// Null from a server from before the words were sent (23 Dec 2026).
String? _busyWords(Map<String, dynamic> j, String key) =>
    j.containsKey(key) ? jsonOptString(j, key) : null;

MoveDay moveDay(Map<String, dynamic> d) => (
  label: jsonString(d, 'label'),
  slots: jsonList(
    d,
    'slots',
    (s) => (
      label: jsonString(s, 'label'),
      value: jsonString(s, 'value'),
      note: jsonOptString(s, 'note'),
      busy: _busyWords(s, 'busy_label'),
    ),
  ),
);

/// A long list of days: only [firstDays] of them show, from the one at
/// [firstShown]. [earlier] ("Show 3 earlier days") opens the ones before them
/// and [more] ("Show 15 more days") the ones after, each null when it has none.
/// Null when they all show, and from a server from before it was sent (22 Dec
/// 2026). One from before 23 Dec 2026 starts at the first day.
typedef DayFold = ({
  int firstShown,
  int firstDays,
  String? earlier,
  String? more,
  String fewer,
});

DayFold? dayFold(Map<String, dynamic> j) => switch (j.containsKey('fold')
    ? jsonOptMap(j, 'fold')
    : null) {
  final f? => (
    firstShown: f.containsKey('first_shown') ? jsonInt(f, 'first_shown') : 0,
    firstDays: jsonInt(f, 'first_days'),
    earlier: f.containsKey('earlier_label')
        ? jsonOptString(f, 'earlier_label')
        : null,
    more: f.containsKey('later_label')
        ? jsonOptString(f, 'later_label')
        : jsonString(f, 'more_label'),
    fewer: jsonString(f, 'fewer_label'),
  ),
  null => null,
};

/// GET /api/v1/student/skipped_weeks/:id: another time for a week of a
/// weekly lesson that has no lesson. The times have the move sheet's shape.
class SkippedWeekScreen {
  SkippedWeekScreen.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      when = jsonString(j, 'when'),
      who = jsonString(j, 'who'),
      coachSlug = jsonString(jsonMap(j, 'coach'), 'slug'),
      coachName = jsonString(jsonMap(j, 'coach'), 'name'),
      coachPhotoUrl = jsonOptString(jsonMap(j, 'coach'), 'photo_url'),
      introLines = jsonStrings(j, 'intro_lines'),
      oneTime = jsonBool(j, 'one_time'),
      maxTimes = jsonInt(j, 'max_times'),
      busyLine = _busyWords(j, 'busy_line'),
      suggested = switch (jsonOptMap(j, 'suggested')) {
        final day? => moveDay(day),
        null => null,
      },
      days = jsonList(j, 'days', moveDay),
      fold = dayFold(j),
      noneLine = jsonOptString(j, 'none_line'),
      messageLabel = jsonOptString(j, 'message_label'),
      noteLabel = jsonOptString(j, 'note_label'),
      noteMax = jsonInt(j, 'note_max'),
      amounts = [
        // Not sent by a server from before this.
        if (j.containsKey('amounts'))
          ...jsonList(
            j,
            'amounts',
            (a) => (
              from: jsonString(a, 'from'),
              shownCents: jsonShownCents(a),
              line: jsonOptString(a, 'line'),
            ),
          ),
      ],
      button = jsonOptString(j, 'button'),
      backLabel = jsonString(j, 'back_label');

  /// "Pick another time for Sat 2 Jan".
  final String title;

  /// The week's own time, "Sat 2 Jan, 11:00 am".
  final String when;

  /// "Chloe, 1 h".
  final String who;
  final String coachSlug;
  final String coachName;
  final String? coachPhotoUrl;
  final List<String> introLines;

  /// Only one time can be picked; else up to [maxTimes].
  final bool oneTime;
  final int maxTimes;

  /// What "Busy for you" means, while a time is marked so.
  final String? busyLine;

  /// "Suggested": shown first. Its times may be on their own day as well.
  final MoveDay? suggested;
  final List<MoveDay> days;
  final DayFold? fold;

  /// No free time: said instead of the days, with [messageLabel] to open the
  /// chat with the coach.
  final String? noneLine;
  final String? messageLabel;
  final String? noteLabel;
  final int noteMax;

  /// What asking costs from a start on, earliest first, in the server's words
  /// and cents; empty when no card pays. The other parent has no line.
  final List<({String from, int? shownCents, String? line})> amounts;
  final String? button;
  final String backLabel;

  /// The amount for the times picked: the last one that isn't after the
  /// earliest of them. The times are all written alike, so they sort as text.
  ({String from, int? shownCents, String? line})? amountFor(
    List<String> picked,
  ) {
    if (picked.isEmpty) return null;
    final first = ([...picked]..sort()).first;
    return amounts.where((a) => a.from.compareTo(first) <= 0).lastOrNull;
  }

  /// Every time offered, once.
  Set<String> get offered => {
    for (final day in [?suggested, ...days])
      for (final slot in day.slots) slot.value,
  };
}

/// What asking for another time answers: the API's notice, the request's
/// lesson page to open, and the bank's approval page when it wants one.
class SkippedWeekSent {
  SkippedWeekSent.fromJson(Map<String, dynamic> j)
    : notice = jsonString(j, 'notice'),
      lessonId = jsonString(jsonMap(j, 'lesson'), 'id'),
      approve = switch (jsonOptMap(j, 'approve')) {
        final a? => (
          line: jsonString(a, 'line'),
          // The payer's lesson to approve; null for the other parent, who
          // gets no page (`web_url` null): the line says who approves.
          lessonId: jsonOptString(a, 'web_url') == null
              ? null
              : jsonString(a, 'lesson_id'),
        ),
        null => null,
      };

  final String notice;
  final String lessonId;

  /// The bank wants to approve the hold: the lesson whose approval screen
  /// opens, null for the other parent when the weekly lesson's payer
  /// approves it.
  final ({String line, String? lessonId})? approve;
}
