import 'dart:convert';

import 'package:dio/dio.dart' show Headers, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/insights/income_card.dart';
import 'package:material_ui/material_ui.dart' show Size, ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/word_split.dart';
import '../home/earnings_trend_test.dart' show testPhone;
import '../links/links_test.dart' show FakeSharing;
import '../students/students_screen_test.dart' show loadAppFonts;
import 'earnings_screen_test.dart' show earningsApp, nothingYet, open, tap;

const _income = '/api/v1/coach/income_statement';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

void main() {
  test('the example parses, and a missing key is a FormatException', () {
    final statement = IncomeStatement.fromJson(
      _example('coach_income_statement'),
    );
    expect(statement.years, ['2026', '2025']);
    expect(
      () => IncomeStatement.fromJson(
        _example('coach_income_statement')..remove('paid'),
      ),
      throwsFormatException,
    );
  });

  testPhone('the income statement of another year', (t) async {
    final app = earningsApp(
      income: (o) {
        final json = _example('coach_income_statement');
        if (o.queryParameters['year'] == '2025') {
          json
            ..['year'] = '2025'
            ..['title'] = 'Income statement 2025'
            ..['received'] = r'S$9,153.60';
        }
        return jsonReply(200, json);
      },
    );
    await open(t, app);
    expect(app.requestsTo('GET', _income).single.queryParameters, isEmpty);
    expect(find.text(r'S$13,701.60'), findsOneWidget);
    expect(find.text(r'-S$698.40'), findsOneWidget);
    await tap(t, find.byKey(const ValueKey('income-year')));
    await tap(t, find.text('2025'));
    expect(app.requestsTo('GET', _income).last.queryParameters, {
      'year': '2025',
    });
    expect(find.text(r'S$9,153.60'), findsOneWidget);
  });

  testPhone('the PDF and the spreadsheet are given to the coach', (t) async {
    final sharing = FakeSharing();
    final app = earningsApp(
      overrides: [sharingProvider.overrideWithValue(sharing)],
      income: (o) => o.path.endsWith('/file')
          ? ResponseBody.fromBytes(
              utf8.encode('a ${o.queryParameters['kind']}'),
              200,
            )
          : jsonReply(200, _example('coach_income_statement')),
    );
    await open(t, app);
    await tap(t, find.byKey(const ValueKey('income-pdf')));
    await tap(t, find.byKey(const ValueKey('income-csv')));
    final asked = app.requestsTo('GET', '$_income/file');
    expect(asked.map((o) => o.queryParameters), [
      {'year': '2026', 'kind': 'pdf'},
      {'year': '2026', 'kind': 'csv'},
    ]);
    expect(asked.first.headers['Authorization'], 'Bearer tok');
    expect(sharing.saved.map((name, b) => MapEntry(name, utf8.decode(b))), {
      'HiCoach income statement 2026.pdf': 'a pdf',
      'HiCoach income statement 2026.csv': 'a csv',
    });
  });

  testPhone("a file that can't be fetched says so", (t) async {
    final sharing = FakeSharing();
    final app = earningsApp(
      overrides: [sharingProvider.overrideWithValue(sharing)],
      income: (o) => o.path.endsWith('/file')
          ? ResponseBody.fromBytes(
              utf8.encode('{"error":{"code":"slow","message":"Wait a bit."}}'),
              429,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            )
          : jsonReply(200, _example('coach_income_statement')),
    );
    await open(t, app);
    await tap(t, find.byKey(const ValueKey('income-pdf')));
    expect(find.text('Wait a bit.'), findsOneWidget);
    expect(sharing.saved, isEmpty);
    expect(find.text('PDF'), findsOneWidget);
  });

  testPhone('a coach who has earned nothing yet sees no statement', (t) async {
    final app = earningsApp(page: nothingYet());
    await open(t, app);
    expect(find.text('Income statement'), findsNothing);
    expect(app.requestsTo('GET', _income), isEmpty);
  });

  testWidgets('"Spreadsheet" is whole on the smallest phone', (t) async {
    await t.runAsync(loadAppFonts);
    t.view.physicalSize = const Size(320, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await open(t, earningsApp());
    expect(find.text('Spreadsheet'), findsOneWidget);
    expect(brokenWords(t), isEmpty);
  });

  testWidgets('a narrow phone with large text fits', (t) async {
    t.view.physicalSize = const Size(390, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, earningsApp());
    t.view.physicalSize = const Size(320, 6000);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
