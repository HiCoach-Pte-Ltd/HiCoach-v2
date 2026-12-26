import '../../core/models/get_checked.dart';
import '../../core/models/id_check_row.dart';
import '../../core/models/json_fields.dart';

/// The coach's settings (`GET /api/v1/coach/settings`): each lesson rule's
/// choices with the one in use marked, the distance surcharges, the tags, and
/// the sentence the API writes under each rule.
class CoachSettings {
  const CoachSettings({
    required this.cancellation,
    required this.minimumNotice,
    required this.travel,
    required this.weatherStep,
    required this.rescheduleTimes,
    required this.tags,
    required this.surchargeTiers,
    required this.tripsStartFrom,
    this.tripsStartPlaceId,
    this.tripsStartAddress,
    required this.surchargeWhenNoTrip,
    required this.lines,
    required this.responseTime,
    this.customTimes = true,
    this.ratingLine,
    this.confirmSameTimeAccept,
    this.inFindACoach,
    this.hiddenLine,
    this.tripsStartLine,
    this.getChecked,
    this.idCheck,
    this.about,
  });

  /// How to get the "Verified Coach" mark, until the coach has it.
  final GetChecked? getChecked;

  /// The row that opens "Your ID"; null when nothing has to be sent.
  final IdCheckRow? idCheck;

  /// "About you": what the coach wrote about themselves (null when nothing)
  /// and the most characters it takes. Null from a server from before it
  /// existed: the row is then not shown.
  final AboutYou? about;

  /// "You're hidden from Find a coach until …", while the coach has 5 or
  /// more penalty points; null otherwise, and from a server older than slice
  /// 11's piece 10.
  final String? hiddenLine;

  /// How Find a coach uses where the trips start, under that box; null from
  /// an older server.
  final String? tripsStartLine;

  /// The coach's rating, "4.8 (12 reviews)" or "No reviews yet", under
  /// Settings' Reviews row. Null from a server older than slice 11's 6b.
  final String? ratingLine;

  /// Whether students can ask for a custom time on the booking page (spec,
  /// "A custom time, 11 Dec 2026"). On until the coach turns it off.
  final bool customTimes;

  /// Whether Accept asks first when other students asked for the same time.
  /// Null from a backend from before it existed: the row is then not shown.
  final bool? confirmSameTimeAccept;

  /// "Show me in Find a coach". Null from a server from before the switch: the
  /// row is then not shown.
  final bool? inFindACoach;

  /// "Usually replies within 1 hour": how fast the coach answers chat
  /// messages, as students see it. Null until the coach has replied 5 times.
  final String? responseTime;

  /// "2 hours before" to "72 hours before", then "6 pm the night before" to
  /// "10 pm the night before".
  final List<RuleChoice> cancellation;
  final List<RuleChoice> minimumNotice;
  final List<RuleChoice> travel;
  final List<RuleChoice> weatherStep;
  final List<RuleChoice> rescheduleTimes;
  final List<TagChoice> tags;

  /// Nearest first.
  final List<SurchargeTier> surchargeTiers;
  final String? tripsStartFrom;

  /// The saved place the start was picked as, and its address; null for a
  /// start that was only typed.
  final String? tripsStartPlaceId;
  final String? tripsStartAddress;
  final bool surchargeWhenNoTrip;
  final SettingsLines lines;

  /// The cancellation window is a time the night before, not hours.
  bool get nightBefore => cancellation.any((c) => c.selected && c.nightBefore);

  factory CoachSettings.fromJson(Map<String, dynamic> json) {
    final s = jsonMap(json, 'settings');
    final choices = jsonMap(json, 'choices');
    final windowHours = jsonOptInt(s, 'cancellation_window_hours');
    final nightBefore = jsonOptString(s, 'cancellation_night_before');
    final notice = jsonInt(s, 'minimum_notice_hours');
    final travel = jsonInt(s, 'travel_minutes');
    final step = jsonInt(s, 'weather_step_minutes');
    final limit = jsonOptInt(s, 'reschedule_times_limit');
    final tags = jsonStrings(s, 'tags');
    return CoachSettings(
      cancellation: jsonList(choices, 'cancellation', (c) {
        final hours = jsonOptInt(c, 'hours');
        final time = jsonOptString(c, 'night_before');
        return RuleChoice(
          label: jsonString(c, 'label'),
          body: hours != null
              ? {'cancellation_window_hours': hours}
              : {'cancellation_night_before': time},
          selected: hours != null
              ? nightBefore == null && hours == windowHours
              : time == nightBefore,
          nightBefore: hours == null,
        );
      }),
      minimumNotice: jsonList(choices, 'minimum_notice', (c) {
        final hours = jsonInt(c, 'hours');
        return RuleChoice(
          label: jsonString(c, 'label'),
          body: {'minimum_notice_hours': hours},
          selected: hours == notice,
        );
      }),
      travel: jsonList(choices, 'travel', (c) {
        final minutes = jsonInt(c, 'minutes');
        return RuleChoice(
          label: jsonString(c, 'label'),
          body: {'travel_minutes': minutes},
          selected: minutes == travel,
        );
      }),
      weatherStep: jsonList(choices, 'weather_step', (c) {
        final minutes = jsonInt(c, 'minutes');
        return RuleChoice(
          label: jsonString(c, 'label'),
          body: {'weather_step_minutes': minutes},
          selected: minutes == step,
        );
      }),
      rescheduleTimes: jsonList(choices, 'reschedule_times', (c) {
        final times = jsonOptInt(c, 'limit');
        return RuleChoice(
          label: jsonString(c, 'label'),
          body: {'reschedule_times_limit': times},
          selected: times == limit,
        );
      }),
      tags: jsonList(choices, 'tags', (c) {
        final tag = jsonString(c, 'tag');
        return TagChoice(
          tag: tag,
          label: jsonString(c, 'label'),
          selected: tags.contains(tag),
        );
      }),
      surchargeTiers: jsonList(
        s,
        'surcharge_tiers',
        (t) =>
            SurchargeTier(km: jsonInt(t, 'km'), dollars: jsonInt(t, 'dollars')),
      ),
      tripsStartFrom: jsonOptString(s, 'trips_start_from'),
      // Read only when sent, so an answer from before they existed loads.
      tripsStartPlaceId: s.containsKey('trips_start_place_id')
          ? jsonOptString(s, 'trips_start_place_id')
          : null,
      tripsStartAddress: s.containsKey('trips_start_address')
          ? jsonOptString(s, 'trips_start_address')
          : null,
      surchargeWhenNoTrip: jsonBool(s, 'surcharge_when_no_trip'),
      // Read only when sent, so an answer from before the switch loads.
      customTimes: s.containsKey('custom_times')
          ? jsonBool(s, 'custom_times')
          : true,
      lines: SettingsLines.fromJson(jsonMap(json, 'lines')),
      responseTime: switch (json['response_time']) {
        final String line => line,
        _ => null,
      },
      ratingLine: switch (json['rating_line']) {
        final String line => line,
        _ => null,
      },
      hiddenLine: switch (json['find_coach']) {
        {'hidden_line': final String line} => line,
        _ => null,
      },
      getChecked: GetChecked.maybe(json),
      idCheck: IdCheckRow.maybe(json),
      tripsStartLine: switch (json['find_coach']) {
        {'trips_start_line': final String line} => line,
        _ => null,
      },
      confirmSameTimeAccept: s.containsKey('confirm_same_time_accept')
          ? jsonBool(s, 'confirm_same_time_accept')
          : null,
      inFindACoach: s.containsKey('in_find_a_coach')
          ? jsonBool(s, 'in_find_a_coach')
          : null,
      about: s.containsKey('about')
          ? (text: jsonOptString(s, 'about'), max: jsonInt(json, 'about_max'))
          : null,
    );
  }
}

typedef AboutYou = ({String? text, int max});

/// One value a lesson rule can take.
class RuleChoice {
  const RuleChoice({
    required this.label,
    required this.body,
    required this.selected,
    this.nightBefore = false,
  });

  final String label;

  /// What `PATCH /api/v1/coach/settings` sends to pick it.
  final Map<String, Object?> body;

  /// The value in use.
  final bool selected;

  /// A cancellation window at a time the night before.
  final bool nightBefore;
}

/// The label of the choice in use, or null when none matches.
String? selectedLabel(List<RuleChoice> choices) =>
    choices.where((c) => c.selected).firstOrNull?.label;

/// One of the tags students can filter coaches by.
class TagChoice {
  const TagChoice({
    required this.tag,
    required this.label,
    required this.selected,
  });

  final String tag;
  final String label;
  final bool selected;
}

/// A distance surcharge: [dollars] more for a lesson [km] away.
class SurchargeTier {
  const SurchargeTier({required this.km, required this.dollars});

  final int km;
  final int dollars;

  Map<String, Object?> toBody() => {'km': km, 'dollars': dollars};

  /// "5 km: +S$30".
  String get label => '$km km: +S\$$dollars';
}

/// The sentence the API writes under each setting.
class SettingsLines {
  const SettingsLines({
    required this.cancellation,
    required this.minimumNotice,
    required this.travel,
    required this.weatherStep,
    required this.rescheduleTimes,
    required this.surcharges,
    this.customTimes,
    this.confirmSameTimeAccept,
    this.inFindACoach,
  });

  /// Under "Show me in Find a coach"; null when not sent.
  final String? inFindACoach;

  /// What Accept does when students ask for the same time; null when not
  /// sent.
  final String? confirmSameTimeAccept;

  final String cancellation;
  final String minimumNotice;
  final String travel;
  final String weatherStep;
  final String rescheduleTimes;
  final String surcharges;

  /// Under the custom times switch; null from a server from before it.
  final String? customTimes;

  factory SettingsLines.fromJson(Map<String, dynamic> json) => SettingsLines(
    cancellation: jsonString(json, 'cancellation'),
    minimumNotice: jsonString(json, 'minimum_notice'),
    travel: jsonString(json, 'travel'),
    weatherStep: jsonString(json, 'weather_step'),
    rescheduleTimes: jsonString(json, 'reschedule_times'),
    surcharges: jsonString(json, 'surcharges'),
    customTimes: json.containsKey('custom_times')
        ? jsonString(json, 'custom_times')
        : null,
    // Read only when sent, so an answer from before it existed loads.
    confirmSameTimeAccept: json.containsKey('confirm_same_time_accept')
        ? jsonOptString(json, 'confirm_same_time_accept')
        : null,
    inFindACoach: json.containsKey('in_find_a_coach')
        ? jsonOptString(json, 'in_find_a_coach')
        : null,
  );
}
