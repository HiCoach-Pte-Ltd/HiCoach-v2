import 'package:flutter/widgets.dart'
    show BorderRadius, Border, BoxDecoration, DecoratedBox, SizedBox;
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/models/lesson_card.dart';
import 'package:hi_coach/core/widgets/status_chip.dart';

import '../../support/pump.dart';

void main() {
  Map<String, dynamic> j(
    String status, {
    bool late = false,
    bool stopped = false,
    bool resched = false,
    String? reschedBy,
  }) => {
    'id': 'x',
    'starts_at': '2026-12-12T09:00:00+08:00',
    'ends_at': '2026-12-12T10:00:00+08:00',
    'learner_name': 'A',
    'payer_name': null,
    'location_name': null,
    'private_note': null,
    'status': status,
    'late_cancellation': late,
    'weather_stopped': stopped,
    'series': null,
    'reschedule': resched
        ? {
            'new_starts_at': '2026-12-13T07:00:00+08:00',
            'new_ends_at': '2026-12-13T08:00:00+08:00',
            'requested_by': ?reschedBy,
          }
        : null,
  };

  test('labels follow the StatusChip README and the boards', () {
    String label(Map<String, dynamic> m) =>
        StatusChipKind.forLesson(LessonCard.fromJson(m)).label;
    expect(label(j('confirmed')), 'Confirmed');
    expect(label(j('waiting_for_coach')), 'Requested');
    expect(label(j('waiting_for_student')), 'Waiting for confirmation');
    expect(label(j('completed')), 'Completed');
    expect(label(j('cancelled')), 'Cancelled');
    expect(label(j('cancelled', late: true)), 'Cancelled late');
    expect(label(j('declined')), 'Declined');
    expect(label(j('confirmed', resched: true)), 'Reschedule requested');
  });

  test('a cancelled lesson nobody answered in time is Expired', () {
    final json = j('cancelled')..['expired'] = true;
    expect(
      StatusChipKind.forLesson(LessonCard.fromJson(json)).label,
      'Expired',
    );
  });

  test('a lesson weather stopped says so, also once it is completed', () {
    String label(Map<String, dynamic> m) =>
        StatusChipKind.forLesson(LessonCard.fromJson(m)).label;
    expect(label(j('confirmed', stopped: true)), 'Stopped by weather');
    expect(label(j('completed', stopped: true)), 'Stopped by weather');
    expect(label(j('completed')), 'Completed');
  });

  test('a reschedule the student asked for is the one to answer', () {
    StatusChipKind kind(String? by) => StatusChipKind.forLesson(
      LessonCard.fromJson(j('confirmed', resched: true, reschedBy: by)),
    );
    expect(kind('student'), StatusChipKind.rescheduleRequested);
    expect(kind('coach'), StatusChipKind.rescheduleSent);
    // A server that doesn't say who asked: shown as one to answer.
    expect(kind(null), StatusChipKind.rescheduleRequested);
    expect(StatusChipKind.rescheduleSent.label, 'Reschedule requested');
  });

  testWidgets('every kind renders its word and an icon', (t) async {
    for (final k in StatusChipKind.values) {
      await t.pumpWidget(wrap(HcStatusChip(kind: k)));
      expect(find.text(k.label), findsOneWidget, reason: k.name);
      expect(find.byIcon(k.icon), findsOneWidget, reason: k.name);
    }
  });

  testWidgets(
    'chips have a 10px radius and a 1px border in the listed colours',
    (t) async {
      const c = HiCoachColors.brand;
      for (final (kind, border, fill) in [
        (StatusChipKind.confirmed, c.emerald200, c.emerald100),
        // Done: outlined in green, as Cancelled is in red.
        (StatusChipKind.completed, c.emerald700, c.paper),
        (StatusChipKind.stoppedByWeather, c.line, c.paper2),
        (StatusChipKind.cancelled, c.danger, c.paper),
        // Amber: the coach has to answer it.
        (StatusChipKind.requested, c.amber, c.amberSoft),
        (StatusChipKind.rescheduleRequested, c.amber, c.amberSoft),
      ]) {
        await t.pumpWidget(wrap(HcStatusChip(kind: kind)));
        final d =
            t.widget<DecoratedBox>(find.byType(DecoratedBox).first).decoration
                as BoxDecoration;
        expect(d.borderRadius, BorderRadius.circular(10), reason: kind.name);
        expect(d.border, Border.all(color: border), reason: kind.name);
        expect(d.color, fill, reason: kind.name);
      }
    },
  );

  testWidgets('a long label wraps instead of overflowing', (t) async {
    await t.pumpWidget(
      wrap(
        SizedBox(
          width: 90,
          child: HcStatusChip(kind: StatusChipKind.waitingForConfirmation),
        ),
      ),
    );
    expect(t.takeException(), isNull);
  });
}
