import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/models/json_fields.dart';
import '../schedule/schedule_controller.dart';
import '../schedule/schedule_models.dart';

/// One of the coach's own holidays that hasn't ended, as
/// `GET /api/v1/coach/holidays` lists it. The sentences are the API's.
class CoachHoliday {
  const CoachHoliday({
    required this.id,
    required this.startsOn,
    required this.endsOn,
    required this.dates,
    required this.days,
    required this.onNow,
    required this.when,
    required this.back,
  });

  final String id;

  /// Midnight UTC of the Singapore dates, both days included.
  final DateTime startsOn;
  final DateTime endsOn;

  /// "Thu 24 – Sun 27 Dec".
  final String dates;
  final int days;

  /// True from its first day.
  final bool onNow;

  /// "On now", "Starts tomorrow", "Starts in 12 days".
  final String when;

  /// "You're back Mon 28 Dec."
  final String back;

  /// As Schedule's holidays are, for changing its dates or removing it.
  ScheduleHoliday get asScheduleHoliday =>
      ScheduleHoliday(id: id, startsOn: startsOn, endsOn: endsOn);

  factory CoachHoliday.fromJson(Map<String, dynamic> json) => CoachHoliday(
    id: jsonString(json, 'id'),
    startsOn: jsonDate(json, 'starts_on'),
    endsOn: jsonDate(json, 'ends_on'),
    dates: jsonString(json, 'dates'),
    days: jsonInt(json, 'days'),
    onNow: jsonBool(json, 'on_now'),
    when: jsonString(json, 'when'),
    back: jsonString(json, 'back'),
  );

  static List<CoachHoliday> listFromJson(Map<String, dynamic> json) =>
      jsonList(json, 'holidays', CoachHoliday.fromJson);
}

/// The coach's own holidays that haven't ended, soonest first.
final coachHolidaysProvider = FutureProvider.autoDispose<List<CoachHoliday>>(
  // A failed load shows "Try again" at once, as on the other screens.
  retry: (_, _) => null,
  (ref) async {
    final json = await ref
        .read(apiClientProvider)
        .get('/api/v1/coach/holidays');
    return CoachHoliday.listFromJson(json);
  },
);

/// Whether [day] is in one of the coach's holidays other than [exceptId]: the
/// ones listed under "Your holidays", and those Schedule shows. A holiday
/// neither has read yet is refused by the API's `holiday_overlaps`.
bool holidayTaken(Ref ref, DateTime day, {String? exceptId}) {
  final holidays = <({String? id, DateTime from, DateTime to})>[
    for (final h in ref.read(coachHolidaysProvider).value ?? const [])
      (id: h.id, from: h.startsOn, to: h.endsOn),
    for (final h in ref.read(scheduleProvider).value?.holidays ?? const [])
      (id: h.id, from: h.startsOn, to: h.endsOn),
  ];
  return holidays.any(
    (h) =>
        (exceptId == null || h.id != exceptId) &&
        !day.isBefore(h.from) &&
        !day.isAfter(h.to),
  );
}
