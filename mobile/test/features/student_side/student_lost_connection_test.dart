import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/student_screens.dart';
import '../home/large_text_test.dart' show testAt;
import '../../support/find_words.dart';

final _faults = <(String, ResponseBody Function(RequestOptions), String)>[
  (
    'with no signal',
    offline,
    'Could not reach HiCoach. Check your connection and try again.',
  ),
  ("when a cafe's Wi-Fi wants a sign-in", (_) => htmlReply(200), wifiWords),
  ('when the server is down', (_) => htmlReply(503), serverDownWords),
];

/// With the connection gone, what was typed stays in its box, the page says
/// why, and the button can be pressed again.
void main() {
  for (final (name, route, first, typed, send) in [
    (
      'a review',
      Routes.studentReview('daniel-reyes'),
      () => find.bySemanticsLabel('4 stars'),
      'Kind and clear',
      find.text('Save review'),
    ),
    (
      'a chat message',
      Routes.studentChat('daniel-reyes'),
      null,
      'On our way',
      find.byTooltip('Send'),
    ),
    (
      'a WhatsApp number',
      Routes.studentNumber,
      null,
      '+65 8111 2222',
      find.text('Save'),
    ),
    (
      "a child's name",
      Routes.studentChildren,
      null,
      'Chloe Rose',
      find.text('Save').first,
    ),
    (
      'what went wrong in a lesson',
      Routes.studentDisagreement('l1'),
      null,
      'We only played half',
      find.text('Send'),
    ),
    (
      'a note with new times',
      Routes.studentMove('l1'),
      () => find.words('7:30 am'),
      'After school please',
      find.text('Ask Daniel'),
    ),
    (
      'a note for a skipped week',
      Routes.studentSkippedWeek('w1'),
      () => find.words('7:30 am'),
      'After school please',
      find.text('Ask Daniel'),
    ),
    (
      'a report on a coach',
      Routes.studentBook('daniel-reyes'),
      () => find.text('Report this coach'),
      'Not their photo',
      find.text('Send report'),
    ),
    (
      'closing an account',
      Routes.studentCloseAccount,
      null,
      'CLOSE',
      find.text('Close my account'),
    ),
  ]) {
    for (final (fault, answer, words) in _faults) {
      testAt('$name is kept, $fault', const Size(390, 4000), 1, (t) async {
        final h = t.ensureSemantics();
        var tries = 0;
        final app = studentAppWith((o) {
          // Opening a chat marks it read by itself.
          if (o.method == 'GET' || o.path.endsWith('/read')) return null;
          tries++;
          return answer(o);
        });
        await openStudent(t, app, route);
        if (first != null) {
          await t.tap(first());
          await t.pumpAndSettle();
        }
        final box = find.byType(TextField).first;
        await t.enterText(box, typed);
        await t.pumpAndSettle();
        for (var time = 1; time <= 2; time++) {
          await t.tap(send);
          await t.pumpAndSettle();
          expect(tries, time);
          expect(find.text(words), findsOneWidget);
          expect(t.widget<TextField>(box).controller!.text, typed);
        }
        h.dispose();
      });
    }
  }

  // Old rows look current, so a pull that failed is said.
  for (final (name, route, path, shown) in [
    ('Your card', Routes.studentCard, '/api/v1/student/card', r'S$80 to pay'),
    (
      'A payment to approve',
      Routes.studentLessonPayment('l1'),
      '/api/v1/student/payments/lessons/l1',
      'Approve with your bank',
    ),
    (
      'Payments',
      Routes.studentPayments,
      '/api/v1/student/payments',
      r'Total S$785',
    ),
    (
      'Account',
      Routes.studentAccount,
      '/api/v1/student/account',
      'Visa ending 4242',
    ),
  ]) {
    testAt(
      '$name pulled down with no answer says so, and keeps what it shows',
      const Size(390, 1200),
      1,
      (t) async {
        ResponseBody Function(RequestOptions)? fault;
        final app = studentAppWith(
          (o) => o.path == path ? fault?.call(o) : null,
        );
        await openStudent(t, app, route);
        for (final (answer, words) in [
          (
            offline,
            "Couldn't refresh this page. Check your connection and try again.",
          ),
          (
            (RequestOptions _) => errorReply(500, 'server_error'),
            "Couldn't refresh this page. Try again in a minute.",
          ),
        ]) {
          fault = answer;
          final asked = app.requestsTo('GET', path).length;
          await t.flingFrom(const Offset(195, 200), const Offset(0, 700), 1500);
          await t.pumpAndSettle();
          expect(app.requestsTo('GET', path), hasLength(asked + 1));
          expect(find.text(words), findsOneWidget);
          expect(find.text(shown), findsOneWidget);
        }
      },
    );
  }
}
