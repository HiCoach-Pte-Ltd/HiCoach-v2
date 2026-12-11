import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/lesson_card.dart';
import 'reschedule_options.dart' show sgWire;

/// One time play could have stopped at: its words and what it would do, all
/// written by the backend.
class StopTime {
  const StopTime({
    required this.stoppedAt,
    required this.label,
    required this.playedMinutes,
    required this.unplayedMinutes,
    required this.button,
    required this.lines,
  });

  final DateTime stoppedAt;

  /// "9:20 am".
  final String label;
  final int playedMinutes;
  final int unplayedMinutes;

  /// "Weather stopped play at 9:20 am".
  final String button;

  /// What happens, shown as given.
  final List<String> lines;

  /// The time as the API takes it back: Singapore time with its offset.
  String get stoppedAtWire => sgWire(stoppedAt);

  factory StopTime.fromJson(Map<String, dynamic> json) => StopTime(
    stoppedAt: jsonInstant(json, 'stopped_at'),
    label: jsonString(json, 'label'),
    playedMinutes: jsonInt(json, 'played_minutes'),
    unplayedMinutes: jsonInt(json, 'unplayed_minutes'),
    button: jsonString(json, 'button'),
    lines: jsonStrings(json, 'lines'),
  );
}

/// What the sheet says before the lesson starts, with its one way forward.
class BeforeStart {
  const BeforeStart({required this.line, required this.button});

  /// "The lesson hasn't started. If weather stops it before then, cancel it
  /// for weather."
  final String line;

  /// "Cancel for weather"; null more than 2 hours before the start, when the
  /// lesson can't be cancelled for weather yet (the line says so).
  final String? button;

  factory BeforeStart.fromJson(Map<String, dynamic> json) => BeforeStart(
    line: jsonString(json, 'line'),
    button: jsonOptString(json, 'button'),
  );
}

/// The answer of `GET /api/v1/coach/lessons/:id/weather_options`
/// (docs/api/README.md), parsed strictly. The app lists the times and shows
/// the lines as given; it works out no minutes or credit.
class WeatherOptions {
  const WeatherOptions({
    required this.lesson,
    required this.stepLine,
    required this.beforeStart,
    required this.stopTimes,
  });

  final LessonCard lesson;

  /// "Time played rounds up to the next 15 minutes."
  final String stepLine;

  /// Set (and [stopTimes] empty) before the lesson starts.
  final BeforeStart? beforeStart;
  final List<StopTime> stopTimes;

  factory WeatherOptions.fromJson(Map<String, dynamic> json) {
    final before = jsonOptMap(json, 'before_start');
    return WeatherOptions(
      lesson: LessonCard.fromJson(jsonMap(json, 'lesson')),
      stepLine: jsonString(json, 'step_line'),
      beforeStart: before == null ? null : BeforeStart.fromJson(before),
      stopTimes: jsonList(json, 'stop_times', StopTime.fromJson),
    );
  }
}

/// The times of one lesson. Dropped when the sheet closes. A failure is shown
/// with "Try again", not retried behind the coach's back.
final weatherOptionsProvider = FutureProvider.autoDispose
    .family<WeatherOptions, String>(retry: (_, _) => null, (ref, id) async {
      final json = await ref
          .watch(apiClientProvider)
          .get('/api/v1/coach/lessons/$id/weather_options');
      try {
        return WeatherOptions.fromJson(json);
      } on FormatException {
        throw const ApiError(
          'unexpected_response',
          'The server sent something the app does not understand.',
          200,
        );
      }
    });
