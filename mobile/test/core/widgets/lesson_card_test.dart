import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/models/lesson_card.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/students/students_screen_test.dart' show loadAppFonts;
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
    expect(find.text('1 h'), findsOneWidget);
    expect(find.text('Chloe (Lisa Moh)'), findsOneWidget);
    expect(find.text('Condo court, East Coast'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.text('Every Sat'), findsOneWidget);
  });

  testWidgets('a long private note stops after three lines; read out whole', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final note = ('Works on the backhand and the second serve. ' * 7).trim();
    await t.pumpWidget(
      wrap(
        Center(
          child: SizedBox(
            width: 350,
            child: HcLessonCard(lesson: lesson({'private_note': note})),
          ),
        ),
      ),
    );
    final drawn = t.renderObject<RenderParagraph>(find.text(note));
    expect(drawn.didExceedMaxLines, isTrue);
    expect(drawn.size.height, lessThan(3 * 24));
    expect(find.bySemanticsLabel('Private note: $note'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('two new students are told apart by the title typed', (t) async {
    final mei = lesson({
      'learner_name': 'New student',
      'new_student_title': "Mei's first lesson",
    });
    await t.pumpWidget(wrap(HcLessonCard(lesson: mei)));
    expect(find.text("New student · Mei's first lesson"), findsOneWidget);
  });

  testWidgets('the next lesson says Next, and Now once it has started', (
    t,
  ) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: chloe, next: true)));
    expect(find.text('Next'), findsOneWidget);
    await t.pumpWidget(
      wrap(HcLessonCard(lesson: chloe, next: true, underWay: true)),
    );
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Next'), findsNothing);
  });

  testWidgets('a booked lesson with no place says so; one that is over or '
      'waits for an answer does not', (t) async {
    for (final (status, said) in [
      ('confirmed', findsOneWidget),
      ('completed', findsNothing),
      ('waiting_for_coach', findsNothing),
    ]) {
      final card = lesson({'location_name': null, 'status': status});
      await t.pumpWidget(wrap(HcLessonCard(lesson: card)));
      expect(find.text('No place yet'), said, reason: status);
    }
  });

  testWidgets('the court or meeting point is on the card', (t) async {
    final court = lesson({'place_line': 'Farrer Park Tennis Centre · Court 3'});
    await t.pumpWidget(wrap(HcLessonCard(lesson: court)));
    expect(find.text('Farrer Park Tennis Centre · Court 3'), findsOneWidget);
  });

  // Coach screens audit, finding 25: Emerald words read as a link.
  testWidgets('the series mark is grey', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: chloe)));
    const grey = HiCoachColors.brand;
    expect(t.widget<Text>(find.text('Every Sat')).style!.color, grey.grey);
    expect(
      t.widget<Icon>(find.byIcon(Symbols.repeat_rounded)).color,
      grey.grey,
    );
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
    expect(
      find.text('Your previous note: Bring the ball machine'),
      findsOneWidget,
    );
    expect(find.byIcon(Symbols.history_rounded), findsOneWidget);
    expect(find.byIcon(Symbols.lock_rounded), findsNothing);
  });

  testWidgets(
    'a card missing names who to remind: the payer, else the learner',
    (t) async {
      await t.pumpWidget(
        wrap(HcLessonCard(lesson: lesson({'card_missing': true}))),
      );
      expect(
        find.text('Card missing. Remind Marcus Tan to add one.'),
        findsOneWidget,
      );
      expect(find.byIcon(Symbols.credit_card_off_rounded), findsOneWidget);

      await t.pumpWidget(
        wrap(
          HcLessonCard(
            lesson: lesson({'card_missing': true, 'payer_name': 'Lisa Moh'}),
          ),
        ),
      );
      expect(
        find.text('Card missing. Remind Lisa Moh to add one.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a backend without card_missing shows no card line', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: lesson({}))));
    expect(find.byKey(const ValueKey('card-missing')), findsNothing);
  });

  testWidgets('no note and a one-off show no extras', (t) async {
    await t.pumpWidget(
      wrap(HcLessonCard(lesson: lesson({'private_note': null}))),
    );
    expect(find.byIcon(Symbols.lock_rounded), findsNothing);
    expect(find.textContaining('Every'), findsNothing);
  });

  testWidgets('a card-paid lesson shows what it earns', (t) async {
    const line = 'You earn S\$76.28';
    final paid = lesson({
      'money': {'line': line, 'card_cents': 8000, 'coach_receives_cents': 7628},
    });
    expect(paid.money!.cardCents, 8000);
    expect(paid.money!.coachReceivesCents, 7628);
    await t.pumpWidget(wrap(HcLessonCard(lesson: paid)));
    expect(find.text(line), findsOneWidget);
    expect(find.byIcon(Symbols.credit_card_rounded), findsOneWidget);
  });

  testWidgets('no money line when the API sends none', (t) async {
    // Sent as null, and not sent at all (an answer from before it existed).
    for (final card in [
      lesson({'money': null}),
      lesson({}),
    ]) {
      expect(card.money, isNull);
      await t.pumpWidget(wrap(HcLessonCard(lesson: card)));
      expect(find.byIcon(Symbols.account_balance_wallet_rounded), findsNothing);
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

  // A lesson of a 10-hour package, [done] hours in once it is taught.
  Map<String, dynamic> credit(
    String line,
    int done, {
    String? wallet = r'S$92.15 to your wallet',
    bool offer = false,
    String? unlock,
  }) => {
    'line': line,
    'done_minutes': done * 60,
    'total_minutes': 600,
    'wallet_cents': 9215,
    'wallet_line': wallet,
    'offer_line': offer ? 'A good time to offer Marcus the next package' : null,
    'unlock_line': unlock,
    'offer': offer ? {'learner_id': 'l1', 'payer_id': 'p1'} : null,
  };

  LinearProgressIndicator bar(WidgetTester t) => t.widget(
    find.descendant(
      of: find.byKey(const ValueKey('package-bar')),
      matching: find.byType(LinearProgressIndicator),
    ),
  );

  testWidgets('a lesson of a package shows how far the package is', (t) async {
    final card = lesson({
      'money': null,
      'credit': credit('After this lesson: 3 of 10 hours done', 3),
    });
    expect(card.credit!.fraction, 0.3);
    expect(card.credit!.finishes, isFalse);
    var opened = 0;
    await t.pumpWidget(
      wrap(HcLessonCard(lesson: card, onOfferPackage: () => opened++)),
    );
    expect(bar(t).value, 0.3);
    expect(find.text('After this lesson: 3 of 10 hours done'), findsOneWidget);
    expect(find.text(r'S$92.15 to your wallet'), findsOneWidget);
    // It isn't time to offer the next one yet.
    expect(find.byKey(const ValueKey('offer-package')), findsNothing);
    expect(find.textContaining('A good time'), findsNothing);
    expect(opened, 0);
  });

  testWidgets('near the end the card offers the next package', (t) async {
    final card = lesson({
      'credit': credit('2 hours left after this lesson', 8, offer: true),
    });
    var opened = 0;
    var offered = 0;
    await t.pumpWidget(
      wrap(
        HcLessonCard(
          lesson: card,
          onTap: () => opened++,
          onOfferPackage: () => offered++,
        ),
      ),
    );
    expect(bar(t).value, 0.8);
    expect(
      find.text('A good time to offer Marcus the next package'),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('offer-package')));
    await t.pump();
    // The button sends a package; it doesn't open the lesson.
    expect([offered, opened], [1, 0]);
    expect(card.credit!.offer!.learnerId, 'l1');
    expect(card.credit!.offer!.payerId, 'p1');

    // A screen with nowhere to send from shows the line without the button.
    await t.pumpWidget(wrap(HcLessonCard(lesson: card)));
    expect(find.textContaining('A good time'), findsOneWidget);
    expect(find.byKey(const ValueKey('offer-package')), findsNothing);
  });

  testWidgets('the last lesson of a package is a finish line', (t) async {
    final card = lesson({
      'credit': credit(
        "Last lesson of Marcus's 10-hour package",
        10,
        wallet: 'Paid upfront',
        offer: true,
        unlock: 'Finishing this package unlocks Paid upfront',
      ),
    });
    expect(card.credit!.finishes, isTrue);
    await t.pumpWidget(wrap(HcLessonCard(lesson: card, onOfferPackage: () {})));
    expect(bar(t).value, 1);
    expect(find.byIcon(Symbols.flag_rounded), findsOneWidget);
    expect(
      find.text("Last lesson of Marcus's 10-hour package"),
      findsOneWidget,
    );
    expect(find.text('Paid upfront'), findsOneWidget);
    expect(
      find.text('Finishing this package unlocks Paid upfront'),
      findsOneWidget,
    );
    expect(find.text('Send a package link'), findsOneWidget);
  });

  testWidgets('a lesson credit pays for in part says both parts', (t) async {
    const part = 'Paid with 30 min of credit, then by card';
    final card = lesson({
      'credit': {
        ...credit('After this lesson: 3 of 10 hours done', 3),
        'part_line': part,
      },
    });
    await t.pumpWidget(wrap(HcLessonCard(lesson: card)));
    expect(find.text(part), findsOneWidget);
    expect(find.text('After this lesson: 3 of 10 hours done'), findsOneWidget);
  });

  testWidgets('credit that came from no package has a line and no bar', (
    t,
  ) async {
    final card = lesson({
      'credit': {
        'line': 'Paid with 1 h of credit',
        'done_minutes': null,
        'total_minutes': null,
        'wallet_cents': 0,
        'wallet_line': null,
        'offer_line': null,
        'unlock_line': null,
        'offer': null,
      },
    });
    expect(card.credit!.fraction, isNull);
    expect(card.credit!.finishes, isFalse);
    await t.pumpWidget(wrap(HcLessonCard(lesson: card)));
    expect(find.text('Paid with 1 h of credit'), findsOneWidget);
    expect(find.byKey(const ValueKey('package-bar')), findsNothing);
    expect(find.byIcon(Symbols.account_balance_wallet_rounded), findsNothing);
  });

  testWidgets('no package lines when the API sends none', (t) async {
    for (final card in [
      lesson({'credit': null}),
      lesson({}),
    ]) {
      expect(card.credit, isNull);
      await t.pumpWidget(wrap(HcLessonCard(lesson: card)));
      expect(find.byKey(const ValueKey('package-bar')), findsNothing);
      expect(find.byIcon(Symbols.confirmation_number_rounded), findsNothing);
    }
  });

  test('credit in a shape the app does not know is refused', () {
    expect(
      () => lesson({
        'credit': {...credit('x', 3), 'done_minutes': '180'},
      }),
      throwsFormatException,
    );
    expect(
      () => lesson({
        'credit': {
          ...credit('x', 3, offer: true),
          'offer': {'learner_id': 'l1'},
        },
      }),
      throwsFormatException,
    );
    expect(() => lesson({'credit': '3 hours'}), throwsFormatException);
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
    expect(find.text('1 h 30 min'), findsOneWidget);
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
    // The card as a screen reader meets it: the node that reads its name.
    bool isButton() => t
        .getSemantics(find.bySemanticsLabel(RegExp('Chloe \\(Lisa Moh\\)')))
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

  /// How the card's time block is drawn.
  BoxDecoration blockBox(WidgetTester t) =>
      t
              .widget<DecoratedBox>(
                find
                    .descendant(
                      of: find.byKey(const ValueKey('lesson-time-block')),
                      matching: find.byType(DecoratedBox),
                    )
                    .first,
              )
              .decoration
          as BoxDecoration;

  Color blockOf(WidgetTester t) => blockBox(t).color!;

  // Coach screens audit, finding 12: the block grew with its hour, so the
  // names down a day started at different places.
  testWidgets('the time block is as wide at 9:00 am as at 10:00 pm', (t) async {
    await t.runAsync(loadAppFonts);
    final widths = <double>{};
    for (final (start, end) in [
      ('09:00', '10:00'),
      ('10:00', '11:30'),
      ('22:00', '23:00'),
    ]) {
      await t.pumpWidget(
        wrap(
          HcLessonCard(
            lesson: lesson({
              'starts_at': '2026-12-12T$start:00+08:00',
              'ends_at': '2026-12-12T$end:00+08:00',
            }),
          ),
        ),
      );
      widths.add(
        t.getSize(find.byKey(const ValueKey('lesson-time-block'))).width,
      );
    }
    expect(widths, hasLength(1));
  });

  testWidgets('a grey block has a line of its own, a green one none', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(HcLessonCard(lesson: lesson({'status': 'cancelled'}))),
    );
    expect(
      (blockBox(t).border! as Border).right.color,
      HiCoachColors.brand.line,
    );
    await t.pumpWidget(wrap(HcLessonCard(lesson: lesson({}))));
    expect((blockBox(t).border! as Border).right, BorderSide.none);
  });

  testWidgets('the next lesson has a solid Emerald 500 time block', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: lesson({}), next: true)));
    expect(blockOf(t), HiCoachColors.brand.emerald500);
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('a confirmed lesson has an Emerald 50 time block', (t) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: lesson({}))));
    expect(blockOf(t), HiCoachColors.brand.emerald50);
    expect(find.text('Next'), findsNothing);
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

  testWidgets(
    'a lesson weather stopped says so, even where Confirmed is quiet',
    (t) async {
      await t.pumpWidget(
        wrap(
          HcLessonCard(
            lesson: lesson({'weather_stopped': true}),
            quietWhenConfirmed: true,
          ),
        ),
      );
      expect(find.text('Stopped by weather'), findsOneWidget);
      expect(find.text('Confirmed'), findsNothing);
      expect(blockOf(t), HiCoachColors.brand.paper2);
    },
  );
}
