import '../../core/models/json_fields.dart';
import 'find_coach_models.dart' show ClassRow;
import 'review_models.dart';

// What /api/v1/student/coaches/:slug/booking answers (docs/api/README.md,
// "Booking"). Every word and amount is the backend's and is shown as it is.

/// A value to send and the words for it: a sport, a class size, who books
/// the court.
typedef BookingChoice = ({String value, String label});

BookingChoice _choice(Map<String, dynamic> j, String key) =>
    (value: jsonString(j, key), label: jsonString(j, 'label'));

/// The booking screen for one coach at one length.
class BookingScreen {
  BookingScreen.fromJson(Map<String, dynamic> j)
    : coachName = jsonString(jsonMap(j, 'coach'), 'name'),
      coachPhotoUrl = jsonOptString(jsonMap(j, 'coach'), 'photo_url'),
      coachVideo = _video(jsonMap(j, 'coach')),
      coachBadge = _badge(jsonMap(j, 'coach')),
      coachTags = jsonMap(j, 'coach').containsKey('tags')
          ? jsonStrings(jsonMap(j, 'coach'), 'tags')
          : const [],
      coachAbout = _about(jsonMap(j, 'coach')),
      coachHeart = _heart(jsonMap(j, 'coach')),
      messageLabel = jsonMap(j, 'coach').containsKey('message_label')
          ? jsonString(jsonMap(j, 'coach'), 'message_label')
          : null,
      replyLine = jsonMap(j, 'coach').containsKey('reply_line')
          ? jsonOptString(jsonMap(j, 'coach'), 'reply_line')
          : null,
      reviews = BookingReviews.of(j),
      reportReview = reportWords(j, 'review'),
      reportCoach = reportWords(j, 'profile'),
      coachReportedLine = j.containsKey('report')
          ? switch (jsonOptMap(jsonMap(j, 'report'), 'profile')) {
              final p? => jsonOptString(p, 'reported_line'),
              null => null,
            }
          : null,
      priceLines = jsonStrings(j, 'price_lines'),
      creditLines = j.containsKey('credit_lines')
          ? jsonStrings(j, 'credit_lines')
          : const [],
      classes = _classes(j),
      state = jsonString(j, 'state'),
      stateLine = jsonOptString(j, 'state_line'),
      webLabel = jsonOptString(j, 'web_label'),
      webUrl = jsonOptString(j, 'web_url'),
      packages = _packages(j),
      lengthLabel = jsonString(j, 'length_label'),
      lengths = jsonList(
        j,
        'lengths',
        (l) => (
          minutes: jsonInt(l, 'minutes'),
          label: jsonString(l, 'label'),
          current: jsonBool(l, 'current'),
        ),
      ),
      lengthPriceLines = jsonStrings(j, 'length_price_lines'),
      suggested = switch (j.containsKey('suggested')
          ? jsonOptMap(j, 'suggested')
          : null) {
        final s? => (
          name: jsonString(s, 'label'),
          starts: jsonList(s, 'starts', BookingStart.fromJson),
        ),
        null => null,
      },
      // Read only when sent, so an answer from before it existed loads.
      steps = j.containsKey('steps') ? jsonStrings(j, 'steps') : const [],
      days = jsonList(j, 'days', BookingDay.fromJson),
      noneLine = jsonOptString(j, 'none_line'),
      customLabel = jsonOptString(j, 'custom_label'),
      busyLabel = jsonString(j, 'busy_label'),
      busyLine = jsonOptString(j, 'busy_line'),
      maxTimes = jsonInt(j, 'max_times'),
      sports = jsonList(j, 'sports', (s) => _choice(s, 'id')),
      classLabel = jsonOptString(j, 'class_label'),
      classChoices = jsonList(j, 'class_choices', (s) => _choice(s, 'value')),
      classLines = jsonStrings(j, 'class_lines'),
      whoLabel = jsonString(j, 'who_label'),
      people = jsonList(
        j,
        'people',
        (p) => (value: jsonString(p, 'id'), label: jsonString(p, 'name')),
      ),
      newChild = NewChildField.fromJson(jsonMap(j, 'new_child')),
      repeatLabel = jsonString(j, 'repeat_label'),
      placeRow = jsonString(jsonMap(j, 'rows'), 'place'),
      courtRow = jsonString(jsonMap(j, 'rows'), 'court'),
      noteRow = jsonString(jsonMap(j, 'rows'), 'note'),
      place = PlaceRow.fromJson(jsonMap(j, 'place')),
      courtUnset = jsonString(jsonMap(j, 'court'), 'unset'),
      courtQuestion = jsonString(jsonMap(j, 'court'), 'question'),
      courtChoices = jsonList(
        jsonMap(j, 'court'),
        'choices',
        (c) => _choice(c, 'value'),
      ),
      title = j['title'] == null
          ? null
          : (
              label: jsonString(jsonMap(j, 'title'), 'label'),
              hint: jsonString(jsonMap(j, 'title'), 'hint'),
              max: jsonInt(jsonMap(j, 'title'), 'max'),
            ),
      noteUnset = jsonString(jsonMap(j, 'note'), 'unset'),
      noteLabel = jsonString(jsonMap(j, 'note'), 'label'),
      noteMax = jsonInt(jsonMap(j, 'note'), 'max'),
      promo = j['promo'] == null
          ? null
          : PromoRow.fromJson(jsonMap(j, 'promo')),
      moneyLine = jsonString(j, 'money_line'),
      weatherLine = j['weather_line'] as String?,
      cardLine = j['card_line'] as String?,
      button = jsonString(j, 'button'),
      sendingLabel = j.containsKey('sending_label')
          ? jsonString(j, 'sending_label')
          : jsonString(j, 'button');

  final String coachName;
  final String? coachPhotoUrl;

  /// The showcase video, a signed link that runs out within 6 hours, and its
  /// button's words ("Watch Daniel's video"). Null without a video, and from
  /// a server older than slice 11's piece 3.
  final ({String url, String label})? coachVideo;

  /// Null unless HiCoach has checked the coach.
  final CoachBadge? coachBadge;

  /// The coach's tags in their fixed order ("Balls provided").
  final List<String> coachTags;

  /// "About Daniel" and what the coach wrote; null when they wrote nothing,
  /// and from a server from before it existed.
  final ({String heading, String text})? coachAbout;

  static ({String heading, String text})? _about(Map<String, dynamic> coach) {
    if (!coach.containsKey('about')) return null;
    final text = jsonOptString(coach, 'about');
    return text == null
        ? null
        : (heading: jsonString(coach, 'about_heading'), text: text);
  }

  /// The heart (slice 11, piece 8): whether the coach is a favourite and its
  /// name for a screen reader; null while the screen shows no heart, and from
  /// a server older than piece 8.
  final ({bool on, String label})? coachHeart;

  static ({bool on, String label})? _heart(Map<String, dynamic> coach) =>
      coach['heart'] == true
      ? (
          on: jsonBool(coach, 'favourite'),
          label: jsonString(coach, 'heart_label'),
        )
      : null;

  /// "Message Daniel", which opens the chat with the coach; null from a
  /// server older than 23 Dec 2026.
  final String? messageLabel;

  /// "Usually replies within 1 hour"; null until the coach has answered
  /// enough messages to say, and from a server older than 23 Dec 2026.
  final String? replyLine;

  /// The coach's rating and newest reviews; null from a server older than
  /// slice 11's piece 6a.
  final BookingReviews? reviews;

  /// The words for reporting a review and the coach's profile to HiCoach.
  final ReportWords? reportReview;
  final ReportWords? reportCoach;

  /// "You reported this coach. HiCoach will look at it.", while the person's
  /// report is open.
  final String? coachReportedLine;

  static ({String url, String label})? _video(Map<String, dynamic> coach) {
    if (!coach.containsKey('video_url')) return null;
    final url = jsonOptString(coach, 'video_url');
    final label = jsonOptString(coach, 'video_label');
    return url == null || label == null ? null : (url: url, label: label);
  }

  static CoachBadge? _badge(Map<String, dynamic> coach) {
    if (!coach.containsKey('badge')) return null;
    final badge = jsonOptMap(coach, 'badge');
    return badge == null ? null : CoachBadge.fromJson(badge);
  }

  /// "Tennis · S$80 an hour".
  final List<String> priceLines;

  /// The credit left with this coach: "10 h of credit until 22 Dec 2027".
  final List<String> creditLines;

  /// The coach's classes anyone can join, the first [shown] of them open and
  /// the rest behind [moreLabel]; null without any, and from a server older
  /// than 23 Dec 2026.
  final ({String heading, List<ClassRow> rows, int shown, String? moreLabel})?
  classes;

  static ({String heading, List<ClassRow> rows, int shown, String? moreLabel})?
  _classes(Map<String, dynamic> j) {
    if (!j.containsKey('classes')) return null;
    final rows = jsonList(j, 'classes', ClassRow.fromJson);
    if (rows.isEmpty) return null;
    return (
      heading: jsonString(j, 'classes_heading'),
      rows: rows,
      shown: jsonInt(j, 'classes_shown'),
      moreLabel: jsonOptString(j, 'more_classes_label'),
    );
  }

  /// `open`, or `closed`, `stopped`, `owes` or `card`: then [stateLine]
  /// stands in place of the form.
  final String state;
  final String? stateLine;

  /// For `owes` and `card`: hicoach.app's card page, until the app has one.
  final String? webLabel;
  final String? webUrl;

  bool get open => state == 'open';

  /// "Buy a package", while the coach has a package on offer that this login
  /// could buy; null otherwise, and from a server older than 22 Dec 2026.
  final String? packages;

  static String? _packages(Map<String, dynamic> j) {
    if (!j.containsKey('packages')) return null;
    final packages = jsonOptMap(j, 'packages');
    return packages == null ? null : jsonString(packages, 'label');
  }

  final String lengthLabel;
  final List<({int minutes, String label, bool current})> lengths;

  /// "1 h 30 min, S$120", one for each sport.
  final List<String> lengthPriceLines;

  /// "Suggested": free starts near the time asked for, each with its day in
  /// its label. They are on their days too.
  final ({String name, List<BookingStart> starts})? suggested;

  /// The booking's steps: "Pick a time", "Add a card" (only with none
  /// saved) and "Book".
  final List<String> steps;

  /// The days of the next 4 weeks with a free start.
  final List<BookingDay> days;

  /// No free start at this length.
  final String? noneLine;

  /// "Custom time"; null when the coach has custom times off.
  final String? customLabel;

  /// "Busy for you", under a start the login's calendar has something at.
  final String busyLabel;
  final String? busyLine;
  final int maxTimes;

  /// Empty unless the coach teaches several: then one is sent as `sport_id`.
  final List<BookingChoice> sports;
  final String? classLabel;

  /// Sent as `class_size`; empty without group class rates.
  final List<BookingChoice> classChoices;
  final List<String> classLines;

  final String whoLabel;

  /// Sent as `learner_id`: `""` for the login, a child's id, or [newChildId].
  final List<BookingChoice> people;
  static const newChildId = 'new';
  final NewChildField newChild;
  final String repeatLabel;

  /// The names of the three rows: "Place", "Court booking", "Note".
  final String placeRow;
  final String courtRow;
  final String noteRow;
  final PlaceRow place;

  /// "Not sure yet".
  final String courtUnset;
  final String courtQuestion;
  final List<BookingChoice> courtChoices;

  /// "Lesson title (optional)", in the note's row; null from a server that
  /// takes none.
  final ({String label, String hint, int max})? title;

  /// "Add".
  final String noteUnset;
  final String noteLabel;
  final int noteMax;

  /// The "Promo code" row; null unless the coach has a code running, and
  /// from a server older than slice 11's piece 14: then there is no row.
  final PromoRow? promo;

  /// The general one, before a start is picked.
  final String moneyLine;

  /// The coach's weather rule, under it; null from an older server.
  final String? weatherLine;

  /// "You add a card next. Nothing is taken when you add your card."; null
  /// with a card, or while payments are off.
  final String? cardLine;

  /// "Book now", and "Sending your booking" while it is on its way.
  final String button;
  final String sendingLabel;
}

/// The rating under the coach's name, and the newest 5 reviews after the
/// times, with "Show all reviews" when more show in all.
class BookingReviews {
  BookingReviews.fromJson(Map<String, dynamic> j)
    : rating = CoachRating.fromJson(jsonMap(j, 'rating')),
      newest = jsonList(j, 'reviews', ShownReview.fromJson),
      allCount = jsonInt(j, 'all_reviews_count'),
      heading = jsonString(j, 'reviews_heading'),
      allLabel = jsonString(j, 'all_reviews_label');

  static BookingReviews? of(Map<String, dynamic> j) =>
      j.containsKey('reviews_heading') ? BookingReviews.fromJson(j) : null;

  final CoachRating rating;
  final List<ShownReview> newest;
  final int allCount;

  /// "Reviews".
  final String heading;

  /// "Show all reviews": only while more show than [newest] holds.
  final String allLabel;
  bool get more => allCount > newest.length;
}

/// The badge: "Verified Coach" or "ID checked", its words for a screen
/// reader, and the line a tap shows ("HiCoach has checked this coach's ID.").
class CoachBadge {
  CoachBadge.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      spoken = jsonString(j, 'spoken'),
      line = jsonString(j, 'line'),
      seal = badgeSeal(j);

  final String label;
  final String spoken;
  final String line;

  /// The filled seal of a verified coach; false draws its outline.
  final bool seal;
}

/// A server from before "ID checked" sends no `seal`, and only verified
/// coaches have a badge there.
bool badgeSeal(Map<String, dynamic> badge) => badge['seal'] != false;

class BookingDay {
  BookingDay.fromJson(Map<String, dynamic> j)
    : date = jsonString(j, 'date'),
      name = jsonString(j, 'name'),
      number = jsonString(j, 'number'),
      label = jsonString(j, 'label'),
      parts = jsonList(
        j,
        'parts',
        (p) => (
          name: jsonString(p, 'name'),
          starts: jsonList(p, 'starts', BookingStart.fromJson),
        ),
      );

  /// "2026-12-13", sent as the custom time's `day`.
  final String date;

  /// "Sun", "13", "Sun 13 Dec".
  final String name;
  final String number;
  final String label;

  /// "Morning", "Afternoon", "Evening".
  final List<({String name, List<BookingStart> starts})> parts;
}

class BookingStart {
  BookingStart.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      startsAt = jsonString(j, 'starts_at'),
      from = jsonInstant(j, 'starts_at'),
      to = jsonInstant(j, 'ends_at'),
      free = jsonBool(j, 'free'),
      span = jsonString(j, 'span'),
      takenLine = jsonOptString(j, 'taken_line'),
      busy = jsonBool(j, 'busy');

  /// "7:00 am".
  final String label;

  /// Sent in `times`, exactly as given.
  final String startsAt;
  final DateTime from;
  final DateTime to;
  final bool free;

  /// "Sun 13 Dec, 7:00 to 8:00 am": listed once picked.
  final String span;

  /// "Daniel isn't free 7:30 to 8:30 am.", said when a taken start is tapped.
  final String? takenLine;
  final bool busy;

  /// The two lessons would overlap, so both can't be asked for.
  bool overlaps(BookingStart other) =>
      from.isBefore(other.to) && other.from.isBefore(to);
}

class NewChildField {
  NewChildField.fromJson(Map<String, dynamic> j)
    : nameLabel = jsonString(j, 'name_label'),
      nameMax = jsonInt(j, 'name_max'),
      yearLabel = jsonString(j, 'year_label'),
      years = switch (j['years']) {
        final List<dynamic> v when v.every((y) => y is int) => v.cast<int>(),
        final v => throw FormatException('"years" must be whole numbers: $v'),
      };

  final String nameLabel;
  final int nameMax;
  final String yearLabel;
  final List<int> years;
}

/// The "Place" row's words and limits.
class PlaceRow {
  PlaceRow.fromJson(Map<String, dynamic> j)
    : unset = jsonString(j, 'unset'),
      needed = jsonString(j, 'needed'),
      label = jsonString(j, 'label'),
      hint = jsonString(j, 'hint'),
      classHint = j.containsKey('class_hint')
          ? jsonString(j, 'class_hint')
          : null,
      search = jsonBool(j, 'search'),
      chargeHint = jsonOptString(j, 'charge_hint'),
      max = jsonInt(j, 'max'),
      detailLabel = jsonString(j, 'detail_label'),
      detailMax = jsonInt(j, 'detail_max');

  /// "Agree with Daniel".
  final String unset;

  /// "Needed for a class": the row's words while a group class is picked.
  final String needed;
  final String label;
  final String hint;

  /// In place of [hint] while a group class is picked; null from a server
  /// older than 23 Dec 2026.
  final String? classHint;

  /// Picked from Google's suggestions; otherwise typed as `location_name`.
  final bool search;
  final String? chargeHint;
  final int max;
  final String detailLabel;
  final int detailMax;
}

/// The "Promo code" row's words and limit.
class PromoRow {
  PromoRow.fromJson(Map<String, dynamic> j)
    : row = jsonString(j, 'row'),
      unset = jsonString(j, 'unset'),
      label = jsonString(j, 'label'),
      hint = jsonString(j, 'hint'),
      max = jsonInt(j, 'max');

  /// "Promo code" and "Add".
  final String row;
  final String unset;
  final String label;

  /// "What it takes off shows above the button."
  final String hint;
  final int max;
}

/// One of the custom time's days, starts or ends: the value to send, the
/// words for it, and whether it is the one asked about.
typedef CustomChoice = ({String value, String label, bool current});

List<CustomChoice> _customChoices(Map<String, dynamic> j, String key) =>
    jsonList(
      j,
      key,
      (c) => (
        value: jsonString(c, 'value'),
        label: jsonString(c, 'label'),
        current: jsonBool(c, 'current'),
      ),
    );

/// The custom time (`.../booking/custom`): the day, the start and the end,
/// and whether the coach is free then.
class BookingCustom {
  BookingCustom.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      withLine = jsonString(j, 'with_line'),
      dayLabel = jsonString(j, 'day_label'),
      startsLabel = jsonString(j, 'starts_label'),
      endsLabel = jsonString(j, 'ends_label'),
      days = _customChoices(j, 'days'),
      starts = _customChoices(j, 'starts'),
      ends = _customChoices(j, 'ends'),
      time = (
        day: jsonString(jsonMap(j, 'time'), 'day'),
        starts: jsonString(jsonMap(j, 'time'), 'starts'),
        minutes: jsonString(jsonMap(j, 'time'), 'minutes'),
      ),
      free = jsonBool(j, 'free'),
      saidLine = jsonString(j, 'said_line'),
      span = jsonString(j, 'span'),
      priceLines = jsonStrings(j, 'price_lines'),
      nextLabel = jsonString(j, 'next_label');

  /// "Custom time" and "Tennis with Daniel, S$80 an hour".
  final String title;
  final String withLine;
  final String dayLabel;
  final String startsLabel;
  final String endsLabel;
  final List<CustomChoice> days;
  final List<CustomChoice> starts;

  /// An end's value is the length in minutes.
  final List<CustomChoice> ends;

  /// The time as the API read it: asked about again, and sent, as it is.
  final CustomTime time;

  /// Only then can it be asked for.
  final bool free;

  /// "Daniel has nothing on then.", or why it can't be had.
  final String saidLine;

  /// "Wed 16 Dec, 6:00 to 7:15 am" and "1 h 15 min, S$100".
  final String span;
  final List<String> priceLines;
  final String nextLabel;
}

/// A custom time as it is sent: `day`, `starts` and `minutes`.
typedef CustomTime = ({String day, String starts, String minutes});

extension CustomTimeQuery on CustomTime {
  Map<String, String> get query => {
    'day': day,
    'starts': starts,
    'minutes': minutes,
  };
}

/// The details step for the request as it stands.
class BookingDetails {
  BookingDetails.fromJson(Map<String, dynamic> j)
    : moneyLine = jsonString(j, 'money_line'),
      weatherLine = j['weather_line'] as String?,
      promoLine = j['promo_line'] == null ? null : jsonString(j, 'promo_line'),
      promoRefusal = j['promo_refusal'] as String?,
      title = jsonOptString(j, 'title'),
      line = jsonOptString(j, 'line'),
      cardLine = j['card_line'] as String?,
      steps = j.containsKey('steps') ? jsonStrings(j, 'steps') : null,
      shownCents = jsonShownCents(j),
      shown = j['shown'] as String?,
      weekly = switch (jsonOptMap(j, 'weekly')) {
        final w? => (
          question: jsonString(w, 'question'),
          lines: jsonStrings(w, 'lines'),
          yesLabel: jsonString(w, 'yes_label'),
          noLabel: jsonString(w, 'no_label'),
          firstTime: w['first_time'] == true,
        ),
        null => null,
      },
      weeklyShownCents = switch (jsonOptMap(j, 'weekly')) {
        final w? => jsonShownCents(w),
        null => null,
      };

  /// "S$80 is held on your card, not taken. Free to cancel until 24 hours
  /// before."
  final String moneyLine;

  /// The coach's weather rule; null from an older server.
  final String? weatherLine;

  /// What the code typed takes off ("This lesson is S$40 (S$40 off with
  /// SUMMER10)."), or why it can't be used; null with no code typed.
  final String? promoLine;

  /// That sentence when the code can't be used, said under its box; null
  /// otherwise, and from an older server.
  final String? promoRefusal;

  /// "Wed 16 Dec, 7:00 am" and "1 h of tennis with Daniel, S$80"; null while
  /// the request would be refused.
  final String? title;
  final String? line;

  /// The screen's card line and steps for this request: with no card saved,
  /// one is needed only for what credit doesn't pay for. [steps] is null from
  /// an older server: then the screen's own two stand.
  final String? cardLine;
  final List<String>? steps;

  /// What the card pays as these words say it, sent back with the booking as
  /// it came; null while the request would be refused.
  final int? shownCents;

  /// The same for the coach's rules these words and [weekly] say: free
  /// cancelling, and what counts when weather stops a lesson.
  final String? shown;

  /// Asked before sending while "Repeat every week" is off. The first time
  /// with this coach, "Just this lesson" is the green button (an older server
  /// doesn't say).
  final ({
    String question,
    List<String> lines,
    String yesLabel,
    String noLabel,
    bool firstTime,
  })?
  weekly;

  /// What is sent back in place of [shownCents] after a yes to [weekly]: what
  /// each lesson costs, as the question says.
  final int? weeklyShownCents;
}

/// The place picked from the suggestions, with the coach's distance charge.
class PickedPlace {
  PickedPlace.fromJson(
    Map<String, dynamic> j, {
    required this.ticket,
    required this.session,
  }) : name = jsonString(j, 'name'),
       address = jsonOptString(j, 'address'),
       chargeCents = jsonInt(j, 'charge_cents'),
       chargeLine = jsonOptString(j, 'charge_line'),
       shown = j['shown'] as String?;

  final String ticket;

  /// The search it was picked in, sent as `place_session`.
  final String session;
  final String name;
  final String? address;

  /// Sent back as `place_charge_cents`; never shown or added up here.
  final int chargeCents;
  final String? chargeLine;

  /// Sent back as `place_shown`: what [chargeLine] says of a lesson that no
  /// trip is made for.
  final String? shown;
}

/// What sending answers.
class BookingSent {
  BookingSent.fromJson(Map<String, dynamic> j)
    : sent = switch (j.containsKey('sent') ? jsonOptMap(j, 'sent') : null) {
        final s? => (
          title: jsonString(s, 'title'),
          line: jsonString(s, 'line'),
        ),
        null => (title: jsonString(j, 'notice'), line: ''),
      },
      lessonId = switch (jsonOptMap(j, 'lesson')) {
        final lesson? => jsonString(lesson, 'id'),
        null => null,
      },
      weeklyRequestId = jsonStrings(j, 'lesson_ids').isEmpty
          ? jsonStrings(j, 'weekly_request_ids').firstOrNull
          : null,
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
      },
      calendarOffer = switch (jsonOptMap(j, 'calendar_offer')) {
        final o? => CalendarOffer.fromJson(o),
        null => null,
      };

  /// "Booking sent" and "Daniel has to accept before the lesson is
  /// confirmed. ...".
  final ({String title, String line}) sent;

  /// The lesson's page to open, when one lesson was asked for; else Lessons.
  final String? lessonId;

  /// The first weekly request's page to open, when only weekly requests were
  /// asked for (no lesson yet).
  final String? weeklyRequestId;

  /// The bank wants to approve the hold: the lesson whose approval screen
  /// opens, null for someone who doesn't pay (the line then says who
  /// approves).
  final ({String line, String? lessonId})? approve;

  /// The card after a person's first booking; null when it isn't offered.
  final CalendarOffer? calendarOffer;
}

/// [BookingSent.sent] with the steps the booking went through.
typedef BookingSentWords = ({String title, String line, List<String> steps});

/// A calendar card's words: its title, its line and its button.
typedef CalendarOfferWords = ({String title, String line, String buttonLabel});

CalendarOfferWords _offerWords(Map<String, dynamic> j) => (
  title: jsonString(j, 'title'),
  line: jsonString(j, 'line'),
  buttonLabel: jsonString(j, 'button_label'),
);

/// `calendar_offer`: hicoach.app's card words while Google Calendar can be
/// connected, and the iPhone's always.
class CalendarOffer {
  CalendarOffer.fromJson(Map<String, dynamic> j)
    : google = jsonBool(j, 'google') ? _offerWords(j) : null,
      iphone = _offerWords(jsonMap(j, 'iphone'));

  /// Null while Google Calendar can't be connected.
  final CalendarOfferWords? google;
  final CalendarOfferWords iphone;

  /// The words to show: the iPhone's on an iPhone, else Google's, else none.
  CalendarOfferWords? wordsFor({required bool iphone}) =>
      iphone ? this.iphone : google;
}
