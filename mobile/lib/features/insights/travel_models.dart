import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';
import 'earnings_models.dart';

/// The figures of `POST /api/v1/coach/travel` (docs/api/README.md), parsed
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

/// Whether the coach can ask for their travel now, and the figures once they
/// did: `GET` and `POST /api/v1/coach/travel`.
class TravelAnswer {
  const TravelAnswer({
    required this.ready,
    required this.line,
    required this.figures,
    this.pickStart = false,
  });

  /// The coach can ask now: once a month.
  final bool ready;

  /// "You can do it again from 1 January."
  final String line;

  /// [line] sends the coach to pick where their trips start.
  final bool pickStart;

  /// Null until the coach asks. Never kept, here or on the server.
  final Travel? figures;

  factory TravelAnswer.fromJson(Map<String, dynamic> json) {
    try {
      return TravelAnswer(
        ready: json['ready']! as bool,
        line: json['line']! as String,
        pickStart: json['opens'] == 'trips_start',
        figures: switch (json['figures'] as Map<String, dynamic>?) {
          null => null,
          final f => Travel.fromJson(f),
        },
      );
    } on TypeError catch (e) {
      throw FormatException('coach_travel: $e');
    }
  }
}

const _path = '/api/v1/coach/travel';

TravelAnswer _read(Map<String, dynamic> json) =>
    readAnswer(() => TravelAnswer.fromJson(json));

/// Whether the coach can ask for a period's travel. Google isn't asked.
final travelProvider = FutureProvider.autoDispose.family<TravelAnswer, String>(
  retry: (_, _) => null,
  (ref, period) async => _read(
    await ref.watch(apiClientProvider).get(_path, query: {'period': period}),
  ),
);

/// The travel the coach asked for, by period. It can be asked for once a month
/// and is never saved, so it stays here until the app is closed or someone
/// else signs in.
final travelLooksProvider = NotifierProvider<TravelLooks, TravelLooksState>(
  TravelLooks.new,
);

typedef TravelLooksState = ({
  Map<String, TravelAnswer> answers,

  /// The period being asked for now.
  String? asking,

  /// Why the last try gave nothing.
  String? problem,
});

class TravelLooks extends Notifier<TravelLooksState> {
  @override
  TravelLooksState build() {
    ref.watch(
      sessionControllerProvider.select(
        (session) => session is SignedIn ? session.user.id : null,
      ),
    );
    return (answers: const {}, asking: null, problem: null);
  }

  Future<void> ask(String period) async {
    if (state.asking != null) return;
    final api = ref.read(apiClientProvider);
    final before = state.answers;
    state = (answers: before, asking: period, problem: null);
    var answers = before;
    String? problem;
    try {
      final answer = _read(await api.post(_path, body: {'period': period}));
      answers = {...before, period: answer};
    } on ApiError catch (e) {
      problem = e.message;
    }
    if (!ref.mounted) return;
    state = (answers: answers, asking: null, problem: problem);
    ref.invalidate(travelProvider);
  }
}
