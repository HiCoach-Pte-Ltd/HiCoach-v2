import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/models/lesson_card.dart';

import '../../support/parse_example.dart';
import '../../support/pump.dart';

Map<String, dynamic> base([Map<String, dynamic> overrides = const {}]) => {
  'id': 'a1',
  'starts_at': '2026-12-12T09:00:00+08:00',
  'ends_at': '2026-12-12T10:00:00+08:00',
  'learner_name': 'Marcus Tan',
  'payer_name': null,
  'location_name': 'Farrer Park Tennis Centre',
  'private_note': null,
  'status': 'confirmed',
  'late_cancellation': false,
  'series': null,
  'reschedule': null,
  ...overrides,
};

void main() {
  test('every example file parses', () {
    for (final name in [
      'coach_home',
      'coach_schedule',
      'coach_requests',
      'coach_lessons',
      'coach_reschedule_options',
      'coach_series_change_options',
    ]) {
      expect(
        () => parseExample(name, readExample(name)),
        returnsNormally,
        reason: name,
      );
      expect(parseExample(name, readExample(name)), isNotEmpty, reason: name);
    }
  });

  test('every example status, series and reschedule is understood', () {
    final all = [
      for (final n in [
        'coach_home',
        'coach_schedule',
        'coach_requests',
        'coach_lessons',
      ])
        ...parseExample(n, readExample(n)),
    ];
    expect(all.any((l) => l.reschedule != null), isTrue);
    expect(all.any((l) => l.series?.startsOn != null), isTrue);
    expect(all.any((l) => l.status == LessonStatus.waitingForCoach), isTrue);
  });

  test('parses every field of a series lesson', () {
    final l = chloe;
    expect(l.id, 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885');
    expect(l.startsAt, DateTime.utc(2026, 12, 12, 3, 0));
    expect(l.endsAt, DateTime.utc(2026, 12, 12, 4, 0));
    expect(l.duration, const Duration(hours: 1));
    expect(l.learnerName, 'Chloe');
    expect(l.payerName, 'Lisa Moh');
    expect(l.locationName, 'Condo court, East Coast');
    expect(l.privateNote, contains('Unit #12-04'));
    expect(l.status, LessonStatus.confirmed);
    expect(l.lateCancellation, isFalse);
    expect(l.series!.weekday, 6);
    expect(l.series!.startsOn, isNull);
    expect(l.reschedule, isNull);
  });

  test('whoLabel names the payer only when they differ', () {
    expect(chloe.whoLabel, 'Chloe (Lisa Moh)');
    expect(LessonCard.fromJson(base()).whoLabel, 'Marcus Tan');
  });

  test("a child's age is read when sent, and joins the name", () {
    final child = LessonCard.fromJson(
      base({'learner_name': 'Chloe', 'learner_age': '9 this year'}),
    );
    expect(child.learnerAge, '9 this year');
    expect(child.learnerLabel, 'Chloe, 9 this year');
    // An adult, a child with no birth year, and a response from before it.
    final adult = LessonCard.fromJson(base({'learner_age': null}));
    expect(adult.learnerAge, isNull);
    expect(adult.learnerLabel, 'Marcus Tan');
    expect(LessonCard.fromJson(base()).learnerAge, isNull);
    expect(
      () => LessonCard.fromJson(base({'learner_age': 9})),
      throwsFormatException,
    );
    // The sample week's Chloe was born in 2017.
    final home = parseExample('coach_home', readExample('coach_home'));
    expect(
      home.where((l) => l.learnerName == 'Chloe').map((l) => l.learnerAge),
      everyElement('9 this year'),
    );
  });

  test('null location, note, payer and series stay null', () {
    final l = LessonCard.fromJson(base({'location_name': null}));
    expect(l.locationName, isNull);
    expect(l.privateNote, isNull);
    expect(l.payerName, isNull);
    expect(l.series, isNull);
  });

  test('series request carries starts_on; reschedule carries both times', () {
    final l = LessonCard.fromJson(
      base({
        'status': 'waiting_for_coach',
        'series': {'weekday': 3, 'starts_on': '2026-12-16'},
        'reschedule': {
          'new_starts_at': '2026-12-13T07:00:00+08:00',
          'new_ends_at': '2026-12-13T08:00:00+08:00',
        },
      }),
    );
    expect(l.series!.weekday, 3);
    expect(l.series!.startsOn, '2026-12-16');
    expect(l.reschedule!.newStartsAt, DateTime.utc(2026, 12, 12, 23, 0));
    expect(l.reschedule!.newEndsAt, DateTime.utc(2026, 12, 13, 0, 0));
    expect(l.reschedule!.byCoach, isFalse);
  });

  test('a reschedule says whether the coach sent it', () {
    LessonReschedule by(String who) => LessonReschedule.fromJson({
      'new_starts_at': '2026-12-13T07:00:00+08:00',
      'new_ends_at': '2026-12-13T08:00:00+08:00',
      'requested_by': who,
    });
    expect(by('coach').byCoach, isTrue);
    expect(by('student').byCoach, isFalse);
  });

  test('all six statuses parse', () {
    const wire = {
      'waiting_for_coach': LessonStatus.waitingForCoach,
      'waiting_for_student': LessonStatus.waitingForStudent,
      'confirmed': LessonStatus.confirmed,
      'completed': LessonStatus.completed,
      'cancelled': LessonStatus.cancelled,
      'declined': LessonStatus.declined,
    };
    wire.forEach((s, expected) {
      expect(LessonCard.fromJson(base({'status': s})).status, expected);
    });
  });

  test('an unknown status is a parse error, not a default', () {
    expect(
      () => LessonCard.fromJson(base({'status': 'on_hold'})),
      throwsFormatException,
    );
  });

  test('missing or wrongly typed fields are parse errors', () {
    expect(
      () => LessonCard.fromJson(base()..remove('status')),
      throwsFormatException,
    );
    expect(
      () => LessonCard.fromJson(base()..remove('id')),
      throwsFormatException,
    );
    expect(
      () => LessonCard.fromJson(base({'starts_at': 'soon'})),
      throwsFormatException,
    );
    expect(
      () => LessonCard.fromJson(base({'late_cancellation': 'no'})),
      throwsFormatException,
    );
    expect(
      () => LessonCard.fromJson(
        base({
          'series': {'weekday': 9},
        }),
      ),
      throwsFormatException,
    );
    expect(
      () => LessonCard.fromJson(
        base({
          'series': {'weekday': 0},
        }),
      ),
      throwsFormatException,
    );
  });
}
