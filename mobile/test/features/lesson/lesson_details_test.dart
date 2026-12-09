import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/lesson/lesson_details.dart';

import '../../support/parse_example.dart';
import 'lesson_support.dart';

Map<String, dynamic> lesson([String name = 'coach_lesson']) => example(name);

void main() {
  test('both lesson examples parse', () {
    parseExample('coach_lesson', readExample('coach_lesson'));
    parseExample(
      'coach_lesson_cancelled_late',
      readExample('coach_lesson_cancelled_late'),
    );
  });

  test("Chloe's lesson: every field the example carries", () {
    final d = LessonDetails.fromJson(lesson());
    expect(d.card.learnerName, 'Chloe');
    expect(d.title, "Chloe's backhand");
    expect(d.sportName, 'Tennis');
    expect(d.courtBooker, CourtBooker.student);
    expect(d.payment?.creditMinutes, 60);
    expect(d.payment?.cardCents, 0);
    expect(d.paymentLine, "1 h of credit reserved from Lisa's package");
    expect(d.payment?.note, isNull);
    expect(d.payment?.creditLeft, isNull);
    expect(d.payment?.sub, isNull);
    expect(d.notes.private, contains('Unit #12-04'));
    expect(d.notes.forStudent, 'Two-handed backhand today. Bring water.');
    expect(d.notes.fromStudent, contains('school team trials'));
    expect([d.notes.privateFrom, d.notes.forStudentFrom], [null, null]);
    expect(d.originalStartsAt, isNull);
    final s = d.series!;
    expect(s.id, '73bbbad9-ee0c-5fc0-8bf6-5445dcae3090');
    expect(s.weekday, 6);
    expect(s.startTime, '11:00');
    expect(s.repeatsLine, contains('repeats every Sat at 11:00 am'));
    expect(s.untilChoices, hasLength(26));
    expect(s.untilChoices.first.date, DateTime.utc(2026, 12, 19));
    expect(s.untilChoices.first.label, 'Sat 19 Dec');
    expect(s.untilChoices.first.caption, startsWith('After it, Chloe'));
    expect(s.skipChoices, hasLength(12));
    expect(s.skipChoices.first.date, DateTime.utc(2026, 12, 12));
    expect(s.skipChoices.first.label, 'Sat 12 Dec');
    expect(d.reschedule, isNull);
    expect(d.cancellation, isNull);
    expect(d.weather, isNull);
    expect(d.actions, [
      LessonAction.reschedule,
      LessonAction.message,
      LessonAction.reportWeather,
      LessonAction.cancel,
      LessonAction.skipWeek,
      LessonAction.studentHoliday,
    ]);
    expect(d.learner, (
      id: '7b2da536-c80b-5001-84a6-4629d8a85abd',
      name: 'Chloe',
    ));
  });

  test("James Wong's late cancellation: cancellation and waiver", () {
    final d = LessonDetails.fromJson(lesson('coach_lesson_cancelled_late'));
    expect(d.courtBooker, isNull);
    expect(d.series, isNull);
    final c = d.cancellation!;
    expect(c.reason, 'student');
    expect(c.cancelledAt, DateTime.utc(2026, 12, 12, 0, 30));
    expect(c.cancelledBy, 'student');
    expect(c.insideWindow, isTrue);
    expect(c.windowHours, 24);
    expect(c.chargedLine, "S\$80 charged to James's card");
    expect(c.waivedMinutes, isNull);
    expect(c.waivedAt, isNull);
    expect(c.waivedLine, isNull);
    final w = c.waiver!;
    expect(w.maxMinutes, 60);
    expect(w.ofLine, 'of 1 h');
    expect(w.currentMinutes, isNull);
    expect(w.options, hasLength(12));
    expect(w.options.first.minutes, 5);
    expect(w.options.first.label, '5 min');
    expect(w.options.first.button, 'Give back 5 min');
    expect(w.options.first.lines, hasLength(2));
    expect(w.options.last.button, 'Waive late cancellation');
    expect(d.actions, [LessonAction.waive]);
  });

  test('a waiver already given: button null for the amount given', () {
    final j = lesson('coach_lesson_cancelled_late');
    final c = j['cancellation'] as Map<String, dynamic>;
    c['waived_minutes'] = 35;
    c['waived_at'] = '2026-12-12T09:00:00+08:00';
    c['waived_line'] = 'Waived Sat 12 Dec: James gets 35 min of credit back.';
    final w = c['waiver'] as Map<String, dynamic>;
    w['current_minutes'] = 35;
    for (final o in w['options'] as List) {
      final m = o as Map<String, dynamic>;
      m['button'] = m['minutes'] == 35 ? null : 'Change to ${m['label']}';
    }
    final d = LessonDetails.fromJson(j);
    expect(d.cancellation!.waivedMinutes, 35);
    expect(d.cancellation!.waivedLine, startsWith('Waived Sat 12 Dec'));
    expect(d.cancellation!.waiver!.currentMinutes, 35);
    expect(
      d.cancellation!.waiver!.options.firstWhere((o) => o.minutes == 35).button,
      isNull,
    );
    expect(d.cancellation!.waiver!.options.first.button, 'Change to 5 min');
  });

  test('weather: line, waiver fields and an absent waiver', () {
    final j = lesson();
    j['weather'] = {
      'stopped_at': '2026-12-12T09:20:00+08:00',
      'played_minutes': 30,
      'unplayed_minutes': 30,
      'line': 'Weather stopped play at 9:20 am: 30 min played.',
      'waived_minutes': null,
      'waived_at': null,
      'waived_line': null,
      'waiver': {
        'max_minutes': 30,
        'of_line': 'of 30 min',
        'current_minutes': null,
        'options': [
          {
            'minutes': 5,
            'label': '5 min',
            'button': 'Give back 5 min',
            'lines': ['Chloe gets 5 min of credit back with you.'],
          },
        ],
      },
    };
    final w = LessonDetails.fromJson(j).weather!;
    expect(w.stoppedAt, DateTime.utc(2026, 12, 12, 1, 20));
    expect(w.playedMinutes, 30);
    expect(w.unplayedMinutes, 30);
    expect(w.line, startsWith('Weather stopped play'));
    expect(w.waiver!.maxMinutes, 30);
    (j['weather'] as Map)['waiver'] = null;
    expect(LessonDetails.fromJson(j).weather!.waiver, isNull);
  });

  test('a reschedule request: every field', () {
    final j = lesson();
    j['reschedule'] = {
      'id': 'r1',
      'requested_by': 'coach',
      'new_starts_at': '2026-12-13T09:00:00+08:00',
      'new_ends_at': '2026-12-13T10:00:00+08:00',
      'scope': 'until',
      'until_on': '2027-01-02',
      'skipped_dates': ['2026-12-26'],
      'status': 'waiting',
      'answered_at': null,
      'lines': ['These weeks: Sat 12 Dec – Sat 2 Jan.', 'Skipped: Sat 26 Dec.'],
    };
    final r = LessonDetails.fromJson(j).reschedule!;
    expect(r.id, 'r1');
    expect(r.requestedBy, RescheduleBy.coach);
    expect(r.newStartsAt, DateTime.utc(2026, 12, 13, 1));
    expect(r.newEndsAt, DateTime.utc(2026, 12, 13, 2));
    expect(r.scope, RescheduleScope.until);
    expect(r.untilOn, DateTime.utc(2027, 1, 2));
    expect(r.skippedDates, [DateTime.utc(2026, 12, 26)]);
    expect(r.status, RescheduleStatus.waiting);
    expect(r.answeredAt, isNull);
    expect(r.lines, hasLength(2));
  });

  test('strict: a missing key or a wrong type is a FormatException', () {
    void expectBad(void Function(Map<String, dynamic> j) change) {
      final j = lesson();
      change(j);
      expect(() => LessonDetails.fromJson(j), throwsFormatException);
    }

    expectBad((j) => j.remove('title'));
    expectBad((j) => j['title'] = 3);
    expectBad((j) => j.remove('weather'));
    expectBad((j) => j.remove('cancellation'));
    expectBad((j) => j.remove('actions'));
    expectBad((j) => j['actions'] = 'cancel');
    expectBad((j) => j['court_booker'] = 'nobody');
    expectBad((j) => (j['notes'] as Map).remove('private'));
    expectBad((j) => (j['payment'] as Map)['credit_minutes'] = '60');
    expectBad((j) => (j['series'] as Map).remove('until_choices'));
    expectBad((j) => (j['series'] as Map).remove('skip_choices'));
    expectBad((j) => (j['series'] as Map).remove('id'));
    expectBad(
      (j) => (j['series'] as Map)['skip_choices'] = [
        {'date': 'x'},
      ],
    );
    expectBad((j) => (j['lesson'] as Map).remove('id'));
    expectBad((j) => j['original_starts_at'] = 'yesterday');
  });

  test('an action code this app does not know is left out', () {
    final j = lesson();
    j['actions'] = ['message', 'teleport'];
    expect(LessonDetails.fromJson(j).actions, [LessonAction.message]);
  });
}
