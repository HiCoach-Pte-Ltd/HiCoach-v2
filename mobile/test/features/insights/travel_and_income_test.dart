import 'dart:convert';

import 'package:dio/dio.dart' show Headers, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/insights/income_card.dart';
import 'package:hi_coach/features/insights/travel_models.dart';
import 'package:material_ui/material_ui.dart' show Size, ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../home/earnings_trend_test.dart' show testPhone;
import '../links/links_test.dart' show FakeSharing;
import 'earnings_screen_test.dart' show earningsApp, nothingYet, open, tap;

const _travel = '/api/v1/coach/travel';
const _income = '/api/v1/coach/income_statement';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

void main() {
  test('the examples parse, and a missing key is a FormatException', () {
    final travel = Travel.fromJson(_example('coach_travel'));
    expect(travel.hourly!.withTravel, r'S$58');
    expect(travel.hourly!.students.first.note, '5 h taught, 30 min travel');
    expect(travel.distance!.rows.first.size, 34000);
    final statement = IncomeStatement.fromJson(
      _example('coach_income_statement'),
    );
    expect(statement.years, ['2026', '2025']);
    for (final key in ['hourly', 'distance', 'credit']) {
      expect(
        () => Travel.fromJson(_example('coach_travel')..remove(key)),
        throwsFormatException,
      );
    }
    expect(
      () => IncomeStatement.fromJson(
        _example('coach_income_statement')..remove('paid'),
      ),
      throwsFormatException,
    );
  });

  testPhone('what an hour really earns, by student and by place', (t) async {
    final app = earningsApp();
    await open(t, app);
    expect(app.requestsTo('GET', _travel).single.queryParameters, {
      'period': '2026-12',
    });
    expect(find.text(r'S$58'), findsOneWidget);
    expect(find.text('an hour with travel'), findsOneWidget);
    expect(find.text(r'S$76'), findsOneWidget);
    expect(find.text('5 h taught, 30 min travel'), findsOneWidget);
    expect(find.text('Kallang Tennis Centre'), findsNothing);
    expect(find.textContaining('from Google Maps'), findsOneWidget);

    await tap(t, find.text('By place'));
    expect(find.text('Kallang Tennis Centre'), findsOneWidget);
    expect(find.text('5 h taught, 30 min travel'), findsNothing);
  });

  testPhone('more than five places open with a button', (t) async {
    final json = _example('coach_travel');
    (json['hourly'] as Map)['places'] = [
      for (var i = 1; i <= 7; i++)
        {
          'name': 'Court $i',
          'cents': 8000 - i * 100,
          'line': 'S\$${80 - i} an hour',
          'note': '1 h taught, 10 min travel',
        },
    ];
    await open(t, earningsApp(travel: (_) => jsonReply(200, json)));
    await tap(t, find.text('By place'));
    expect(find.text('Court 6'), findsNothing);
    await tap(t, find.text('See all 7'));
    expect(find.text('Court 7'), findsOneWidget);
  });

  testPhone('the students the coach travels farthest for', (t) async {
    final app = earningsApp();
    await open(t, app);
    expect(find.text('34 km'), findsNothing);
    await tap(t, find.text('Travel'));
    expect(find.text('115 km to 18 lessons this month'), findsOneWidget);
    expect(find.text('34 km'), findsOneWidget);
    expect(find.text('2 lessons, about 17 km each'), findsOneWidget);
    expect(find.text('Pie'), findsNothing);
    expect(
      app.requestsTo('GET', _travel),
      hasLength(1),
      reason: 'both cards read one answer',
    );
  });

  testPhone('nothing to measure says why', (t) async {
    const why = 'To see this, pick where your trips start in Settings.';
    final json = _example('coach_travel')
      ..['hourly'] = null
      ..['distance'] = null
      ..['note'] = why;
    await open(t, earningsApp(travel: (_) => jsonReply(200, json)));
    expect(find.text(why), findsOneWidget);
    expect(find.textContaining('from Google Maps'), findsNothing);
    await tap(t, find.text('Travel'));
    expect(find.text(why), findsNWidgets(2));
  });

  testPhone('the rest shows when Google is down, and it can be tried again', (
    t,
  ) async {
    var down = true;
    final app = earningsApp(
      travel: (_) => down
          ? errorReply(503, 'travel_unavailable')
          : jsonReply(200, _example('coach_travel')),
    );
    await open(t, app);
    expect(find.text('Month to date'), findsOneWidget);
    expect(find.text('test message for travel_unavailable'), findsOneWidget);
    down = false;
    await tap(t, find.text('Try again'));
    expect(find.text(r'S$58'), findsOneWidget);
    expect(app.requestsTo('GET', _travel), hasLength(2));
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
    expect(find.text(r'S$13,730.40'), findsOneWidget);
    expect(find.text(r'-S$669.60'), findsOneWidget);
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

  testPhone('a coach who has earned nothing yet sees neither', (t) async {
    final app = earningsApp(page: nothingYet());
    await open(t, app);
    expect(find.text('What an hour really earns'), findsNothing);
    expect(find.text('Income statement'), findsNothing);
    expect(app.requestsTo('GET', _travel), isEmpty);
    expect(app.requestsTo('GET', _income), isEmpty);
  });

  testWidgets('a narrow phone with large text fits', (t) async {
    t.view.physicalSize = const Size(390, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, earningsApp());
    await tap(t, find.text('Travel'));
    t.view.physicalSize = const Size(320, 6000);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
