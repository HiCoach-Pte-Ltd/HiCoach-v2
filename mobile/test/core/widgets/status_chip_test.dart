import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/models/lesson_card.dart';
import 'package:hi_coach/core/widgets/status_chip.dart';

import '../../support/pump.dart';

void main() {
  Map<String, dynamic> j(
    String status, {
    bool late = false,
    bool resched = false,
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
    'series': null,
    'reschedule': resched
        ? {
            'new_starts_at': '2026-12-13T07:00:00+08:00',
            'new_ends_at': '2026-12-13T08:00:00+08:00',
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

  testWidgets('every kind renders its word and an icon', (t) async {
    for (final k in StatusChipKind.values) {
      await t.pumpWidget(wrap(HcStatusChip(kind: k)));
      expect(find.text(k.label), findsOneWidget, reason: k.name);
      expect(find.byIcon(k.icon), findsOneWidget, reason: k.name);
    }
  });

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
