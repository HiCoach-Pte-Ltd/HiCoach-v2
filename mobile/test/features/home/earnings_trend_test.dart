import 'dart:math' show max;

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_text.dart';
import 'package:hi_coach/features/home/earnings_trend.dart';
import 'package:material_ui/material_ui.dart'
    show
        Offset,
        Size,
        TextButton,
        TextDirection,
        TextPainter,
        TextSpan,
        ValueKey;

import '../students/students_screen_test.dart' show loadAppFonts;
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import 'home_screen_test.dart' show home, saturdayMorning;

/// The trend for [period], made from the example: 3 months is week by week,
/// and 2025 is a year the coach earned in too.
Map<String, Object?> trend(String? period) {
  final json = Map<String, Object?>.from(
    readExample('coach_earnings_trend')! as Map<String, dynamic>,
  );
  json['periods'] = [
    {'key': '3m', 'label': '3 months'},
    {'key': '12m', 'label': '12 months'},
    {'key': '2026', 'label': '2026'},
    {'key': '2025', 'label': '2025'},
    {'key': 'all', 'label': 'All time'},
  ];
  switch (period) {
    case '3m':
      json
        ..['period'] = '3m'
        ..['unit'] = 'week'
        ..['points'] = [
          _point('23 Nov', 'Week of 23 Nov', 10000, false),
          _point('30 Nov', 'Week of 30 Nov', 20000, false),
          _point('7 Dec', 'Week of 7 Dec', 5000, true),
        ]
        ..['total_line'] = 'S\$350 in the last 3 months'
        ..['average_cents'] = 15000
        ..['average_line'] = 'S\$150 a week on average';
    case '2026':
    case '2025':
      json
        ..['period'] = period
        ..['total_line'] = 'S\$500 in $period';
  }
  return json;
}

Map<String, Object?> _point(String label, String long, int cents, bool soFar) =>
    {
      'starts_on': '2026-11-23',
      'label': label,
      'long_label': long,
      'cents': cents,
      'so_far': soFar,
    };

TestApp appWithTrend({bool fail = false, Map<String, Object?>? answer}) =>
    TestApp(
      token: 'tok',
      now: saturdayMorning,
      reply: (o) => switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
        (_, '/api/v1/coach/home') => jsonReply(200, home()),
        ('GET', '/api/v1/coach/requests') => jsonReply(200, {
          'requests': <Object?>[],
        }),
        (_, '/api/v1/coach/earnings_trend') =>
          fail
              ? errorReply(500, 'server_error')
              : jsonReply(
                  200,
                  answer ?? trend(o.queryParameters['period'] as String?),
                ),
        _ => errorReply(404, 'not_found'),
      },
    );

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

void main() {
  setUpAll(loadAppFonts);

  test('the example parses', () {
    final t = EarningsTrend.fromJson(
      readExample('coach_earnings_trend')! as Map<String, dynamic>,
    );
    expect(t.period, '12m');
    expect(t.points, hasLength(3));
    expect(t.points.last.soFar, isTrue);
    expect(t.years, ['2026']);
    expect(t.points.first.readout, 'October 2026 · S\$476.28');
    expect(t.points.last.readout, 'December 2026 so far · S\$120');
  });

  test('a missing key is a FormatException', () {
    final json = Map<String, dynamic>.from(
      readExample('coach_earnings_trend')! as Map<String, dynamic>,
    )..remove('points');
    expect(() => EarningsTrend.fromJson(json), throwsFormatException);
  });

  test('a week a chargeback took below zero reads as minus', () {
    final p = TrendPoint.fromJson(
      _point('23 Nov', 'Week of 23 Nov', -8000, false),
    );
    expect(p.readout, 'Week of 23 Nov · −S\$80');
  });

  testPhone('Home shows the earnings graph under Your students', (t) async {
    final app = appWithTrend();
    await app.pump(t);
    expect(find.text('Your earnings'), findsOneWidget);
    expect(find.text('Month by month'), findsOneWidget);
    expect(find.text('S\$1,096.28 in the last 12 months'), findsOneWidget);
    expect(find.text('S\$488 a month on average, Oct to Nov'), findsOneWidget);
    // The latest point until another is touched.
    expect(find.text('December 2026 so far · S\$120'), findsOneWidget);
    expect(find.byKey(const ValueKey('trend-chart')), findsOneWidget);
    final asked = app.requestsTo('GET', '/api/v1/coach/earnings_trend');
    expect(asked, hasLength(1));
    expect(
      asked.single.queryParameters,
      isEmpty,
      reason: '12 months, the server default',
    );
    expect(
      t.getTopLeft(find.text('Your earnings')).dy,
      greaterThan(t.getTopLeft(find.text('Your students')).dy),
    );
  });

  testPhone('a wide last label ends where the graph does', (t) async {
    t.view.physicalSize = const Size(320, 2400);
    final json = trend(null)
      ..['points'] = [
        for (final m in ['Aug', 'Sep', 'Oct', 'Nov', 'Dec', 'Jan 2027'])
          _point(m, m, 10000, false),
      ];
    await appWithTrend(answer: json).pump(t);
    final graph = find.byKey(const ValueKey('trend-chart'));
    final starts = <double>[];
    expect(
      graph,
      paints..everything((method, args) {
        if (method == #drawParagraph) starts.add((args[1] as Offset).dx);
        return true;
      }),
    );
    final wide = TextPainter.computeWidth(
      text: TextSpan(text: 'Jan 2027', style: HiCoachText.caption),
      textDirection: TextDirection.ltr,
    );
    expect(
      starts.reduce(max) + wide,
      lessThanOrEqualTo(t.getSize(graph).width),
    );
  });

  testPhone('picking 3 months shows week by week', (t) async {
    final app = appWithTrend();
    await app.pump(t);
    await t.tap(find.text('3 months'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('GET', '/api/v1/coach/earnings_trend')
          .last
          .queryParameters,
      {'period': '3m'},
    );
    expect(find.text('Week by week'), findsOneWidget);
    expect(find.text('S\$150 a week on average'), findsOneWidget);
    expect(find.text('Week of 7 Dec so far · S\$50'), findsOneWidget);
  });

  testPhone('Year opens the newest year, and the arrows step back', (t) async {
    final app = appWithTrend();
    await app.pump(t);
    await t.tap(find.text('Year'));
    await t.pumpAndSettle();
    expect(find.text('S\$500 in 2026'), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);
    await t.tap(find.byTooltip('Show 2025'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('GET', '/api/v1/coach/earnings_trend')
          .last
          .queryParameters,
      {'period': '2025'},
    );
    expect(find.text('S\$500 in 2025'), findsOneWidget);
    expect(find.byTooltip('Show 2026'), findsOneWidget);
  });

  testPhone('touching the graph shows that point', (t) async {
    await appWithTrend().pump(t);
    final chart = find.byKey(const ValueKey('trend-chart'));
    await t.ensureVisible(chart);
    await t.pumpAndSettle();
    // The first point sits at the left of the plot.
    await t.tapAt(t.getTopLeft(chart) + const Offset(50, 60));
    await t.pump();
    expect(find.text('October 2026 · S\$476.28'), findsOneWidget);
  });

  testPhone('a screen reader reads each point', (t) async {
    final semantics = t.ensureSemantics();
    await appWithTrend().pump(t);
    expect(find.bySemanticsLabel('November 2026 · S\$500'), findsOneWidget);
    semantics.dispose();
  });

  testPhone('a failure says so, with Reload', (t) async {
    await appWithTrend(fail: true).pump(t);
    expect(find.text("Couldn't load your earnings."), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Reload'), findsOneWidget);
  });
}
