import '../../core/models/json_fields.dart';

/// The price sheet before anything changes (`GET
/// /api/v1/coach/sports/:id/price_change`): what a new rate would do to the
/// coach's recurring classes for the sport.
class PricePreview {
  const PricePreview({
    required this.sportName,
    required this.hourlyRateCents,
    required this.rateLabel,
    required this.previousRateLabel,
    required this.earliestRiseOn,
    required this.risesFromOn,
    required this.choices,
    required this.series,
    required this.lines,
    this.shown,
  });

  final String sportName;
  final int hourlyRateCents;

  /// "S$90 an hour".
  final String rateLabel;

  /// The rate now, "S$80 an hour".
  final String? previousRateLabel;

  /// The first day a rise can start (midnight UTC for the Singapore date).
  final DateTime earliestRiseOn;

  /// The day a rise starts with the date asked for.
  final DateTime risesFromOn;

  /// `new_bookings`, `all_series` and `some_series`, with their labels.
  final List<PriceChoice> choices;

  /// The coach's running recurring classes for the sport.
  final List<PriceSeries> series;

  /// What the change does, for the sheet.
  final List<String> lines;

  /// The list as it stands, to send back with the change ([shownChanged]). Null
  /// from an older server.
  final String? shown;

  factory PricePreview.fromJson(Map<String, dynamic> json) => PricePreview(
    sportName: jsonString(jsonMap(json, 'sport'), 'name'),
    hourlyRateCents: jsonInt(json, 'hourly_rate_cents'),
    rateLabel: jsonString(json, 'rate_label'),
    previousRateLabel: jsonOptString(json, 'previous_rate_label'),
    earliestRiseOn: jsonDate(json, 'earliest_rise_on'),
    risesFromOn: jsonDate(json, 'rises_from_on'),
    choices: jsonList(
      json,
      'choices',
      (c) =>
          PriceChoice(key: jsonString(c, 'key'), label: jsonString(c, 'label')),
    ),
    series: jsonList(json, 'series', PriceSeries.fromJson),
    lines: jsonStrings(json, 'lines'),
    shown: json['shown'] as String?,
  );
}

/// Which recurring classes a new rate reaches (the API's `applies_to`).
class PriceChoice {
  const PriceChoice({required this.key, required this.label});

  final String key;
  final String label;
}

/// One recurring class and what the new rate does to it.
class PriceSeries {
  const PriceSeries({
    required this.id,
    required this.student,
    required this.when,
    required this.rateLabel,
    required this.change,
    required this.line,
    required this.plannedLine,
  });

  final String id;
  final String student;

  /// "Mondays at 7:00 pm".
  final String when;

  /// The class's own rate now.
  final String rateLabel;

  /// `rise`, `drop` or `same`.
  final String change;

  /// "Goes up to S$90 an hour from Sun 27 Dec."
  final String line;

  /// The rise already planned for it, which this change replaces.
  final String? plannedLine;

  bool get rises => change == 'rise';

  /// The new rate does nothing to it: it has that rate, and no other to come.
  bool get stays => change == 'same' && plannedLine == null;

  factory PriceSeries.fromJson(Map<String, dynamic> json) => PriceSeries(
    id: jsonString(json, 'id'),
    student: jsonString(json, 'student'),
    when: jsonString(json, 'when'),
    rateLabel: jsonString(json, 'rate_label'),
    change: jsonString(json, 'change'),
    line: jsonString(json, 'line'),
    plannedLine: jsonOptString(json, 'planned_line'),
  );
}

/// A rise students have been told about that hasn't started (`GET
/// /api/v1/coach/price_changes`).
class PlannedRise {
  const PlannedRise({
    required this.id,
    required this.sport,
    required this.line,
    required this.series,
  });

  final String id;
  final String sport;

  /// "A rise to S$90 an hour starts on Sun 27 Dec."
  final String line;

  /// "Ravi, Mondays at 7:00 pm", one for each class it reaches.
  final List<String> series;

  factory PlannedRise.fromJson(Map<String, dynamic> json) => PlannedRise(
    id: jsonString(json, 'id'),
    sport: jsonString(json, 'sport'),
    line: jsonString(json, 'line'),
    series: jsonList(
      json,
      'series',
      (s) => '${jsonString(s, 'student')}, ${jsonString(s, 'when')}',
    ),
  );

  static List<PlannedRise> listFromJson(Map<String, dynamic> json) =>
      jsonList(json, 'price_changes', PlannedRise.fromJson);
}
