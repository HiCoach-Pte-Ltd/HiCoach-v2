import 'dart:convert';
import 'dart:io';

import 'package:hi_coach/core/models/lesson_card.dart';
import 'package:hi_coach/features/holiday/holiday_change.dart';
import 'package:hi_coach/features/holiday/holiday_preview.dart';
import 'package:hi_coach/features/home/home_summary.dart';
import 'package:hi_coach/features/lesson/cancellation_preview.dart';
import 'package:hi_coach/features/lesson/lesson_details.dart';
import 'package:hi_coach/features/lesson/reschedule_options.dart';
import 'package:hi_coach/features/lesson/skip_week_sheet.dart';
import 'package:hi_coach/features/lesson/weather_options.dart';

/// Reads `docs/api/examples/NAME.json`. Tests run from `mobile/`; CI checks out
/// the whole repo, so the docs folder is one level up.
Object? readExample(String name) =>
    jsonDecode(File('../docs/api/examples/$name.json').readAsStringSync());

/// Parses an example response with the app's real model classes and returns
/// every lesson card found in it. Throws if anything does not parse.
List<LessonCard> parseExample(String name, Object? json) {
  final body = json! as Map<String, dynamic>;
  switch (name) {
    case 'coach_home':
      return HomeSummary.fromJson(body).lessons;
    case 'coach_lesson':
    case 'coach_lesson_cancelled_late':
      return [LessonDetails.fromJson(body).card];
    case 'coach_reschedule_options':
    case 'coach_series_change_options':
      return [RescheduleOptions.fromJson(body).lesson];
    case 'coach_cancellation_preview':
      CancellationPreview.fromJson(body);
      return const [];
    case 'coach_weather_options':
      return [WeatherOptions.fromJson(body).lesson];
    case 'coach_series_week_skipped':
      SkippedWeek.fromJson(body);
      return const [];
    case 'coach_holiday_preview':
      return [for (final l in HolidayPreview.fromJson(body).lessons) l.card];
    case 'coach_holiday_change_preview':
      final change = HolidayChange.fromJson(body);
      return [
        ...change.back,
        for (final l in change.staying) l.card,
        for (final l in change.cancelled) l.card,
      ];
    case 'coach_schedule':
    case 'coach_lessons':
      return _cards(body['lessons']);
    case 'coach_requests':
      return [
        for (final r in body['requests']! as List)
          LessonCard.fromJson(
            (r as Map<String, dynamic>)['lesson']! as Map<String, dynamic>,
          ),
      ];
  }
  throw ArgumentError('Unknown example: $name');
}

List<LessonCard> _cards(Object? list) => [
  for (final l in list! as List) LessonCard.fromJson(l as Map<String, dynamic>),
];
