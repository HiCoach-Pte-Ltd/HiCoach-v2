import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/student_screens.dart';

// "Payments", on the API's example answer (docs/api/examples/
// student_payments.json): Lisa's December, a lesson by card and a package by
// PayNow. The app says only the API's words.

const _path = '/api/v1/student/payments';

Map<String, dynamic> _payments([Map<String, dynamic> changes = const {}]) => {
  ...readExample('student_payments')! as Map<String, dynamic>,
  ...changes,
};

void main() {
  testWidgets('Account opens it: each month, its total and its payments', (
    t,
  ) async {
    final h = t.ensureSemantics();
    final app = studentApp();
    await openStudent(t, app, Routes.studentAccount);
    await t.tap(find.text('Payments'));
    await t.pumpAndSettle();
    for (final words in [
      'Paid by Lisa Moh',
      'December 2026',
      'Total S\$785',
      'S\$80 by card, S\$705 by PayNow',
      "What you paid in the old app isn't here.",
      _payments()['hint'] as String,
      _payments()['print_line'] as String,
    ]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    // One stop each for a screen reader, the amount last.
    expect(
      spoken(t).map((s) => s.words),
      containsAllInOrder([
        'Wed 9 Dec\n10 hours of tennis with Daniel\nPayNow\nS\$705',
        'Tue 8 Dec\nTennis with Daniel\nChloe\n'
            'Lesson on Tue 8 Dec, 9:00\u00A0am\nVisa ending 4242\nS\$80',
      ]),
    );
    h.dispose();
  });

  testWidgets('two people paid for: how much for each, under the total', (
    t,
  ) async {
    final month =
        ((_payments()['months'] as List<dynamic>).first as Map<String, dynamic>)
          ..['names_line'] = 'Ben S\$30, Chloe S\$50, Packages S\$705';
    final app = studentAppWith(
      (o) => o.path == _path
          ? jsonReply(
              200,
              _payments({
                'months': [month],
              }),
            )
          : null,
    );
    await openStudent(t, app, Routes.studentPayments);
    expect(
      find.text('Ben S\$30, Chloe S\$50, Packages S\$705'),
      findsOneWidget,
    );
  });

  testWidgets('another year opens from the bottom, and leads back', (t) async {
    final app = studentAppWith(
      (o) => o.path == _path && o.queryParameters['year'] == 2025
          ? jsonReply(
              200,
              _payments({
                'year': 2025,
                'other_years': [2026],
                'months': [
                  {
                    'name': 'March 2025',
                    'total_line': 'Total S\$70',
                    'ways_line': null,
                    'payments': <Object>[],
                  },
                ],
              }),
            )
          : null,
    );
    await openStudent(t, app, Routes.studentPayments);
    await t.scrollUntilVisible(find.text('Payments in 2025'), 200);
    await t.ensureVisible(find.text('Payments in 2025'));
    await t.pumpAndSettle();
    await t.tap(find.text('Payments in 2025'));
    await t.pumpAndSettle();
    expect(find.text('Total S\$70'), findsOneWidget);
    expect(find.text('Total S\$785'), findsNothing);
    await t.scrollUntilVisible(find.text('Payments in 2026'), 200);
  });

  testWidgets('a year that would not load is tried again, and a pull reads '
      'that year', (t) async {
    int? asked(RequestOptions o) => o.queryParameters['year'] as int?;
    var fail = true;
    var total = r'Total S$70';
    final app = studentAppWith((o) {
      if (o.path != _path || asked(o) != 2025) return null;
      if (fail) return errorReply(500, 'server_error');
      return jsonReply(
        200,
        _payments({
          'year': 2025,
          'other_years': [2026],
          'months': [
            {
              'name': 'March 2025',
              'total_line': total,
              'ways_line': null,
              'payments': <Object>[],
            },
          ],
        }),
      );
    });
    await openStudent(t, app, Routes.studentPayments);
    await t.scrollUntilVisible(find.text('Payments in 2025'), 200);
    await t.ensureVisible(find.text('Payments in 2025'));
    await t.pumpAndSettle();
    await t.tap(find.text('Payments in 2025'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't load your payments."), findsOneWidget);
    expect(app.requestsTo('GET', _path).map(asked), [null, 2025]);

    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text(r'Total S$70'), findsOneWidget);

    total = r'Total S$30';
    await t.fling(find.text('March 2025'), const Offset(0, 400), 1500);
    await t.pumpAndSettle();
    expect(find.text(r'Total S$30'), findsOneWidget);
    expect(app.requestsTo('GET', _path).map(asked), [null, 2025, 2025, 2025]);
  });

  testWidgets('opened by its address, Back leads to Account', (t) async {
    final app = studentApp();
    await openStudent(t, app, Routes.studentPayments);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(
      app.container.read(routerProvider).state.uri.path,
      Routes.studentAccount,
    );
  });

  testWidgets('with nothing paid it says so, and nothing about printing', (
    t,
  ) async {
    final app = studentAppWith(
      (o) => o.path == _path
          ? jsonReply(
              200,
              _payments({
                'none_line': 'Each payment is listed here once it is taken.',
                'old_app_line': null,
                'print_line': null,
                'year': null,
                'other_years': <int>[],
                'months': <Object>[],
              }),
            )
          : null,
    );
    await openStudent(t, app, Routes.studentPayments);
    expect(find.text('No payments yet'), findsOneWidget);
    expect(
      find.text('Each payment is listed here once it is taken.'),
      findsOneWidget,
    );
    expect(find.textContaining('print'), findsNothing);
    expect(find.text(_payments()['hint'] as String), findsNothing);
  });

  testWidgets('no row while payments are off, or from an older server', (
    t,
  ) async {
    for (final old in [true, false]) {
      final account = {
        ...readExample('student_account')! as Map<String, dynamic>,
        'payments': null,
      };
      if (old) account.remove('payments');
      final app = studentAppWith(
        (o) => o.path == '/api/v1/student/account'
            ? jsonReply(200, account)
            : null,
      );
      await openStudent(t, app, Routes.studentAccount);
      expect(find.text('Your children'), findsOneWidget);
      expect(find.text('Payments'), findsNothing);
    }
  });
}
