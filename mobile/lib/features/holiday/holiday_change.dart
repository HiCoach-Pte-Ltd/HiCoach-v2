import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import '../links/link_models.dart' show LinkPrefill;
import 'holiday_preview.dart';

/// What removing a holiday, or changing its dates, did: the API's `done`.
/// [told] is null when nobody is told.
class HolidayChangeDone {
  const HolidayChangeDone({
    required this.title,
    required this.lines,
    required this.told,
  });

  final String title;
  final List<String> lines;
  final String? told;

  factory HolidayChangeDone.fromJson(Map<String, dynamic> json) =>
      HolidayChangeDone(
        title: jsonString(json, 'title'),
        lines: jsonStrings(json, 'lines'),
        told: jsonOptString(json, 'told'),
      );
}

/// A lesson that stays cancelled, and who and where "Send lesson link" fills
/// in for it: [link] is null for a lesson nobody has claimed yet, and from a
/// server older than it.
class StayingLesson {
  const StayingLesson({required this.card, this.link});

  final LessonCard card;
  final StayingLink? link;

  factory StayingLesson.fromJson(Map<String, dynamic> json) {
    final card = LessonCard.fromJson(json);
    // Read only when sent, so a response from before it existed still loads.
    final link = json.containsKey('link') ? jsonOptMap(json, 'link') : null;
    return StayingLesson(
      card: card,
      link: link == null ? null : StayingLink.fromJson(link, card),
    );
  }
}

/// The API's `link` on a lesson that stays cancelled, with the card's place,
/// time and length: what New lesson opens with.
class StayingLink {
  const StayingLink({
    required this.learnerId,
    required this.payerId,
    required this.prefill,
  });

  final String learnerId;
  final String payerId;
  final LinkPrefill prefill;

  factory StayingLink.fromJson(Map<String, dynamic> json, LessonCard card) =>
      StayingLink(
        learnerId: jsonString(json, 'learner_id'),
        payerId: jsonString(json, 'payer_id'),
        prefill: LinkPrefill(
          sportId: jsonString(json, 'sport_id'),
          placeId: jsonOptString(json, 'place_id'),
          placeName: card.locationName,
          placeDetail: jsonOptString(json, 'location_detail'),
          startsAt: card.startsAt,
          minutes: card.duration.inMinutes,
        ),
      );
}

/// The answer of `GET /api/v1/coach/holidays/:id/change_preview`, and of
/// `DELETE` / `PATCH /api/v1/coach/holidays/:id` (the same, with [done] set),
/// parsed strictly. The app shows the API's sentences as given.
class HolidayChange {
  const HolidayChange({
    required this.startsOn,
    required this.endsOn,
    required this.afterStartsOn,
    required this.afterEndsOn,
    required this.warning,
    required this.back,
    required this.backLine,
    required this.staying,
    required this.stayingLine,
    required this.cancelled,
    this.classes = const [],
    required this.requests,
    required this.students,
    required this.whatHappens,
    required this.done,
  });

  /// The holiday as it is (midnight UTC of the Singapore dates).
  final DateTime startsOn;
  final DateTime endsOn;

  /// Its dates afterwards; both null when it is removed whole.
  final DateTime? afterStartsOn;
  final DateTime? afterEndsOn;

  final String? warning;

  /// The series lessons that come back, as they will be (an empty id for a
  /// week whose lesson is not made yet).
  final List<LessonCard> back;
  final String? backLine;

  /// The lessons in the freed days that stay cancelled.
  final List<StayingLesson> staying;
  final String? stayingLine;

  /// For days added: what they cancel, as a new holiday's review shows it.
  final List<HolidayLesson> cancelled;

  /// For days added: the group classes in them, which are cancelled.
  final List<HolidayClass> classes;
  final HolidayRequests requests;
  final List<HolidayStudent> students;
  final List<String> whatHappens;
  final HolidayChangeDone? done;

  factory HolidayChange.fromJson(Map<String, dynamic> json) {
    final holiday = jsonMap(json, 'holiday');
    final after = jsonOptMap(json, 'after');
    final done = jsonOptMap(json, 'done');
    return HolidayChange(
      startsOn: jsonDate(holiday, 'starts_on'),
      endsOn: jsonDate(holiday, 'ends_on'),
      afterStartsOn: after == null ? null : jsonDate(after, 'starts_on'),
      afterEndsOn: after == null ? null : jsonDate(after, 'ends_on'),
      warning: jsonOptString(json, 'warning'),
      back: jsonList(json, 'back', _card),
      backLine: jsonOptString(json, 'back_line'),
      staying: jsonList(json, 'staying', StayingLesson.fromJson),
      stayingLine: jsonOptString(json, 'staying_line'),
      cancelled: jsonList(json, 'cancelled', HolidayLesson.fromJson),
      classes: HolidayClass.listFromJson(json),
      requests: HolidayRequests.fromJson(jsonMap(json, 'requests')),
      students: jsonList(json, 'students', HolidayStudent.fromJson),
      whatHappens: jsonStrings(json, 'what_happens'),
      done: done == null ? null : HolidayChangeDone.fromJson(done),
    );
  }

  static LessonCard _card(Map<String, dynamic> json) =>
      LessonCard.fromJson({...json, 'id': json['id'] ?? ''});
}
