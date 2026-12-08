import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/models/lesson_card.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump.dart';

LessonCard lesson(Map<String, dynamic> o) => LessonCard.fromJson({
  'id': 'x',
  'starts_at': '2026-12-12T09:00:00+08:00',
  'ends_at': '2026-12-12T10:00:00+08:00',
  'learner_name': 'Marcus Tan',
  'payer_name': null,
  'location_name': 'Farrer Park Tennis Centre',
  'private_note': 'Bring the ball machine\nSecond line',
  'status': 'confirmed',
  'late_cancellation': false,
  'series': null,
  'reschedule': null,
  ...o,
});

void main() {
  testWidgets('lesson card shows time, who, place and status', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: chloe)));
    expect(find.text('11:00 am'), findsOneWidget);
    expect(find.text('1 hr'), findsOneWidget);
    expect(find.text('Chloe (Lisa Moh)'), findsOneWidget);
    expect(find.text('Condo court, East Coast'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.text('Every Sat'), findsOneWidget);
  });

  testWidgets('shows only the first line of the private note', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: lesson({}))));
    expect(find.text('Bring the ball machine'), findsOneWidget);
    expect(find.textContaining('Second line'), findsNothing);
  });

  testWidgets("a note from the student's previous lesson says so", (t) async {
    await t.pumpWidget(
      wrap(HcLessonCard(lesson: lesson({'private_note_from': 'Sat 5 Dec'}))),
    );
    expect(find.text('Previous: Bring the ball machine'), findsOneWidget);
    expect(find.byIcon(Icons.history), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsNothing);
  });

  testWidgets('no note, no place and a one-off show no extras', (t) async {
    await t.pumpWidget(
      wrap(
        HcLessonCard(
          lesson: lesson({'private_note': null, 'location_name': null}),
        ),
      ),
    );
    expect(find.byIcon(Icons.lock_outline), findsNothing);
    expect(find.byIcon(Icons.place_outlined), findsNothing);
    expect(find.textContaining('Every'), findsNothing);
  });

  testWidgets('a card-paid lesson shows what it earns', (t) async {
    const line = "S\$80 on Marcus's card · you receive S\$76.28";
    final paid = lesson({
      'money': {'line': line, 'card_cents': 8000, 'coach_receives_cents': 7628},
    });
    expect(paid.money!.cardCents, 8000);
    expect(paid.money!.coachReceivesCents, 7628);
    await t.pumpWidget(wrap(HcLessonCard(lesson: paid)));
    expect(find.text(line), findsOneWidget);
    expect(find.byIcon(Icons.account_balance_wallet_outlined), findsOneWidget);
  });

  testWidgets('no money line when the API sends none', (t) async {
    // Sent as null, and not sent at all (an answer from before it existed).
    for (final card in [
      lesson({'money': null}),
      lesson({}),
    ]) {
      expect(card.money, isNull);
      await t.pumpWidget(wrap(HcLessonCard(lesson: card)));
      expect(find.byIcon(Icons.account_balance_wallet_outlined), findsNothing);
    }
  });

  test('money in a shape the app does not know is refused', () {
    expect(
      () => lesson({
        'money': {'line': 'x', 'card_cents': '8000', 'coach_receives_cents': 1},
      }),
      throwsFormatException,
    );
    expect(() => lesson({'money': 'S\$80'}), throwsFormatException);
  });

  testWidgets('times are Singapore time whatever the stored instant', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        HcLessonCard(
          lesson: lesson({
            'starts_at': '2026-12-12T01:00:00Z',
            'ends_at': '2026-12-12T02:30:00Z',
          }),
        ),
      ),
    );
    expect(find.text('9:00 am'), findsOneWidget);
    expect(find.text('1 hr 30 min'), findsOneWidget);
  });

  testWidgets('a reschedule shows Reschedule requested', (t) async {
    await t.pumpWidget(
      wrap(
        HcLessonCard(
          lesson: lesson({
            'reschedule': {
              'new_starts_at': '2026-12-13T07:00:00+08:00',
              'new_ends_at': '2026-12-13T08:00:00+08:00',
            },
          }),
        ),
      ),
    );
    expect(find.text('Reschedule requested'), findsOneWidget);
    expect(find.text('Confirmed'), findsNothing);
  });

  testWidgets('long names wrap and nothing overflows at 130% text', (t) async {
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          textScaler: TextScaler.linear(1.3),
          size: Size(360, 800),
        ),
        child: wrap(
          HcLessonCard(
            lesson: lesson({
              'learner_name': 'Alexander Tan-Wijaya',
              'payer_name': 'Isabelle Tan-Wijaya',
              'status': 'waiting_for_student',
              'series': {'weekday': 2},
            }),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(
      find.text('Alexander Tan-Wijaya (Isabelle Tan-Wijaya)'),
      findsOneWidget,
    );
  });

  testWidgets('tapping calls onTap; without onTap it is not a button', (
    t,
  ) async {
    var taps = 0;
    await t.pumpWidget(wrap(HcLessonCard(lesson: chloe, onTap: () => taps++)));
    await t.tap(find.text('Chloe (Lisa Moh)'));
    expect(taps, 1);
    bool isButton() => t
        .getSemantics(
          find
              .descendant(
                of: find.byType(HcLessonCard),
                matching: find.byType(Semantics),
              )
              .first,
        )
        .flagsCollection
        .isButton;
    expect(isButton(), isTrue);
    await t.pumpWidget(wrap(HcLessonCard(lesson: chloe)));
    expect(isButton(), isFalse);
  });

  testWidgets('screen readers hear "Private note: ..."', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: lesson({}))));
    expect(
      find.bySemanticsLabel('Private note: Bring the ball machine'),
      findsOneWidget,
    );
  });

  Color blockOf(WidgetTester t) => t
      .widget<Container>(find.byKey(const ValueKey('lesson-time-block')))
      .color!;

  testWidgets('the next lesson has a solid Emerald 500 time block', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: lesson({}), next: true)));
    expect(blockOf(t), HiCoachColors.brand.emerald500);
    expect(find.text('NEXT'), findsOneWidget);
  });

  testWidgets('a confirmed lesson has an Emerald 50 time block', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: lesson({}))));
    expect(blockOf(t), HiCoachColors.brand.emerald50);
    expect(find.text('NEXT'), findsNothing);
  });

  testWidgets('waiting or cancelled lessons have a Paper 2 time block', (
    t,
  ) async {
    for (final status in ['waiting_for_coach', 'cancelled', 'completed']) {
      await t.pumpWidget(
        wrap(HcLessonCard(lesson: lesson({'status': status}))),
      );
      expect(blockOf(t), HiCoachColors.brand.paper2, reason: status);
    }
  });
}
