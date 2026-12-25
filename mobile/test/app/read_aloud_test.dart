import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/home/large_text_test.dart' show testAt;
import '../features/lesson/cancel_sheet_test.dart' show openCancelSheet;
import '../support/coach_screens.dart';
import '../support/fake_api.dart' show errorReply;
import '../support/read_aloud.dart';
import '../support/student_screens.dart';

// The main screens as a blind parent or coach hears them (24 Dec 2026). Each
// test asks only for what was wrong, never for a screen's whole text.

/// The whole page in view, so everything on it is built.
const _tall = Size(390, 5000);

void _hear(String what, Future<void> Function(WidgetTester t) body) =>
    testAt(what, _tall, 1, (t) async {
      final h = t.ensureSemantics();
      await body(t);
      h.dispose();
    });

Future<void> _tap(WidgetTester t, String text) async {
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

void main() {
  for (final (name, route) in coachScreens) {
    _hear('$name: every button has words, and nothing is read twice', (
      t,
    ) async {
      await openCoach(t, coachApp(), route);
      final words = [for (final s in spoken(t)) s.words];
      expect(words, isNot(contains('')));
      for (var i = 1; i < words.length; i++) {
        expect(words[i], isNot(words[i - 1]));
      }
    });
  }

  // A page full of "Change", "Copy" and "Accept" says which.
  for (final (name, route, buttons) in [
    (
      'requests',
      Routes.scheduleRequests,
      ['Decline, James Wu', 'Accept, James Wu', 'Accept every Wed, Sarah Koh'],
    ),
    ('the Wallet', Routes.wallet, ['Change bank account']),
    (
      'a late cancellation',
      Routes.lesson('late'),
      ['Change credit given back'],
    ),
    (
      'Invite',
      Routes.invite,
      [
        'Copy your booking page address',
        'Share your booking page',
        'Change your booking page address',
        'Send on WhatsApp to Marcus Tan',
      ],
    ),
    (
      'your holidays',
      Routes.holidays,
      [
        'Change dates, Thu 24 – Sun 27 Dec',
        'Remove holiday, Thu 24 – Sun 27 Dec',
      ],
    ),
    (
      'rates',
      Routes.settingsRates,
      ['Call off, Tennis. A rise to S\$90 an hour starts on Sun 27 Dec.'],
    ),
    ('reviews', Routes.settingsReviews, ['Report the review by Tom O.']),
    ('promo codes', Routes.settingsPromoCodes, ['Stop code SUMMER10']),
  ]) {
    _hear('$name: each button says what it is for', (t) async {
      await openCoach(t, coachApp(), route);
      expect(
        readAloud(t),
        containsAll([for (final b in buttons) '$b, button']),
      );
    });
  }

  _hear("a student's buttons say what they are for", (t) async {
    final app = studentApp();
    await openStudent(t, app, Routes.studentPackageLink('K7QM4-XP2RD'));
    expect(readAloud(t), contains('Change your card, button'));
    app.container.read(routerProvider).go(Routes.studentChildren);
    await t.pumpAndSettle();
    expect(
      readAloud(t),
      containsAll([
        'Save Chloe, button',
        'Save Ethan, button',
        'Copy link, button',
      ]),
    );
  });

  _hear('earnings: a figure comes with what it is for', (t) async {
    await openCoach(t, coachApp(), Routes.earnings);
    expect(
      readAloud(t),
      containsAll([
        'Earned, All 2: S\$2,456',
        'Everyone else / S\$152.24',
        'Weekly lessons / S\$989.56',
        // A button keeps its words on the node that takes the tap.
        'You cancelled or were away / S\$76.12, button, selected',
      ]),
    );
  });

  _hear('a class: each price comes with its number of students', (t) async {
    await openCoach(t, coachApp(), Routes.groupClass('c1'));
    expect(readAloud(t), contains('2 students / S\$90 each / S\$60 an hour'));
  });

  _hear("a package's bar says how full it is once", (t) async {
    await openCoach(t, coachApp(), Routes.students);
    final heard = readAloud(t);
    expect(heard, contains(contains('70%')));
    expect(heard, isNot(contains('70')));
  });

  _hear("a student's past lessons are buttons", (t) async {
    await openCoach(t, coachApp(), Routes.student('l1'));
    expect(
      readAloud(t),
      contains(
        'Tue 8 Dec / 4:00 to 5:00 pm / Bishan court 2 / S\$76.12 earned, button',
      ),
    );
  });

  _hear('booking: the time and its price are told, before Next', (t) async {
    await openStudent(t, studentApp(), Routes.studentBook('daniel-reyes'));
    await _tap(t, '7:00 am');
    final heard = readAloud(t);
    final price = heard.indexOf(
      '(told) Sun 13 Dec, 7:00 to 8:00 am / 1 h, S\$80',
    );
    expect(price, isNonNegative, reason: '$heard');
    expect(heard[price + 1], 'Next, button');
    expect(heard, contains('Length, heading'));

    // Next changes the page under the button: its new title is told, here the
    // sample answer's.
    await _tap(t, 'Next');
    expect(readAloud(t), contains('(told) Wed 16 Dec, 7:00\u00A0am, heading'));
  });

  _hear('cancelling: another reason tells who is charged', (t) async {
    await openCancelSheet(t);
    expect(
      readAloud(t),
      contains(startsWith("(told) Priya isn't charged. The S\$80 hold")),
    );
    expect(readAloud(t), contains('Sick, button'));
    expect(readAloud(t), isNot(contains(startsWith('(no words)'))));
    await _tap(t, 'Weather');
    expect(
      readAloud(t),
      contains(startsWith('(told) Priya is charged S\$80 and gets 1 h')),
    );
  });

  _hear('a lesson cancelled by the coach: that it is, is told', (t) async {
    await openCancelSheet(t);
    await _tap(t, 'Cancel lesson');
    expect(
      readAloud(t),
      contains(startsWith('(told) Cancelled / You cancelled at 8:45 am today')),
    );
  });

  _hear('a review: "Your rating" is a heading over the stars', (t) async {
    await openStudent(t, studentApp(), Routes.studentReview('daniel-reyes'));
    expect(readAloud(t), contains('Your rating, heading'));
  });

  _hear('New lesson: the price and what is odd about it are told', (t) async {
    await openCoach(t, coachApp(), Routes.lessonLink);
    expect(
      readAloud(t),
      containsAll([
        '(told) S\$80 / No distance charge.',
        '(told) Outside your weekly hours.',
        'Lisa Moh / Parent of Chloe · 9 this year, button',
      ]),
    );
  });

  _hear('Moving a lesson: the week is told when it changes', (t) async {
    await openCoach(t, coachApp(), Routes.reschedule('l1'));
    expect(readAloud(t), contains('(told) Sun 13 to Sat 19 Dec'));
  });

  _hear('a holiday, Day view, Earnings: the arrows tell where they went', (
    t,
  ) async {
    Future<void> press(String arrow, String told) async {
      expect(readAloud(t).where((l) => l.startsWith(told)), isEmpty);
      await t.tap(find.byTooltip(arrow));
      await t.pumpAndSettle();
      expect(readAloud(t), contains(startsWith(told)));
    }

    await openCoach(t, coachApp(), Routes.holiday);
    await press('Next month', '(told) January 2027, heading');
    await openCoach(t, coachApp(), Routes.schedule);
    await _tap(t, 'Day');
    await press('Next week', '(told) Mon 14 – Sun 20 Dec');
    await openCoach(t, coachApp(), Routes.earnings);
    expect(readAloud(t), contains(startsWith('(told) December 2026')));
  });

  _hear('weekly hours: each cross says which hours go', (t) async {
    await openCoach(t, coachApp(), Routes.fromSettings(Routes.setupHours));
    await t.tap(find.textContaining('Mon').first);
    await t.pumpAndSettle();
    final crosses = readAloud(t)
        .where((l) => l.contains('Remove these hours'))
        .toList();
    expect(crosses, hasLength(greaterThan(1)));
    expect(crosses.toSet(), hasLength(crosses.length));
  });

  // TalkBack says it as the page opens, if it is there before the server
  // answers (not tested here); the iPhone starts at the page's top instead.
  for (final (route, name) in [
    (Routes.studentCard, 'Your card'),
    (Routes.studentFind, 'Find a coach'),
    (Routes.studentBook('daniel-reyes'), 'Book Daniel Reyes'),
    (Routes.studentWeather('l1'), 'When did weather stop play?'),
  ]) {
    _hear('"$name" is given to Android as the page\'s name', (t) async {
      List<String> names() => [
        for (final d in readingOrder(t))
          if (d.flagsCollection.namesRoute) d.label,
      ];
      await openStudent(t, studentApp(), route);
      expect(names(), [name]);
    });
  }

  _hear('Invite: what is missing is told', (t) async {
    await openCoach(t, coachApp(), Routes.invite);
    await _tap(t, 'Add student');
    expect(
      readAloud(t),
      contains('(told) Type the name and the mobile number.'),
    );
  });

  _hear("a page that can't load tells it", (t) async {
    final app = studentAppWith(
      (o) => o.path.endsWith('/card') ? errorReply(500, 'fault') : null,
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.studentCard);
    await t.pumpAndSettle();
    expect(readAloud(t), contains("(told) Couldn't load your card."));
  });

  // Each page's own words for it, said when they take the spinner's place.
  for (final (name, route, words) in [
    ('Home', Routes.home, "Couldn't load your day."),
    ('Schedule', Routes.schedule, "Couldn't load your schedule."),
    ('Students', Routes.students, "Couldn't load your students."),
    ('Settings', Routes.settings, "Couldn't load your settings."),
    ('Reviews', Routes.settingsReviews, "Couldn't load your reviews."),
  ]) {
    _hear("$name tells that it can't load", (t) async {
      final app = coachAppWith(
        (o) => o.path == '/api/v1/me' ? null : errorReply(500, 'fault'),
      );
      await app.pump(t);
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      expect(readAloud(t), contains('(told) $words'));
    });
  }

  for (final (name, route, said) in [
    (
      'the income statement',
      Routes.earnings,
      "HiCoach's fee / minus S\$698.40",
    ),
    ('weather', Routes.stats, 'minus S\$76.12'),
    ('students away', Routes.studentsAway, 'minus S\$685.08'),
  ]) {
    _hear('$name: a sum below zero is said as minus', (t) async {
      await openCoach(t, coachApp(), route);
      expect(readAloud(t), contains(contains(said)));
      expect(readAloud(t), isNot(contains(matches(r'[-−]S\$'))));
    });
  }

  _hear("the earnings graph's months are buttons", (t) async {
    await openCoach(t, coachApp(), Routes.earnings);
    expect(readAloud(t), contains('November 2026 · S\$4,683.36, button'));
  });

  _hear("a request's name is read once, as the card's heading", (t) async {
    await openCoach(t, coachApp(), Routes.scheduleRequests);
    final heard = readAloud(t);
    expect(heard, contains('Booking request from James Wu, heading, button'));
    expect(heard, isNot(contains(startsWith('James Wu'))));
  });

  _hear('weather: the question is asked once', (t) async {
    await openStudent(t, studentApp(), Routes.studentWeather('l1'));
    expect(
      readAloud(t).where((l) => l.startsWith('When did weather stop play?')),
      ['When did weather stop play?, heading'],
    );
  });
}
