import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import 'earnings_models.dart';

/// The answer of `GET /api/v1/coach/travel` (docs/api/README.md), parsed
/// strictly. The server works out every figure and writes every line shown.
class Travel {
  const Travel({
    required this.hourly,
    required this.distance,
    required this.note,
    required this.credit,
  });

  /// Null when no trip can be measured; [note] then says why.
  final HourlyEarnings? hourly;
  final TravelDistance? distance;

  /// Which lessons are left out, and why; null when none is.
  final String? note;

  /// Where the distances come from. Google asks for its name beside them.
  final String credit;

  factory Travel.fromJson(Map<String, dynamic> json) {
    try {
      if (!json.containsKey('hourly') || !json.containsKey('distance')) {
        throw const FormatException('coach_travel: a part is missing');
      }
      return Travel(
        hourly: switch (json['hourly'] as Map<String, dynamic>?) {
          null => null,
          final h => HourlyEarnings(
            withTravel: h['with_travel']! as String,
            teaching: h['teaching']! as String,
            students: _rows(h['students'], 'cents'),
            places: _rows(h['places'], 'cents'),
          ),
        },
        distance: switch (json['distance'] as Map<String, dynamic>?) {
          null => null,
          final d => TravelDistance(
            line: d['line']! as String,
            to: d['to']! as String,
            rows: _rows(d['rows'], 'metres'),
          ),
        },
        note: json['note'] as String?,
        credit: json['credit']! as String,
      );
    } on TypeError catch (e) {
      throw FormatException('coach_travel: $e');
    }
  }

  static List<StudentRow> _rows(Object? json, String size) => [
    for (final r in (json! as List).cast<Map<String, dynamic>>())
      StudentRow.of(r, size),
  ];
}

/// What an hour earns when the time to get to the lesson counts too.
class HourlyEarnings {
  const HourlyEarnings({
    required this.withTravel,
    required this.teaching,
    required this.students,
    required this.places,
  });

  /// "S$58", and "S$76" for the teaching alone.
  final String withTravel;
  final String teaching;

  /// The best hour first.
  final List<StudentRow> students;
  final List<StudentRow> places;
}

/// "115 km", "to 18 lessons this month", and the farthest students.
class TravelDistance {
  const TravelDistance({
    required this.line,
    required this.to,
    required this.rows,
  });

  final String line;
  final String to;
  final List<StudentRow> rows;
}

/// The travel of one period, read apart from the rest of "Earnings": Google
/// Maps is asked each time, which takes longer and can fail.
final travelProvider = FutureProvider.autoDispose.family<Travel, String>(
  retry: (_, _) => null,
  (ref, period) async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/travel', query: {'period': period});
    try {
      return Travel.fromJson(json);
    } on FormatException {
      throw const ApiError(
        'unexpected_response',
        'The server sent something the app does not understand.',
        200,
      );
    }
  },
);
