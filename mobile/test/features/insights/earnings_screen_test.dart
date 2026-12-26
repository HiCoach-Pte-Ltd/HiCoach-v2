import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/insights/earnings_models.dart';
import 'package:hi_coach/features/insights/lost_card.dart';
import 'package:hi_coach/features/insights/top_students_card.dart';
import 'package:material_ui/material_ui.dart'
    show AnimatedOpacity, IconButton, Size, Text, ValueKey;

import '../../support/chart_contrast.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart' show slow;
import '../home/earnings_trend_test.dart' show testPhone;
import '../home/home_screen_test.dart' show home, saturdayMorning;
import '../students/students_screen_test.dart' show loadAppFonts;

const _path = '/api/v1/coach/earnings';

/// A coach with a year behind them: December 2026, or the period asked for.
Map<String, dynamic> earnings([String? period]) {
  final json = readExample('coach_earnings')! as Map<String, dynamic>;
  const names = [
    ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
    ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  ];
  const earned = [980, 1120, 1340, 1010, 1480, 1390, 1620, 1210, 1550, 1760];
  (json['trend'] as Map)['points'] = [
    for (final (i, dollars) in [...earned, 1690, 1085].indexed)
      {
        'starts_on': '2026-01-01',
        'label': names[i],
        'long_label': '${names[i]} 2026',
        'cents': dollars * 100,
        'so_far': i == 11,
      },
  ];
  (json['trend'] as Map)
    ..['average_cents'] = 137700
    ..['average_line'] = r'S$1,377 a month on average';
  const weather = [93, 0, 47, 140, 93, 0, 0, 186, 93, 140, 279, 186];
  const student = [47, 93, 0, 93, 47, 140, 93, 0, 47, 93, 0, 93];
  json['average'] = {
    'columns': ['Last 3', 'All 11'],
    'rows': [
      {
        'label': 'Earned',
        'values': [r'S$1,667', r'S$1,377'],
      },
      {
        'label': 'Hours taught',
        'values': ['27', '23.5'],
      },
    ],
  };
  json['lost'] = {
    'title': r'Lost this month: S$279',
    'classes_line': "Group classes aren't counted here.",
    'months': [
      for (var i = 0; i < 12; i++)
        {
          'label': names[i],
          'long_label': '${names[i]} 2026',
          'cents': (weather[i] + student[i]) * 100,
          'by_reason': {
            'weather': weather[i] * 100,
            'student': student[i] * 100,
          },
        },
    ],
    'reasons': [
      {
        'key': 'weather',
        'label': 'Weather',
        'line': r'S$186',
        'note': 'This time counts even when the lesson is paid for.',
      },
      {'key': 'student', 'label': 'Student cancelled in time', 'line': r'S$93'},
    ],
    'lessons': [
      {
        'lesson_id': 'l1',
        'when': 'Tue 8 Dec, 5:00 pm',
        'learner_name': 'Marcus Tan',
        'reason': 'Weather',
        'line': r'S$186',
      },
      {
        'lesson_id': null,
        'when': 'Fri 4 Dec, 6:00 pm',
        'learner_name': 'Sarah Chen',
        'reason': 'Student cancelled in time',
        'line': r'S$93',
      },
    ],
  };
  Map<String, Object?> student5(String name, int cents, int percent) => {
    'name': name,
    'cents': cents,
    'line': 'S\$${cents ~/ 100}',
    'percent': percent,
  };
  ((json['top_students'] as Map)['earnings'] as Map)['rows'] = [
    student5('Lisa Moh', 31800, 30),
    student5('Marcus Tan', 24100, 22),
    student5('Priya Lim', 18600, 17),
    student5('Alex Tan', 13900, 13),
    student5('Wei Jie', 9300, 9),
  ];
  json['next_month'] = {
    'month': '2027-01',
    'title': r'January looks like S$1,944',
    'rows': [
      {'label': 'Weekly lessons', 'cents': 214314, 'line': r'S$2,143.14'},
      {'label': 'Students on holiday', 'cents': -19914, 'line': '−S\$199.14'},
    ],
    'note': 'Marcus is away for part of January.',
  };
  if (period == '2026-11') {
    json
      ..['period'] = '2026-11'
      ..['title'] = 'November 2026'
      ..['later'] = {'key': '2026-12', 'label': 'December 2026'}
      ..['headline'] = {
        'label': 'Earned in November 2026',
        'line': r'S$1,690',
        'more_line': null,
      }
      ..['next_month'] = null;
  } else if (period == '3m') {
    json
      ..['period'] = '3m'
      ..['title'] = 'Last 3 months'
      ..['earlier'] = null;
  }
  return json;
}

/// A coach who has earned nothing in any month.
Map<String, dynamic> nothingYet() {
  final json = earnings()
    ..['earlier'] = null
    ..['average'] = null
    ..['next_month'] = null
    ..['lost'] = {
      'title': 'Nothing lost this month',
      'classes_line': "Group classes aren't counted here.",
      'months': <Object?>[],
      'reasons': <Object?>[],
      'lessons': <Object?>[],
    };
  (json['trend'] as Map)['points'] = <Object?>[];
  return json;
}

/// The coach can ask for their travel, and gets the example's figures.
Map<String, dynamic> travelReply(RequestOptions o) => o.method == 'POST'
    ? readExample('coach_travel')! as Map<String, dynamic>
    : {
        'period': '2026-12',
        'ready': true,
        'line':
            'For December 2026. You can do this once a month, and the figures '
            'go when you close the app.',
        'figures': null,
      };

TestApp earningsApp({
  Map<String, dynamic>? page,
  Map<String, dynamic>? stats,
  Map<String, dynamic>? away,
  bool Function()? fail,
  ResponseBody Function(RequestOptions)? travel,
  ResponseBody Function(RequestOptions)? income,
  List<Override> overrides = const [],
}) => TestApp(
  overrides: overrides,
  token: 'tok',
  now: saturdayMorning,
  reply: (o) => switch ((o.method, o.path)) {
    (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
    (_, '/api/v1/coach/wallet') => jsonReply(200, readExample('coach_wallet')),
    (_, '/api/v1/coach/students_away') => jsonReply(
      200,
      away ?? readExample('coach_students_away'),
    ),
    (_, '/api/v1/coach/stats') => jsonReply(
      200,
      stats ?? readExample('coach_stats'),
    ),
    (
      _,
      '/api/v1/coach/income_statement' || '/api/v1/coach/income_statement/file',
    ) =>
      income?.call(o) ?? jsonReply(200, readExample('coach_income_statement')),
    (_, '/api/v1/coach/travel') =>
      travel?.call(o) ?? jsonReply(200, travelReply(o)),
    (_, '/api/v1/coach/home') => jsonReply(200, home()),
    (_, '/api/v1/coach/settings') => jsonReply(
      200,
      readExample('coach_settings'),
    ),
    ('GET', '/api/v1/coach/requests') => jsonReply(200, {
      'requests': <Object?>[],
    }),
    (_, _path) =>
      fail?.call() ?? false
          ? errorReply(500, 'server_error')
          : jsonReply(
              200,
              page ?? earnings(o.queryParameters['period'] as String?),
            ),
    _ => errorReply(404, 'not_found'),
  },
);

Future<void> open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await t.tap(find.byKey(const ValueKey('home-earnings')));
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  test('the example parses', () {
    final p = EarningsPage.fromJson(
      readExample('coach_earnings')! as Map<String, dynamic>,
    );
    expect(p.head.title, 'December 2026');
    expect(p.head.earlier!.key, '2026-11');
    expect(p.figures.first.value, '64%');
    expect(p.lost.months.last.byReason, {'coach': 7612});
    expect(p.everyoneElse!.name, 'Everyone else');
    expect(p.packages.single.size, 38);
  });

  test('a missing key is a FormatException', () {
    final json = earnings()..remove('lost');
    expect(() => EarningsPage.fromJson(json), throwsFormatException);
  });

  testPhone("Home's money opens this month's earnings", (t) async {
    final app = earningsApp();
    await open(t, app);
    expect(app.requestsTo('GET', _path).single.queryParameters, isEmpty);
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('Month to date'), findsOneWidget);
    expect(find.text(r'S$1,598.52'), findsOneWidget);
    expect(find.text(r'S$380.60 more expected'), findsOneWidget);
    expect(find.text('of open hours taken'), findsOneWidget);
    expect(find.text('Average of full months'), findsOneWidget);
    expect(find.text('23.5'), findsOneWidget);
    expect(find.text(r'January looks like S$1,944'), findsOneWidget);
    expect(find.text('Marcus is away for part of January.'), findsOneWidget);
    expect(
      find.text("Amounts are after HiCoach's fee, except what students paid."),
      findsOneWidget,
    );
    // It is the Wallet tab's second part; the first is the balance.
    await tap(t, find.text('Balance'));
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('Month to date'), findsNothing);
    await tap(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('wallet-parts')),
        matching: find.text('Earnings'),
      ),
    );
    expect(find.text('Month to date'), findsOneWidget);
  });

  testWidgets("Home's students open the rankings", (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await earningsApp().pump(t);
    await tap(t, find.text('See all rankings'));
    expect(
      t.getTopLeft(find.text('Your top students')).dy,
      inInclusiveRange(150, 350),
    );
  });

  testPhone('the arrow steps a month and the name offers the rest', (t) async {
    final app = earningsApp();
    await open(t, app);
    await tap(t, find.byTooltip('Show November 2026'));
    expect(find.text(r'S$1,690'), findsOneWidget);
    expect(find.textContaining('more expected'), findsNothing);
    expect(find.byTooltip('Show December 2026'), findsOneWidget);

    await tap(t, find.byKey(const ValueKey('earnings-period')));
    expect(find.text('All time'), findsOneWidget);
    await tap(t, find.text('Last 3 months'));
    expect(app.requestsTo('GET', _path).last.queryParameters, {'period': '3m'});
    expect(find.text('Last 3 months'), findsOneWidget);
    // No arrows to step with: the months run together.
    expect(
      t
          .widgetList<IconButton>(find.byType(IconButton))
          .where((b) => b.onPressed == null),
      hasLength(2),
    );
  });

  testPhone('the month before stays, faded, until the one picked is read; '
      'pulled down or tried again, that month is read', (t) async {
    var fail = false;
    final app = earningsApp(fail: () => fail);
    await open(t, app);
    double shown() => t
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.text('Month to date'),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(shown(), 1);
    final answer = slow(app);
    await t.tap(find.byTooltip('Show November 2026'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Month to date'), findsOneWidget);
    expect(shown(), 0.5);
    answer();
    await t.pumpAndSettle();
    expect(find.text(r'S$1,690'), findsOneWidget);

    Object? last() => app.requestsTo('GET', _path).last.queryParameters;
    int reads() => app.requestsTo('GET', _path).length;
    final before = reads();
    await t.fling(find.text(r'S$1,690'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(reads(), before + 1);
    expect(last(), {'period': '2026-11'});

    fail = true;
    await tap(t, find.byKey(const ValueKey('earnings-period')));
    await tap(t, find.text('Last 3 months'));
    expect(find.text("Couldn't load your earnings."), findsOneWidget);
    fail = false;
    await tap(t, find.text('Try again'));
    expect(last(), {'period': '3m'});
    expect(find.text('Last 3 months'), findsOneWidget);
    expect(find.text("Couldn't load your earnings."), findsNothing);
  });

  testPhone('a reason is picked out month by month, and a month read', (
    t,
  ) async {
    await open(t, earningsApp());
    expect(find.text(r'Lost this month: S$279'), findsOneWidget);
    expect(
      find.textContaining("month by month. Group classes aren't counted here."),
      findsOneWidget,
    );
    expect(find.text('All 12 months'), findsOneWidget);
    expect(find.text(r'Weather: S$1,257'), findsOneWidget);
    expect(find.text(r'All reasons: S$2,003'), findsOneWidget);
    // Why paid time counts as lost, only under the reason it is about.
    final why = find.text('This time counts even when the lesson is paid for.');
    expect(why, findsOneWidget);
    expect(paleFills(t, find.byType(LostCard)), isEmpty);

    await tap(t, find.byKey(const ValueKey('lost-reason-student')));
    expect(find.text(r'Student cancelled in time: S$746'), findsOneWidget);
    expect(why, findsNothing);

    await tap(t, find.byKey(const ValueKey('lost-bar-0')));
    expect(find.text('Jan 2026'), findsOneWidget);
    expect(find.text(r'Student cancelled in time: S$47'), findsOneWidget);
    expect(find.text(r'All reasons: S$140'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        r'Jan 2026: S$140 lost, S$47 to Student cancelled in time',
      ),
      findsOneWidget,
    );
    await tap(t, find.byKey(const ValueKey('lost-bar-0')));
    expect(find.text('All 12 months'), findsOneWidget);
  });

  testPhone('the lost lessons open under the reasons', (t) async {
    final app = earningsApp();
    await open(t, app);
    expect(find.text('Sarah Chen'), findsNothing);
    await tap(t, find.text('See the 2 lessons'));
    expect(find.text('Tue 8 Dec, 5:00 pm · Weather'), findsOneWidget);
    expect(find.text('Sarah Chen'), findsOneWidget);
    // A week left out before its lesson was made opens nothing.
    await tap(t, find.text('Sarah Chen'));
    expect(find.text('Hide the lessons'), findsOneWidget);
    await tap(t, find.text('Tue 8 Dec, 5:00 pm · Weather'));
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/l1'), isNotEmpty);
  });

  testPhone('top students as bars, a pie, by cancellations and packages', (
    t,
  ) async {
    final app = earningsApp();
    await open(t, app);
    final pie = find.byKey(const ValueKey('top-students-pie'));
    expect(find.text('What each student brought you'), findsOneWidget);
    expect(find.text(r'S$318'), findsOneWidget);
    expect(find.text('30%'), findsNothing);
    expect(pie, findsNothing);

    await tap(t, find.text('Pie'));
    expect(pie, findsOneWidget);
    expect(paleFills(t, find.byType(TopStudentsCard), tallest: 10), isEmpty);
    expect(find.text('30%'), findsOneWidget);
    expect(find.text('Everyone else'), findsOneWidget);
    expect(find.text(r'S$318'), findsNothing);

    await tap(t, find.text('Cancelled'));
    expect(find.text('1 of 5, 1 late'), findsOneWidget);
    expect(find.text('Students with 5 booked lessons or more'), findsOneWidget);
    expect(find.text('Pie'), findsNothing);

    await tap(t, find.text('Packages'));
    expect(find.text('38 days'), findsOneWidget);
    expect(find.text('Alex: 6 of 10 hours in 5 weeks'), findsOneWidget);

    // The pie stays picked while the app is open.
    await tap(t, find.byTooltip('Show November 2026'));
    expect(pie, findsOneWidget);
  });

  testPhone('a long name takes a second line, in the bars and in the pie', (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    const long = 'Muhammad Hafizuddin bin Abdul Rahman Al-Khatib';
    final page = earnings();
    final rows = ((page['top_students'] as Map)['earnings'] as Map)['rows'];
    ((rows as List)[1] as Map)['name'] = long;
    await open(t, earningsApp(page: page));
    void takesTwoLines() => expect(
      t.getSize(find.text(long)).height,
      2 * t.getSize(find.text('Lisa Moh')).height,
    );
    takesTwoLines();
    await tap(t, find.text('Pie'));
    takesTwoLines();
  });

  testPhone('two of one name say when their last lesson was, in the bars and '
      'in the pie', (t) async {
    final page = earnings();
    final rows = ((page['top_students'] as Map)['earnings'] as Map)['rows'];
    ((rows as List).first as Map)['note'] = 'Last lesson Sat 5 Dec';
    await open(t, earningsApp(page: page));
    expect(find.text('Last lesson Sat 5 Dec'), findsOneWidget);
    await tap(t, find.text('Pie'));
    expect(find.text('Last lesson Sat 5 Dec'), findsOneWidget);
  });

  testPhone('the pie draws for a name that starts with an emoji', (t) async {
    final page = earnings();
    final rows = ((page['top_students'] as Map)['earnings'] as Map)['rows'];
    ((rows as List)[0] as Map)['name'] = '🎾 Kai';
    await open(t, earningsApp(page: page));
    await tap(t, find.text('Pie'));
    expect(t.takeException(), isNull);
    expect(find.text('🎾 Kai'), findsOneWidget);
  });

  testPhone('a coach with nothing earned', (t) async {
    await open(t, earningsApp(page: nothingYet()));
    expect(find.text('No earnings yet'), findsOneWidget);
    expect(find.text('Nothing lost this month'), findsOneWidget);
    expect(
      find.textContaining("in time. Group classes aren't counted here."),
      findsOneWidget,
    );
    expect(find.text('Your top students'), findsNothing);
    expect(find.byKey(const ValueKey('lost-bars')), findsNothing);
  });

  testPhone('a failure can be tried again', (t) async {
    var fail = true;
    await open(t, earningsApp(fail: () => fail));
    expect(find.text("Couldn't load your earnings."), findsOneWidget);
    fail = false;
    await tap(t, find.text('Try again'));
    expect(find.text('Month to date'), findsOneWidget);
  });

  testWidgets('a narrow phone with large text fits', (t) async {
    t.view.physicalSize = const Size(390, 4200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, earningsApp());
    t.view.physicalSize = const Size(320, 4200);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await t.pumpAndSettle();
    await tap(t, find.text('Pie'));
    expect(t.takeException(), isNull);
  });

  testWidgets('with large text each average keeps the months it counts beside '
      'it', (t) async {
    t.view.physicalSize = const Size(320, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, earningsApp());
    final last3 = find.text('Last 3');
    final all11 = find.text('All 11');
    // Once for "Earned" and once for "Hours taught".
    expect(last3, findsNWidgets(2));
    expect(all11, findsNWidgets(2));
    // Beside its months, or right under them, and before the next.
    final tops = [
      for (final text in [
        last3.first,
        find.text(r'S$1,667'),
        all11.first,
        find.text(r'S$1,377'),
      ])
        t.getTopLeft(text).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(tops[2], greaterThan(tops[1]));
    expect(find.bySemanticsLabel(RegExp(r'^Earned, All 11: ')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets("a year of lost lessons: the months under the bars don't touch "
      'on a small phone with very large text', (t) async {
    t.view.physicalSize = const Size(320, 9000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.runAsync(loadAppFonts);
    await open(t, earningsApp());
    t.platformDispatcher.textScaleFactorTestValue = 2;
    await t.pumpAndSettle();
    final labels = [
      for (final e
          in find
              .descendant(
                of: find.byKey(const ValueKey('lost-bars')),
                matching: find.byType(Text),
              )
              .evaluate())
        t.getRect(find.byWidget(e.widget)),
    ];
    expect(labels.length, greaterThan(1));
    for (var i = 1; i < labels.length; i++) {
      expect(labels[i].left - labels[i - 1].right, greaterThan(4));
    }
  });

  testWidgets('on a computer it has two columns beside the menu', (t) async {
    t.view.physicalSize = const Size(1280, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await open(t, earningsApp());
    expect(
      t.getTopLeft(find.text('Your top students')).dx,
      greaterThan(t.getTopLeft(find.text('Month by month')).dx + 300),
    );
    await tap(t, find.text('Balance'));
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('Schedule'), findsOneWidget);
  });
}
