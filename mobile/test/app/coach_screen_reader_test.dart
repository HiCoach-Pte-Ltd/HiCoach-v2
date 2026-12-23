import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart' show Size;

import '../features/home/home_screen_test.dart' show appWith, home;
import '../features/home/large_text_test.dart' show testAt;
import '../features/schedule/requests_view_test.dart' show openRequests;
import '../features/schedule/schedule_support.dart' show scheduleApp;
import '../features/students/student_screen_test.dart' show openChloe;
import '../features/students/students_screen_test.dart' show openStudents;
import '../support/fake_api.dart' show TestApp;
import '../support/parse_example.dart';
import '../support/student_screens.dart' show spoken;
import 'guidelines_test.dart' show answering;

/// The whole page in view, so everything on it is built.
const _tall = Size(390, 5000);

Future<void> _go(WidgetTester t, String route) async {
  final TestApp app = answering('coach');
  await app.pump(t);
  app.container.read(routerProvider).go(route);
  await t.pumpAndSettle();
}

void main() {
  // Coach app audit (23 Dec 2026), as student_screen_reader_test.dart: a
  // scrolling page's loose words were read as one long piece, before the
  // headings and buttons between them.
  for (final (name, open, inOrder)
      in <(String, Future<void> Function(WidgetTester), List<String>)>[
        (
          'Home: the money, today, then the students with their heading',
          (t) => appWith(
            home(),
            requests: readExample('coach_requests') as Map<String, dynamic>,
          ).pump(t),
          [
            'Month to date\n',
            'Withdraw by',
            'Withdraw',
            'Today',
            '2 lessons',
            'Your students',
            'Top by earnings',
            'Joint 1st, Alex Tan',
            'See all rankings',
            'Your earnings',
          ],
        ),
        (
          'requests: who asks, both times, then the answers',
          (t) => openRequests(t, scheduleApp()),
          [
            '2 students asked for this time',
            'Swipe or pick a name',
            'Show James Wu',
            'Booking request from James Wu',
            'James Wu',
            "James's note",
            'Decline',
            'Accept',
            'Reschedule request from Alex Tan',
            'Booked',
            'New time',
            'The 10:00 am lesson stands',
            "Alex's note",
            'Decline',
            'Accept',
          ],
        ),
        (
          'Students: each name before their figures and buttons',
          openStudents,
          [
            'Alex Tan',
            'No lessons yet',
            'Message Alex',
            'Chloe, 9',
            '14\nlessons',
            'Message Lisa',
          ],
        ),
        (
          'a student: the name first',
          openChloe,
          ['Back', 'Chloe', '14\nlessons', 'Message Lisa', 'Your note'],
        ),
        (
          'a lesson: how it stands, then the title, as they are on the page',
          (t) => _go(t, Routes.lesson('lsn_1')),
          [
            'Back',
            'Confirmed',
            "Chloe's backhand",
            'Lesson actions',
            'When\n',
            'Notes',
          ],
        ),
        (
          'New lesson: each question with its answers',
          (t) => _go(t, Routes.lessonLink),
          [
            'Send a lesson link',
            'Student',
            'When',
            'Sun 13 Dec',
            'Place and court',
            'You enter it',
            'Price',
          ],
        ),
        (
          'the Wallet: each amount, then each list under its heading',
          (t) => _go(t, Routes.wallet),
          [
            'Available\n',
            'Pending\n',
            'Withdrawals',
            'Withdrawal\n',
            'Latest earnings',
            'Late cancellation charge',
          ],
        ),
        (
          'settings: each heading, then what it is about',
          (t) => _go(t, Routes.settings),
          [
            'Lesson rules',
            'Cancellation window',
            'Tags',
            'Students can narrow',
            'Balls provided',
            'Chat replies',
            'Students see how fast',
          ],
        ),
      ]) {
    testAt('reads $name', _tall, 1, (t) async {
      final h = t.ensureSemantics();
      await open(t);
      final stops = spoken(t);
      final words = [for (final s in stops) s.words];
      var from = 0;
      for (final start in inOrder) {
        final at = words.indexWhere((w) => w.startsWith(start), from);
        expect(at, isNonNegative, reason: '"$start" after $from in $words');
        from = at + 1;
      }
      // A heading is its own words, not the page's.
      expect([
        for (final s in stops)
          if (s.heading && s.words.contains('\n')) s.words,
      ], isEmpty);
      h.dispose();
    });
  }
}
