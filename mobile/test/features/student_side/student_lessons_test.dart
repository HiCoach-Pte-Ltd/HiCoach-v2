import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/format/sg_format.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/ink_band.dart';
import 'package:hi_coach/core/widgets/last_updated_strip.dart';
import 'package:hi_coach/core/widgets/status_chip.dart';
import 'package:hi_coach/features/student_side/agenda_card.dart';
import 'package:hi_coach/features/student_side/student_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/slow_answer.dart';
import '../../support/parse_example.dart';
import '../students/students_screen_test.dart' show loadAppFonts;
import '../../support/find_words.dart';

// Home, Lessons and a lesson's page for a student or parent, on the API's
// example answers (docs/api/examples/student_*.json).

const _homePath = '/api/v1/student/home';
const _lessonsPath = '/api/v1/student/lessons';
const _historyPath = '/api/v1/student/lessons/history';
const _colors = HiCoachColors.brand;

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// A card of the example's shape, with [changes].
Map<String, dynamic> _card(Map<String, dynamic> changes) => {
  ...(_example('lessons')['lessons'] as List).first as Map<String, dynamic>,
  ...changes,
};

class _FakeSharing implements Sharing {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// A parent's phone. [reply] answers first; the examples answer the rest.
TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  Sharing? sharing,
}) => TestApp(
  token: 'tok',
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  reply: (o) =>
      reply?.call(o) ??
      switch (o.path) {
        '/api/v1/me' => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        _homePath => jsonReply(200, _example('home')),
        _lessonsPath => jsonReply(200, _example('lessons')),
        _historyPath => jsonReply(200, _example('history')),
        _ when o.path.startsWith('$_lessonsPath/') => jsonReply(
          200,
          _example('lesson'),
        ),
        _ => errorReply(404, 'not_found'),
      },
);

/// Answers [path] with [body], and leaves the rest to the examples.
ResponseBody? Function(RequestOptions) _only(String path, Object body) =>
    (o) => o.path == path ? jsonReply(200, body) : null;

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  double height = 1600,
}) => testWidgets(name, (t) async {
  // Tall enough for the whole list, so nothing has to be scrolled to.
  t.view.physicalSize = Size(390, height);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

String _path(TestApp app) => app.container.read(routerProvider).state.uri.path;

Future<void> _open(WidgetTester t, TestApp app, String path) async {
  app.container.read(routerProvider).go(path);
  await t.pumpAndSettle();
}

Finder _cardOn(String day) =>
    find.ancestor(of: find.text(day), matching: find.byType(AgendaCardView));

Color? _blockOf(WidgetTester t, Finder card) => t
    .widget<Container>(
      find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('agenda-time-block')),
      ),
    )
    .color;

double _top(WidgetTester t, Finder f) => t.getTopLeft(f).dy;

void main() {
  testPhone('a card with few words keeps the length under the time', (t) async {
    final card = AgendaCard.fromJson({
      'kind': 'lesson',
      'id': 'l1',
      'state': 'booked',
      'day': 'Wed 23 Dec',
      'time': '6:00 pm',
      'length': '1 h',
      'title': 'Tennis with Daniel',
      'who': null,
      'place': null,
      'line': null,
      'status': null,
    });
    await t.pumpWidget(
      MaterialApp(
        theme: buildHiCoachTheme(),
        home: Align(alignment: Alignment.topLeft, child: AgendaCardView(card)),
      ),
    );
    final time = t.getBottomLeft(find.words('6:00 pm'));
    final length = t.getTopLeft(find.text('1 h'));
    expect(length.dx, time.dx);
    expect(length.dy, greaterThanOrEqualTo(time.dy));
  });

  group('Home', () {
    testPhone('shows the next lesson, what waits, and the coach', (t) async {
      final app = _app();
      await app.pump(t);
      expect(find.text('Hi Mei'), findsOneWidget);
      expect(find.text('Sat 12 Dec'), findsOneWidget);
      expect(find.text("Chloe's backhand with Daniel"), findsOneWidget);
      expect(_blockOf(t, _cardOn('Today')), _colors.emerald500);

      final names = [
        'Next lesson',
        'Waiting for you',
        'Waiting for your coach',
        'Your coach',
      ];
      for (final name in names) {
        expect(find.text(name), findsOneWidget);
      }
      for (var i = 1; i < names.length; i++) {
        expect(
          _top(t, find.text(names[i - 1])),
          lessThan(_top(t, find.text(names[i]))),
        );
      }
      expect(
        find.text(SgFormat.wholeDates('Move to Mon 14 Dec, 5:00 pm?')),
        findsOneWidget,
      );
      expect(find.text('Accept this lesson?'), findsOneWidget);
      // What is asked stands in the place's stead.
      expect(
        find.descendant(
          of: _cardOn('Sat 19 Dec'),
          matching: find.text('Condo court, East Coast'),
        ),
        findsNothing,
      );
      expect(_blockOf(t, _cardOn('Sat 19 Dec')), _colors.amberSoft);
      // The section's name already says who it waits for.
      expect(find.text('Waiting for Daniel'), findsNothing);
      expect(find.text('Daniel Reyes'), findsOneWidget);
      expect(find.text('3 h of credit until 1 Oct 2027'), findsOneWidget);
    });

    testPhone('tells someone new where to start', (t) async {
      final app = _app(
        reply: _only(_homePath, {
          ..._example('home'),
          'next_lesson': null,
          'waiting_for_you': [],
          'waiting_for_coach': [],
          'coaches': [],
        }),
      );
      await app.pump(t);
      expect(find.text('No lessons yet'), findsOneWidget);
      expect(
        find.text("Open your coach's link, or ask for one."),
        findsOneWidget,
      );
      expect(find.text('Next lesson'), findsNothing);
    });

    testPhone('says so when nothing is booked, and names two coaches', (
      t,
    ) async {
      final home = _example('home');
      final coach = (home['coaches'] as List).first as Map<String, dynamic>;
      final app = _app(
        reply: _only(_homePath, {
          ...home,
          'next_lesson': null,
          'waiting_for_you': [],
          'waiting_for_coach': [],
          'coaches': [
            coach,
            {
              ...coach,
              'name': 'Aisha Rahman',
              'photo_url': null,
              'credit_lines': [],
            },
          ],
        }),
      );
      await app.pump(t);
      expect(find.text('Nothing booked in the next 4 weeks.'), findsOneWidget);
      expect(find.text('Waiting for you'), findsNothing);
      expect(find.text('Your coaches'), findsOneWidget);
      expect(find.text('Aisha Rahman'), findsOneWidget);
    });

    testPhone('a coach who can\'t be booked now keeps their credit line, with '
        'the API\'s words in place of Book', (t) async {
      final home = _example('home');
      final coach = (home['coaches'] as List).first as Map<String, dynamic>;
      const closed = "This coach isn't taking bookings on HiCoach right now.";
      final app = _app(
        reply: _only(_homePath, {
          ...home,
          'coaches': [
            {...coach, 'closed_line': closed},
            {...coach, 'name': 'Aisha Rahman', 'credit_lines': <String>[]},
          ],
        }),
      );
      await app.pump(t);
      expect(find.text('3 h of credit until 1 Oct 2027'), findsOneWidget);
      expect(find.text(closed), findsOneWidget);
      // Only the coach who can be booked has the button.
      expect(find.widgetWithText(FilledButton, 'Book'), findsOneWidget);
      expect(find.bySemanticsLabel('Book Aisha Rahman'), findsOneWidget);
      expect(find.bySemanticsLabel('Book Daniel Reyes'), findsNothing);
    });

    testPhone("each button of a coach opens that coach's page, and says whose "
        'it is', (t) async {
      final home = _example('home');
      final coach = (home['coaches'] as List).first as Map<String, dynamic>;
      final app = _app(
        reply: _only(_homePath, {
          ...home,
          'coaches': [
            {...coach, 'review': null},
            {
              ...coach,
              'slug': 'aisha-rahman',
              'name': 'Aisha Rahman',
              'packages': {
                'label': 'Your packages',
                'api_path': '/api/v1/student/packages',
              },
              'review': {'label': 'Rate Aisha', 'slug': 'aisha-rahman'},
            },
          ],
        }),
      );
      await app.pump(t);
      // Daniel has no package to renew and no lesson to rate.
      expect(find.text('Your packages'), findsOneWidget);
      expect(find.textContaining('Rate '), findsOneWidget);
      for (final (button, page) in [
        ('Book Aisha Rahman', Routes.studentBook('aisha-rahman')),
        ('Message Aisha Rahman', Routes.studentChat('aisha-rahman')),
        ('Your packages, Aisha Rahman', Routes.studentPackages),
        ('Rate Aisha', Routes.studentReview('aisha-rahman')),
      ]) {
        expect(find.bySemanticsLabel(button), findsOneWidget, reason: button);
        await t.tap(find.bySemanticsLabel(button));
        await t.pumpAndSettle();
        expect(_path(app), page, reason: button);
        app.container.read(routerProvider).pop();
        await t.pumpAndSettle();
      }
    });

    testPhone('can try again, and keeps what it had when a refresh fails', (
      t,
    ) async {
      var up = false;
      var down = false;
      final app = _app(
        reply: (o) => switch (o.path) {
          _homePath when down => offline(o),
          _homePath when !up => errorReply(503, 'server_error'),
          _ => null,
        },
      );
      await app.pump(t);
      expect(find.text('Hi Mei'), findsOneWidget);
      expect(find.text("Couldn't load your lessons."), findsOneWidget);
      up = true;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Next lesson'), findsOneWidget);

      up = false;
      await t.fling(find.text('Next lesson'), const Offset(0, 500), 1500);
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _homePath), hasLength(3));
      expect(find.text('Daniel Reyes'), findsOneWidget);
      // What stays looks current, so the failure is said.
      expect(
        find.text("Couldn't refresh this page. Try again in a minute."),
        findsOneWidget,
      );
      // With no signal the strip says how old it is.
      down = true;
      await t.fling(find.text('Next lesson'), const Offset(0, 500), 1500);
      await t.pumpAndSettle();
      expect(find.text('Daniel Reyes'), findsOneWidget);
      expect(find.byType(LastUpdatedStrip), findsOneWidget);
    });

    testPhone('keeps the clock readable once the dark band has scrolled away', (
      t,
    ) async {
      t.view.padding = const FakeViewPadding(top: 47);
      final app = _app();
      await app.pump(t);
      SystemUiOverlayStyle shown() => t.binding.renderViews.first.debugLayer!
          .find<SystemUiOverlayStyle>(const Offset(10, 20))!;
      expect(shown(), lightStatusBar);
      await t.drag(find.text('Waiting for you'), const Offset(0, -400));
      await t.pumpAndSettle();
      expect(_top(t, find.text('Waiting for you')), lessThan(60));
      expect(shown(), lightStatusBar);
    }, height: 600);
  });

  group('Coming up', () {
    testPhone('puts what needs an answer first, however far off it is', (
      t,
    ) async {
      final app = _app(
        reply: _only(_lessonsPath, {
          'lessons': [
            for (final day in ['Sat 12 Dec', 'Sat 19 Dec', 'Sat 26 Dec'])
              _card({'id': day, 'day': day}),
            _card({
              'kind': 'lesson_link',
              'id': 'far',
              'state': 'waiting_for_you',
              'day': 'Sat 20 Mar',
              'line': 'Accept this lesson?',
            }),
          ],
        }),
      );
      await app.pump(t);
      await t.tap(find.text('Lessons'));
      await t.pumpAndSettle();
      expect(
        _top(t, find.text('Waiting for you')),
        lessThan(_top(t, find.text('Sat 20 Mar'))),
      );
      expect(
        _top(t, find.text('Sat 20 Mar')),
        lessThan(_top(t, find.text('By date'))),
      );
      expect(
        _top(t, find.text('By date')),
        lessThan(_top(t, find.text('Sat 12 Dec'))),
      );
      // Once, not in both places.
      expect(find.text('Sat 20 Mar'), findsOneWidget);
    });

    testPhone('lists the rest by date, each in its own colour', (t) async {
      final app = _app();
      await app.pump(t);
      await _open(t, app, Routes.studentLessons);
      final days = [
        'Sat 19 Dec',
        'Tue 22 Dec',
        'Today',
        'Wed 16 Dec',
        'Sat 26 Dec',
        'Sat 2 Jan',
      ];
      for (var i = 1; i < days.length; i++) {
        expect(
          _top(t, find.text(days[i - 1])),
          lessThan(_top(t, find.text(days[i]))),
        );
      }
      expect(_blockOf(t, _cardOn('Today')), _colors.emerald500);
      expect(_blockOf(t, _cardOn('Wed 16 Dec')), _colors.paper2);
      expect(_blockOf(t, _cardOn('Sat 26 Dec')), _colors.paper2);
      expect(_blockOf(t, _cardOn('Sat 2 Jan')), _colors.emerald50);
      expect(find.text('Waiting for Daniel'), findsOneWidget);
      expect(find.text('No lesson'), findsOneWidget);
      expect(
        find.text(SgFormat.wholeDates('Pick another time by Sat 23 Jan.')),
        findsOneWidget,
      );
    });

    testPhone('can try again, and pulled down it is read again', (t) async {
      var up = false;
      var day = 'Sat 19 Dec';
      final app = _app(
        reply: (o) => o.path != _lessonsPath
            ? null
            : up
            ? jsonReply(200, {
                'lessons': [
                  _card({'day': day}),
                ],
              })
            : errorReply(503, 'server_error'),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLessons);
      expect(find.text("Couldn't load your lessons."), findsOneWidget);
      up = true;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Sat 19 Dec'), findsOneWidget);
      day = 'Sun 20 Dec';
      await t.fling(find.text('Sat 19 Dec'), const Offset(0, 900), 1500);
      await t.pumpAndSettle();
      expect(find.text('Sun 20 Dec'), findsOneWidget);
      expect(find.text('Sat 19 Dec'), findsNothing);
    });

    testPhone('has no extra names when nothing needs an answer', (t) async {
      final app = _app(
        reply: _only(_lessonsPath, {
          'lessons': [_card({})],
        }),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLessons);
      expect(find.text('Waiting for you'), findsNothing);
      expect(find.text('By date'), findsNothing);
      expect(find.text('Today'), findsOneWidget);
    });

    testPhone("doesn't call a lesson the next one when one comes before it", (
      t,
    ) async {
      // Booked, but Lisa asked to move it: Home's next lesson is this one.
      final app = _app(
        reply: _only(_lessonsPath, {
          'lessons': [
            _card({
              'state': 'waiting_for_coach',
              'line': 'Asked to move to Sun 13 Dec, 7:00 am.',
              'status': 'Waiting for Daniel',
            }),
            _card({'id': 'later', 'day': 'Sat 19 Dec'}),
          ],
        }),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLessons);
      expect(_blockOf(t, _cardOn('Sat 19 Dec')), _colors.emerald50);
      // Nor the one that may still move.
      expect(_blockOf(t, _cardOn('Today')), _colors.paper2);
    });

    testPhone('says so when nothing is coming up', (t) async {
      final app = _app(reply: _only(_lessonsPath, {'lessons': []}));
      await app.pump(t);
      await _open(t, app, Routes.studentLessons);
      expect(find.text('Nothing coming up'), findsOneWidget);
      expect(
        find.text(
          "To book a lesson, tap Book on your coach's card on Home, or open "
          "your coach's link.",
        ),
        findsOneWidget,
      );
      expect(find.text('Find a coach'), findsNothing);
    });

    testPhone('with no coach at all, leads to Find a coach', (t) async {
      final app = _app(
        reply: (o) => switch (o.path) {
          _homePath => jsonReply(200, {
            ..._example('home'),
            'find_coach': {
              'title': 'No lessons yet',
              'line': "Find a coach, or open your coach's link.",
              'button': 'Find a coach',
            },
          }),
          _lessonsPath => jsonReply(200, {'lessons': <Object?>[]}),
          _ => null,
        },
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLessons);
      expect(
        find.text("Find a coach, or open your coach's link."),
        findsOneWidget,
      );
      await t.tap(find.text('Find a coach'));
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentFind);
    });

    testPhone('opens only what has a page in the app', (t) async {
      final app = _app();
      await app.pump(t);
      await _open(t, app, Routes.studentLessons);
      // The skipped week: not built yet.
      await t.tap(_cardOn('Sat 26 Dec'));
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentLessons);
      await t.tap(_cardOn('Sat 19 Dec'));
      await t.pumpAndSettle();
      expect(
        app.requestsTo(
          'GET',
          '$_lessonsPath/00000000-0000-4000-8000-000000000003',
        ),
        hasLength(1),
      );
      expect(find.words('Today, 11:00 am'), findsOneWidget);
    });
  });

  group('History', () {
    Future<TestApp> open(
      WidgetTester t, {
      ResponseBody? Function(RequestOptions)? reply,
    }) async {
      final app = _app(reply: reply);
      await app.pump(t);
      await _open(t, app, Routes.studentLessons);
      await t.tap(find.text('History'));
      await t.pumpAndSettle();
      return app;
    }

    testPhone('has each month with what its lessons cost', (t) async {
      final app = await open(t);
      expect(
        _top(t, find.text('December')),
        lessThan(_top(t, find.text('November'))),
      );
      for (final cost in ['S\$80', 'Cancelled', 'S\$50']) {
        expect(find.text(cost), findsOneWidget);
      }
      expect(find.text('Show more'), findsNothing);
      await t.tap(find.words('Wed 2 Dec, 8:00 pm'));
      await t.pumpAndSettle();
      expect(find.words('Today, 11:00 am'), findsOneWidget);
      // Back to the history, not to Coming up.
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentLessons);
      expect(find.text('December'), findsOneWidget);
    });

    testPhone('has what credit paid under the lesson, not beside it', (
      t,
    ) async {
      const back = 'Cancelled. 1 credit refunded, 10 left';
      Map<String, dynamic> row(String title, String cost) => {
        'id': null,
        'when': 'Wed 25 Nov, 8:00 am',
        'title': title,
        'who': 'Chloe',
        'cost': cost,
      };
      await open(
        t,
        reply: (o) => o.path != _historyPath
            ? null
            : jsonReply(200, {
                'months': [
                  {
                    'name': 'November',
                    'lessons': [
                      row('Short', 'S\$80'),
                      row('Long', back),
                      row('Credit', '1 credit used, 9 left'),
                    ],
                  },
                ],
                'next_page': null,
              }),
      );
      final when = t.getRect(find.words('Wed 25 Nov, 8:00 am').last);
      final cost = t.getRect(find.text(back));
      expect(cost.left, when.left);
      expect(t.getRect(find.text('1 credit used, 9 left')).left, when.left);
      expect(cost.top, greaterThan(t.getRect(find.text('Chloe').at(1)).top));
      expect(
        t.getRect(find.text('S\$80')).left,
        greaterThan(t.getRect(find.text('Chloe').first).right),
      );
    });

    testPhone('opens a class it was in, and nothing for one with no page', (
      t,
    ) async {
      Map<String, dynamic> row(String title, [Map<String, dynamic>? more]) => {
        'id': null,
        'when': 'Wed 25 Nov, 8:00 am',
        'title': title,
        'who': 'Chloe',
        'cost': 'S\$50',
        ...?more,
      };
      final app = await open(
        t,
        reply: (o) => o.path != _historyPath
            ? null
            : jsonReply(200, {
                'months': [
                  {
                    'name': 'November',
                    'lessons': [
                      row('Clinic', {'class_id': 'k1'}),
                      row('Given up', {'class_id': null}),
                      row('From an older server'),
                    ],
                  },
                ],
                'next_page': null,
              }),
      );
      for (final (title, opens) in [
        ('Clinic', true),
        ('Given up', false),
        ('From an older server', false),
      ]) {
        // The row is one stop of a screen reader, a button only if it opens.
        expect(
          t.getSemantics(find.text(title)),
          isSemantics(isButton: opens, hasTapAction: opens),
        );
      }
      for (final title in ['Given up', 'From an older server']) {
        await t.tap(find.text(title));
        await t.pumpAndSettle();
        expect(find.text('Clinic'), findsOneWidget);
      }
      await t.tap(find.text('Clinic'));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('GET', '/api/v1/student/group_classes/k1'),
        hasLength(1),
      );
    });

    testPhone('adds the next page, and says when it cannot', (t) async {
      Map<String, dynamic> row(String id, String when) => {
        'id': id,
        'when': when,
        'title': 'Tennis with Daniel',
        'who': 'Chloe',
        'cost': null,
      };
      var up = false;
      await open(
        t,
        reply: (o) {
          if (o.path != _historyPath) return null;
          if (o.queryParameters['page'] == '1') {
            return jsonReply(200, {
              'months': [
                {
                  'name': 'November',
                  'lessons': [row('a', 'Sat 28 Nov, 11:00 am')],
                },
              ],
              'next_page': 2,
            });
          }
          return up
              ? jsonReply(200, {
                  'months': [
                    {
                      'name': 'November',
                      'lessons': [
                        row('a', 'Sat 28 Nov, 11:00 am'),
                        row('b', 'Sat 21 Nov, 11:00 am'),
                      ],
                    },
                    {
                      'name': 'October',
                      'lessons': [row('c', 'Sat 31 Oct, 11:00 am')],
                    },
                  ],
                  'next_page': null,
                })
              : errorReply(429, 'slow_down');
        },
      );
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(find.text('test message for slow_down'), findsOneWidget);
      up = true;
      await t.tap(find.text('Show more'));
      await t.pumpAndSettle();
      expect(find.text('November'), findsOneWidget);
      expect(find.words('Sat 28 Nov, 11:00 am'), findsOneWidget);
      expect(find.words('Sat 21 Nov, 11:00 am'), findsOneWidget);
      expect(find.text('October'), findsOneWidget);
      expect(find.text('Show more'), findsNothing);
    });

    testPhone('Show more pressed twice asks once, and keeps both children of '
        'one class', (t) async {
      Map<String, dynamic> page(String who, int? next) => {
        'months': [
          {
            'name': 'November',
            'lessons': [
              {
                'id': null,
                'class_id': 'k1',
                'when': 'Wed 25 Nov, 8:00 am',
                'title': 'Clinic',
                'who': who,
                'cost': 'S\$50',
              },
            ],
          },
        ],
        'next_page': next,
      };
      final app = await open(
        t,
        reply: (o) => o.path != _historyPath
            ? null
            : jsonReply(
                200,
                o.queryParameters['page'] == '1'
                    ? page('Chloe', 2)
                    : page('Ethan', null),
              ),
      );
      final answer = slow(app);
      await t.tap(find.text('Show more'));
      await t.pump();
      await t.tap(find.text('Show more'), warnIfMissed: false);
      await t.pump();
      answer();
      await t.pumpAndSettle();
      expect(
        app
            .requestsTo('GET', _historyPath)
            .where((o) => o.queryParameters['page'] == '2'),
        hasLength(1),
      );
      expect(find.text('Chloe'), findsOneWidget);
      expect(find.text('Ethan'), findsOneWidget);
    });

    testPhone('an older page that comes after a pull-down which no longer '
        'leads to it is not added', (t) async {
      Map<String, dynamic> page(String when, int? next) => {
        'months': [
          {
            'name': 'November',
            'lessons': [
              {
                'id': when,
                'when': when,
                'title': 'Tennis with Daniel',
                'who': 'Chloe',
                'cost': null,
              },
            ],
          },
        ],
        'next_page': next,
      };
      var pulled = false;
      final app = await open(
        t,
        reply: (o) => o.path != _historyPath
            ? null
            : jsonReply(
                200,
                o.queryParameters['page'] == '1'
                    ? page('Sat 28 Nov, 11:00 am', pulled ? null : 2)
                    : page('Sat 21 Nov, 11:00 am', null),
              ),
      );
      final older = slow(app);
      await t.tap(find.text('Show more'));
      await t.pump(const Duration(milliseconds: 100));
      expect(app.requestsTo('GET', _historyPath), hasLength(2));
      app.adapter.hold = null;
      pulled = true;
      await t.fling(find.text('November'), const Offset(0, 900), 1500);
      await t.pumpAndSettle();
      expect(find.text('Show more'), findsNothing);
      older();
      await t.pumpAndSettle();
      expect(find.words('Sat 28 Nov, 11:00 am'), findsOneWidget);
      expect(find.words('Sat 21 Nov, 11:00 am'), findsNothing);
    });

    testPhone('can try again, and pulled down it is read again', (t) async {
      var up = false;
      var when = 'Sat 21 Nov, 11:00 am';
      await open(
        t,
        reply: (o) => o.path != _historyPath
            ? null
            : up
            ? jsonReply(200, {
                'months': [
                  {
                    'name': 'November',
                    'lessons': [
                      {
                        'id': when,
                        'when': when,
                        'title': 'Tennis with Daniel',
                        'who': 'Chloe',
                        'cost': null,
                      },
                    ],
                  },
                ],
                'next_page': null,
              })
            : errorReply(503, 'server_error'),
      );
      expect(find.text("Couldn't load your history."), findsOneWidget);
      up = true;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.words(when), findsOneWidget);
      final before = when;
      when = 'Sat 28 Nov, 11:00 am';
      await t.fling(find.text('November'), const Offset(0, 900), 1500);
      await t.pumpAndSettle();
      expect(find.words(when), findsOneWidget);
      expect(find.words(before), findsNothing);
    });

    testPhone('says so when there is none', (t) async {
      await open(
        t,
        reply: _only(_historyPath, {'months': [], 'next_page': null}),
      );
      expect(find.text('No past lessons'), findsOneWidget);
    });
  });

  group("A lesson's page", () {
    testPhone('says what it is, and opens the map', (t) async {
      final sharing = _FakeSharing();
      final app = _app(sharing: sharing);
      await app.pump(t);
      await t.tap(find.text("Chloe's backhand with Daniel"));
      await t.pumpAndSettle();
      expect(find.text('Booked'), findsOneWidget);
      expect(
        find.words("Chloe's backhand with Daniel\nChloe, 1 h"),
        findsOneWidget,
      );
      for (final text in [
        'Every Saturday',
        'You book it',
        '1 h of credit',
        'From Daniel',
        'From you',
        'Move lesson',
        'Cancel lesson',
      ]) {
        expect(find.words(text), findsOneWidget);
      }
      await t.tap(
        find.textContaining('Condo court, East Coast', findRichText: true),
      );
      await t.pumpAndSettle();
      expect(sharing.opened.single.host, 'www.google.com');
      expect(
        t.getSemantics(find.text('Place')),
        isSemantics(isButton: true, hint: 'Opens Google Maps'),
      );
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentHome);
    });

    testPhone('that was cancelled offers no change', (t) async {
      const id = 'gone';
      final app = _app(
        reply: _only('$_lessonsPath/$id', {
          ..._example('lesson'),
          'status': 'Cancelled',
          'tone': 'cancelled',
          'booked': false,
          'lines': ['Daniel cancelled this lesson.'],
          'notes': [],
          'buttons': {
            'move': null,
            'cancel': null,
            'take_back': null,
            'no_moves_line': null,
          },
        }),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson(id));
      // The status is a chip in its own colour, as on hicoach.app.
      expect(
        find.descendant(
          of: find.byType(HcStatusChip),
          matching: find.text('Cancelled'),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(StatusChipKind.cancelled.icon), findsOneWidget);
      expect(find.text('Daniel cancelled this lesson.'), findsOneWidget);
      expect(find.text('Cancel lesson'), findsNothing);
      expect(find.text('Move lesson'), findsNothing);
      // Opened by its address: Back goes to Lessons.
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentLessons);
    });

    for (final (tone, kind) in [
      ('booked', StatusChipKind.confirmed),
      ('waiting', StatusChipKind.waitingForConfirmation),
      ('ask', StatusChipKind.waitingForYou),
      ('stopped', StatusChipKind.stoppedByWeather),
    ]) {
      testPhone('draws its status as "$tone"', (t) async {
        final app = _app(
          reply: _only('$_lessonsPath/l1', {
            ..._example('lesson'),
            'tone': tone,
          }),
        );
        await app.pump(t);
        await _open(t, app, Routes.studentLesson('l1'));
        expect(t.widget<HcStatusChip>(find.byType(HcStatusChip)).kind, kind);
      });
    }

    testPhone(
      '"Pick another time" opens the times over it, and an older server '
      'sends none',
      (t) async {
        final app = _app(
          reply: (o) => switch (o.path) {
            '$_lessonsPath/declined' => jsonReply(200, {
              ..._example('lesson'),
              'other_times': {
                'label': 'Pick another time',
                'address': Routes.studentBook('daniel-reyes'),
              },
            }),
            '$_lessonsPath/older' => jsonReply(
              200,
              _example('lesson')..remove('other_times'),
            ),
            _ => null,
          },
        );
        await app.pump(t);
        await _open(t, app, Routes.studentLesson('declined'));
        await t.tap(find.text('Pick another time'));
        await t.pumpAndSettle();
        expect(_path(app), Routes.studentBook('daniel-reyes'));
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        expect(_path(app), Routes.studentLesson('declined'));

        await _open(t, app, Routes.studentLesson('older'));
        expect(find.text('Move lesson'), findsOneWidget);
        expect(find.text('Pick another time'), findsNothing);
      },
    );

    testPhone('says a payment needs the person, with its button', (t) async {
      final app = _app(
        reply: _only('$_lessonsPath/pay', {
          ..._example('lesson'),
          'alerts': ['Your bank wants you to approve the payment.'],
          'approve': {
            'label': 'Approve the payment',
            'api_path': '/api/v1/student/payments/lessons/pay',
          },
        }),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson('pay'));
      expect(
        find.text('Your bank wants you to approve the payment.'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(FilledButton, 'Approve the payment'),
        findsOneWidget,
      );
      expect(find.textContaining('hicoach.app'), findsNothing);
    });

    testPhone('a lost hold beside another alert has its button, and is gone '
        'once it is fixed', (t) async {
      const lost =
          "We can't hold the payment for this lesson any more. Daniel is "
          'still teaching it. Fix it now, or your card is tried again when '
          'the lesson ends.';
      const card =
          'This lesson is cancelled if there is no card for it by Mon 14 Dec, '
          '10:00 am.';
      var fixed = false;
      final app = _app(
        reply: (o) => switch (o.path) {
          '$_lessonsPath/pay' => jsonReply(200, {
            ..._example('lesson'),
            'alerts': [
              if (!fixed) ...[lost, card],
            ],
            'approve': fixed
                ? null
                : {
                    'label': 'Fix the payment',
                    'api_path': '/api/v1/student/payments/lessons/pay',
                  },
          }),
          '/api/v1/student/payments/lessons/pay' => jsonReply(
            200,
            _example('payment'),
          ),
          _ => null,
        },
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson('pay'));
      expect(find.text(lost), findsOneWidget);
      expect(find.text(SgFormat.wholeTimes(card)), findsOneWidget);
      await t.tap(find.text('Fix the payment'));
      await t.pumpAndSettle();
      expect(_path(app), '/my/payments/lessons/pay');
      fixed = true;
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentLesson('pay'));
      expect(find.text(lost), findsNothing);
      expect(find.text('Fix the payment'), findsNothing);
    });

    testPhone('a lesson still owed for has the button to "Your card"', (
      t,
    ) async {
      final app = _app(
        reply: _only('$_lessonsPath/owed', {
          ..._example('lesson'),
          'alerts': ["This lesson isn't paid yet: your card was declined."],
          'approve': {
            'label': "See what's owed",
            'api_path': '/api/v1/student/card',
          },
        }),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson('owed'));
      await t.tap(find.text("See what's owed"));
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentCard);
    });

    testPhone('a payment approved is no longer asked for on coming back, with '
        'one button for two alerts', (t) async {
      const alerts = [
        'Your bank wants you to approve the payment.',
        'Approve it by Fri 11 Dec, 11:00 am, or the lesson is cancelled.',
      ];
      var approved = false;
      final app = _app(
        reply: (o) => o.path == '$_lessonsPath/pay' && !approved
            ? jsonReply(200, {
                ..._example('lesson'),
                'alerts': alerts,
                'approve': {
                  'label': 'Approve the payment',
                  'api_path': '/api/v1/student/payments/lessons/pay',
                },
              })
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson('pay'));
      final button = find.text('Approve the payment');
      expect(button, findsOneWidget);
      expect(_top(t, button), greaterThan(_top(t, find.words(alerts.last))));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentLessonPayment('pay'));
      approved = true;
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentLesson('pay'));
      expect(find.text(alerts.first), findsNothing);
      expect(button, findsNothing);
    });

    testPhone("beside the coach's request, the payment's button is on Paper: "
        'Accept stays the Emerald one', (t) async {
      final app = _app(
        reply: _only('$_lessonsPath/pay', {
          ..._example('lesson'),
          'alerts': ['Your bank wants you to approve the payment.'],
          'approve': {
            'label': 'Approve the payment',
            'api_path': '/api/v1/student/payments/lessons/pay',
          },
          'coach_request': {
            'id': 'r1',
            'title': 'Daniel asks to move this lesson',
            'lines': ['Moving a lesson is free.'],
            'choices': [
              {
                'starts_at': '2026-12-13T09:00:00.000+08:00',
                'free': true,
                'label': 'Accept',
              },
            ],
            'decline_label': 'Decline',
          },
        }),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson('pay'));
      expect(
        find.widgetWithText(OutlinedButton, 'Approve the payment'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Accept'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
    });

    testPhone("gone when it is pulled down says so, not to try again", (
      t,
    ) async {
      var gone = false;
      final app = _app(
        reply: (o) => o.path != '$_lessonsPath/left'
            ? null
            : gone
            ? errorReply(404, 'not_found')
            : jsonReply(200, _example('lesson')),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson('left'));
      gone = true;
      await t.fling(find.text('Place'), const Offset(0, 500), 1500);
      await t.pumpAndSettle();
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(find.textContaining('Try again in a minute'), findsNothing);
    });

    testPhone('that is not theirs shows no lesson', (t) async {
      final app = _app(
        reply: (o) => o.path == '$_lessonsPath/other'
            ? errorReply(404, 'not_found')
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson('other'));
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.byTooltip('Back'), findsOneWidget);
      await t.tap(find.text('Go to your lessons'));
      await t.pumpAndSettle();
      expect(find.text('History'), findsOneWidget);
    });
  });

  testPhone('every screen fits a small phone with large text', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = _app();
    await app.pump(t);
    expect(t.takeException(), isNull);
    await _open(t, app, Routes.studentLessons);
    expect(t.takeException(), isNull);
    await t.tap(find.text('History'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await _open(t, app, Routes.studentLesson('x'));
    expect(t.takeException(), isNull);
  });

  // In the app's own fonts: the widest date there is, on both phone widths, up
  // to the largest text that keeps the time beside the lesson, and past it.
  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.2, 1.3, 2.0]) {
      testWidgets('a card breaks no date or time on ${width.toInt()}px at '
          '${scale}x text', (t) async {
        await t.runAsync(loadAppFonts);
        t.view.physicalSize = Size(width, 1600);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        const day = 'Wed 26 May';
        const lines = [
          'Pick another time by $day.',
          'Asked to move to $day, 10:00 pm.',
          'Instead of $day.',
        ];
        final app = _app(
          reply: _only(_lessonsPath, {
            'lessons': [
              for (final (i, line) in lines.indexed)
                _card({
                  'id': '$i',
                  'day': day,
                  'time': '10:00 pm',
                  'line': line,
                }),
            ],
          }),
        );
        await app.pump(t);
        await _open(t, app, Routes.studentLessons);
        var checked = 0;
        for (final text in t.renderObjectList<RenderParagraph>(
          find.descendant(
            of: find.byType(AgendaCardView),
            matching: find.byType(RichText),
          ),
        )) {
          final words = text.text.toPlainText();
          for (final part in RegExp(
            r'Wed\s26\sMay|10:00\spm',
          ).allMatches(words)) {
            final boxes = text.getBoxesForSelection(
              TextSelection(baseOffset: part.start, extentOffset: part.end),
            );
            expect(
              {for (final box in boxes) box.top},
              hasLength(1),
              reason: words,
            );
            checked++;
          }
        }
        // The day and time of each card, and the four in the sentences.
        expect(checked, 10);
      });
    }
  }

  test('a state the app does not know is refused, not guessed', () {
    expect(
      () => AgendaCard.fromJson(_card({'state': 'paused'})),
      throwsFormatException,
    );
  });
}
