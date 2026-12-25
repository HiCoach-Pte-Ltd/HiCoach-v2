import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/insights/students_away_models.dart';
import 'package:material_ui/material_ui.dart' show Size, Text, ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/word_split.dart';
import '../home/earnings_trend_test.dart' show testPhone;
import '../students/students_screen_test.dart' show loadAppFonts;
import 'earnings_screen_test.dart' show earningsApp, open, tap;

const _path = '/api/v1/coach/students_away';

Map<String, dynamic> awayJson() =>
    readExample('coach_students_away')! as Map<String, dynamic>;

/// From Home to Students away, by way of Earnings' next month.
Future<void> openAway(WidgetTester t, TestApp app) async {
  await open(t, app);
  await tap(t, find.text('See who is away'));
}

String _line(WidgetTester t) =>
    t.widget<Text>(find.byKey(const ValueKey('away-line'))).data!;

Map<String, dynamic> _week(Map<String, dynamic> json, int i) =>
    (json['weeks'] as List)[i] as Map<String, dynamic>;

void main() {
  test('the example parses', () {
    final p = StudentsAway.fromJson(awayJson());
    expect(p.head.title, 'December 2026');
    expect(p.line, r'-S$685.08');
    expect(p.quietest!.startsOn, p.selected);
    expect(p.weeks.map((w) => w.line), [
      'None',
      'None',
      r'-S$152',
      r'-S$304',
      r'-S$381',
    ]);
    final boxingDay = p.weeks[3].days[5];
    expect((boxingDay.level, boxingDay.students), (2, 2));
    expect(p.weeks.last.days.last.faded, isTrue);
  });

  test('a missing key or an unknown tone is a FormatException', () {
    expect(
      () => StudentsAway.fromJson(awayJson()..remove('weeks')),
      throwsFormatException,
    );
    final json = awayJson();
    _week(json, 0)['tone'] = 'busy';
    expect(() => StudentsAway.fromJson(json), throwsFormatException);
  });

  testPhone('it opens on the quietest week, from Earnings', (t) async {
    final app = earningsApp();
    await openAway(t, app);
    expect(app.requestsTo('GET', _path).single.queryParameters, {
      'period': '2027-01',
    });
    expect(find.text('Lost to holidays in December'), findsOneWidget);
    expect(find.text(r'-S$685.08'), findsOneWidget);
    expect(find.text('9 lessons, 5 students'), findsOneWidget);
    expect(find.text('28 Dec to 3 Jan'), findsNWidgets(2));
    expect(_line(t), r'S$380.60 less than usual');
    expect(find.text('24 to 31 Dec'), findsOneWidget);
    expect(find.text('Still on'), findsOneWidget);
    expect(find.text('8 lessons'), findsOneWidget);
  });

  testPhone('a day shows only who misses a lesson then', (t) async {
    await openAway(t, earningsApp());
    // Alex is away on Friday the 18th too, but has no lesson then.
    await tap(t, find.byKey(const ValueKey('away-2026-12-18')));
    expect(find.text('Friday 18 December'), findsOneWidget);
    expect(_line(t), 'Nothing lost');
    expect(find.text('Alex Tan'), findsNothing);
    await tap(t, find.byKey(const ValueKey('away-2026-12-17')));
    expect(_line(t), r'S$76.12 less than usual');
    expect(find.text('Alex Tan'), findsOneWidget);
    expect(find.text('Still on'), findsNothing);
    expect(
      find.bySemanticsLabel(
        'Saturday 26 December, 2 students miss a lesson, '
        r'S$152.24 less than usual',
      ),
      findsOneWidget,
    );
    await tap(t, find.byKey(const ValueKey('away-week-2026-12-21')));
    expect(_line(t), r'S$304.48 less than usual');
    await tap(t, find.byKey(const ValueKey('away-quietest')));
    expect(_line(t), r'S$380.60 less than usual');
  });

  testPhone('Take time off opens the holiday with its dates', (t) async {
    final app = earningsApp();
    await openAway(t, app);
    await tap(t, find.text('Take time off'));
    expect(find.text('Set a holiday'), findsOneWidget);
    expect(find.text('· 7 days'), findsOneWidget);
    expect(
      app
          .requestsTo('GET', '/api/v1/coach/holidays/preview')
          .single
          .queryParameters,
      {'starts_on': '2026-12-28', 'ends_on': '2027-01-03'},
    );
    await tap(t, find.byTooltip('Back'));
    // Read again: a holiday may have been set.
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  testPhone('the arrows show another month', (t) async {
    final app = earningsApp();
    await openAway(t, app);
    await tap(t, find.byTooltip('Show January 2027'));
    expect(app.requestsTo('GET', _path).last.queryParameters, {
      'period': '2027-01',
    });
  });

  testPhone('a notice about another month shows it on the open page', (
    t,
  ) async {
    final app = earningsApp();
    await openAway(t, app);
    app.container.read(routerProvider).go(Routes.studentsAwayIn('2027-03'));
    await t.pumpAndSettle();
    app.container.read(routerProvider).go(Routes.studentsAwayIn('2027-04'));
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _path).last.queryParameters, {
      'period': '2027-04',
    });
  });

  testPhone('nothing lost reads as good news, and a holiday of your own', (
    t,
  ) async {
    final json = awayJson()
      ..['quietest'] = null
      ..['selected'] = '2026-11-30'
      ..['summary'] = {
        'label': 'Lost to holidays in December',
        'tone': 'none',
        'line': 'Nothing lost',
        'note': 'No student is missing a lesson.',
      };
    final week = _week(json, 1)
      ..['tone'] = 'holiday'
      ..['line'] = 'Away';
    (week['detail'] as Map)['note'] = "You're on holiday.";
    for (final day in week['days'] as List) {
      (day as Map)['tone'] = 'holiday';
    }
    await openAway(t, earningsApp(away: json));
    expect(find.text('Nothing lost'), findsNWidgets(3));
    expect(find.text('Quietest week'), findsNothing);
    expect(find.text('Your holiday'), findsOneWidget);
    await tap(t, find.text('Away'));
    expect(find.text("You're on holiday."), findsOneWidget);
  });

  testWidgets('"Nothing lost" keeps its words whole at 320 with text at 200%', (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    t.view.physicalSize = const Size(390, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final json = awayJson()
      ..['quietest'] = null
      ..['summary'] = {
        'label': 'Lost to holidays in December',
        'tone': 'none',
        'line': 'Nothing lost',
        'note': 'No student is missing a lesson.',
      };
    await openAway(t, earningsApp(away: json));
    t.view.physicalSize = const Size(320, 6000);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    await t.pumpAndSettle();
    expect(brokenWords(t), isEmpty);
  });

  testWidgets('a narrow phone with large text fits', (t) async {
    t.view.physicalSize = const Size(390, 4200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await openAway(t, earningsApp());
    t.view.physicalSize = const Size(320, 4200);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('on a computer the calendar has the detail beside it', (t) async {
    t.view.physicalSize = const Size(1280, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await openAway(t, earningsApp());
    expect(
      t.getTopLeft(find.text('Still on')).dx,
      greaterThan(
        t.getTopRight(find.byKey(const ValueKey('away-2026-12-20'))).dx,
      ),
    );
    expect(find.text('Schedule'), findsOneWidget);
  });
}
