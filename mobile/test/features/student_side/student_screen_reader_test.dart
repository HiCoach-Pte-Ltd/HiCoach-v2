import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart' show Size;

import '../../support/focus_ring.dart';
import '../../support/student_screens.dart';
import '../home/large_text_test.dart' show testAt;
import '../students/students_screen_test.dart' show loadAppFonts;

/// The whole page in view, so everything on it is built.
const _tall = Size(390, 5000);

void main() {
  // Student app audit (23 Dec 2026): a scrolling page's loose words were read
  // as one long piece, before the headings and buttons between them.
  for (final (name, route) in studentScreens) {
    testAt('$name reads in order', _tall, 1, (t) async {
      final h = t.ensureSemantics();
      await t.runAsync(loadAppFonts);
      await openStudent(t, studentApp(), route);
      final stops = spoken(t);

      expect(stops.where((s) => s.words.isEmpty), isEmpty);
      expect(stops.where((s) => s.heading), isNotEmpty);
      // A page opened from another starts with the way back.
      final back = stops.indexWhere((s) => s.words == 'Back');
      if (back >= 0) {
        expect(back, lessThan(stops.indexWhere((s) => s.heading)));
      }
      // Nothing is read twice in a row.
      for (var i = 1; i < stops.length; i++) {
        expect(stops[i].words, isNot(stops[i - 1].words));
      }
      await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      h.dispose();
    });
  }

  for (final (name, route, inOrder) in [
    (
      'a review: the question, the stars, then the words',
      Routes.studentReview('daniel-reyes'),
      ['Back', 'Rate Daniel', 'Your rating', '1 star', 'A few words'],
    ),
    (
      'two children: each one by one',
      Routes.studentChildren,
      [
        'Chloe\n',
        'Name',
        'Birth year, Chloe\n2017',
        'Parents: ',
        'Ethan\n',
        'Name',
        'Birth year, Ethan\n',
      ],
    ),
    (
      'a coach: the name, the rating, the heart',
      Routes.studentBook('daniel-reyes'),
      ['Back', 'Book Daniel Reyes', 'Rated 4.8', 'Add Daniel Reyes'],
    ),
    (
      'each review with its writer',
      Routes.studentReviews('daniel-reyes'),
      ['Lisa M.', '5 out of 5', 'Report the review by Lisa', 'Mary T.'],
    ),
    (
      "what isn't paid, then its button",
      Routes.studentCard,
      ['S\$80 to pay', "S\$80 for Chloe's lesson", 'Approve', "You can't book"],
    ),
  ]) {
    testAt('reads $name', _tall, 1, (t) async {
      final h = t.ensureSemantics();
      await openStudent(t, studentApp(), route);
      final words = [for (final s in spoken(t)) s.words];
      var from = 0;
      for (final start in inOrder) {
        final at = words.indexWhere((w) => w.startsWith(start), from);
        expect(at, isNonNegative, reason: '"$start" after $from in $words');
        from = at + 1;
      }
      h.dispose();
    });
  }

  testAt('a box is headed by its title alone', _tall, 1, (t) async {
    final h = t.ensureSemantics();
    await openStudent(t, studentApp(), Routes.studentCard);
    expect(
      [
        for (final s in spoken(t))
          if (s.heading) s.words,
      ],
      ['Your card', 'S\$80 to pay', "Your last payment didn't go through"],
    );
    h.dispose();
  });

  testAt('a pop-up takes the keyboard and gives it back', _tall, 1, (t) async {
    await openStudent(t, studentApp(), Routes.studentLink('K7QM4-XP2RD'));
    while (focusedWords() != 'Decline') {
      await pressTab(t);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('Decline this lesson?'), findsOneWidget);
    // Round and round, only what is on the pop-up.
    final reached = <String>{};
    for (var i = 0; i < 6; i++) {
      await pressTab(t);
      reached.add(focusedWords());
    }
    expect(reached, containsAll(['Decline', 'Keep it']));
    expect(reached, isNot(contains('Accept')));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Decline this lesson?'), findsNothing);
    expect(focusedWords(), 'Decline');
  });
}
