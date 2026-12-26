import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';

// "Holidays" in the app (piece A9, 3), on the API's example answers
// (docs/api/examples/student_holidays.json, student_holiday_preview.json and
// student_holiday_change_preview.json). Sat 12 Dec 2026: Lisa pays for her
// daughter Chloe's Saturday lessons with Daniel; Chloe is away Sat 19 Dec to
// Sat 9 Jan. The app shows the server's words and sends back what its review
// says to send.

const _path = '/api/v1/student/holidays';
const _id = '00000000-0000-4000-8000-000000000501';
const _chloe = '00000000-0000-4000-8000-000000000104';
const _me = 'lisa-own';
const _datesRefusal =
    'Pick a first and last day that are today or later, with the last day '
    'not before the first.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

Map<String, dynamic> get _screen => _example('holidays');

Map<String, dynamic> get _holiday =>
    (_screen['holidays'] as List).first as Map<String, dynamic>;

Map<String, dynamic> _screenWith(List<Map<String, dynamic>> holidays) => {
  ..._screen,
  'holidays': holidays,
  'none_line': holidays.isEmpty ? 'No holidays set' : null,
  'none_hint': holidays.isEmpty
      ? 'Away soon? Add the first and last day below, and you see what it '
            'changes before anything is set.'
      : null,
};

Map<String, dynamic> get _none => _screenWith([]);

/// Lisa with lessons of her own: she ticks who is away.
Map<String, dynamic> _askingWho(Map<String, dynamic> screen) => {
  ...screen,
  'add': {
    ...(screen['add'] as Map<String, dynamic>),
    'ask_who': true,
    'people': [
      {'id': _me, 'name': 'Me', 'ticked': true},
      {'id': _chloe, 'name': 'Chloe', 'ticked': true},
    ],
  },
};

Map<String, dynamic> get _removePreview => {
  ..._example('holiday_change_preview'),
  'title': "Remove Chloe's holiday?",
  'intro_lines': ['Sat 19 Dec – Sat 9 Jan.'],
  'lines': [
    for (final day in ['Sat 19 Dec', 'Sat 2 Jan', 'Sat 9 Jan'])
      {
        'title': '$day, 11:00 am with Daniel, for Chloe',
        'detail': 'Back on.',
        'charged': false,
      },
  ],
  'rejoins': <Object>[],
  'button': 'Remove holiday',
  'removing': true,
  'starts_on': null,
  'ends_on': null,
};

ResponseBody _refused(int status, String code, String message) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message},
    });

/// Lisa's phone, signed in, on the student side. [reply] answers first;
/// [screen] is what Holidays reads each time.
TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  Map<String, dynamic> Function()? screen,
  Sharing? sharing,
}) => TestApp(
  token: 'tok',
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  reply: (o) =>
      reply?.call(o) ??
      switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
        ('GET', '/api/v1/student/account') => jsonReply(
          200,
          _example('account'),
        ),
        ('GET', _path) => jsonReply(200, screen?.call() ?? _screen),
        ('GET', '$_path/preview') => jsonReply(
          200,
          _example('holiday_preview'),
        ),
        ('POST', _path) => jsonReply(201, {
          'notice':
              'Your holiday, Sat 19 Dec – Sat 9 Jan, is set. Daniel has been '
              'told.',
          'screen': _screen,
        }),
        ('GET', '$_path/$_id/change_preview') => jsonReply(
          200,
          o.queryParameters.isEmpty
              ? _removePreview
              : _example('holiday_change_preview'),
        ),
        ('PATCH', '$_path/$_id') => jsonReply(200, {
          'notice':
              'The holiday is now Sat 19 – Sat 26 Dec. 2 weekly lessons are '
              'back on. Daniel has been told.',
          'screen': _screenWith([
            {
              ..._holiday,
              'dates': 'Sat 19 – Sat 26 Dec',
              'ends_on': '2026-12-26',
            },
          ]),
        }),
        ('DELETE', '$_path/$_id') => jsonReply(200, {
          'notice':
              'The holiday is removed. 3 weekly lessons are back on. Daniel '
              'has been told.',
          'screen': _none,
        }),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 3200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

GoRouter _router(TestApp app) => app.container.read(routerProvider);

String _at(TestApp app) => _router(app).state.uri.path;

/// Holidays, opened over Account as its row does.
Future<TestApp> _onHolidays(WidgetTester t, TestApp app) async {
  await app.pump(t);
  _router(app).go(Routes.studentAccount);
  await t.pumpAndSettle();
  _router(app).push(Routes.studentHolidays);
  await t.pumpAndSettle();
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  // Large text pushes the form past what the list has built yet.
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// A day of the month shown, by what a screen reader hears.
Finder _day(String label) => find.bySemanticsLabel(label);

Future<void> _pickDays(WidgetTester t, String first, String last) async {
  await _tap(t, _day(first));
  await _tap(t, _day(last));
}

Finder _card(String id) => find.byKey(ValueKey('holiday-$id'));

Finder _inCard(Finder f) => find.descendant(of: _card(_id), matching: f);

Finder get _see => find.widgetWithText(FilledButton, 'See what it changes');

Finder get _sheet => find.byType(BottomSheet);

Finder _inSheet(Finder f) => find.descendant(of: _sheet, matching: f);

/// The picked days as the form shows them, under "First day away" and
/// "Last day away".
void _expectDays(String first, String last) {
  expect(find.text('First day away'), findsOneWidget);
  expect(find.text(first), findsOneWidget, reason: 'first day');
  expect(find.text(last), findsWidgets, reason: 'last day');
}

void main() {
  testPhone('shows Chloe\'s holiday with Change dates and Remove holiday, '
      'and "Add a holiday" without asking who', (t) async {
    await _onHolidays(t, _app());
    for (final text in [
      'Holidays',
      _screen['intro'] as String,
      'Sat 19 Dec – Sat 9 Jan',
      'Add a holiday',
      'First day away',
      'Last day away',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(_inCard(find.text('Chloe')), findsOneWidget);
    expect(_inCard(find.text('Change dates')), findsOneWidget);
    expect(_inCard(find.text('Remove holiday')), findsOneWidget);
    expect(find.text('No holidays set'), findsNothing);
    // Chloe is the only one who can be away, so nobody is asked.
    expect(find.text('Who is away?'), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(_see, findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testPhone('a holiday Daniel set says so', (t) async {
    const line = 'Set by Daniel Reyes, for lessons with Daniel only.';
    await _onHolidays(
      t,
      _app(
        screen: () => _screenWith([
          {..._holiday, 'set_by_line': line},
        ]),
      ),
    );
    expect(_inCard(find.text(line)), findsOneWidget);
  });

  testPhone('with none, says so in the server\'s words, with the form', (
    t,
  ) async {
    await _onHolidays(t, _app(screen: () => _none));
    expect(find.text('No holidays set'), findsOneWidget);
    expect(find.text(_none['none_hint'] as String), findsOneWidget);
    expect(_card(_id), findsNothing);
    expect(find.text('Add a holiday'), findsOneWidget);
    expect(find.text('Find a coach'), findsNothing);
  });

  testPhone(
    'with nobody to set one for, says why, has no form and finds a coach',
    (t) async {
      const nobody =
          'A holiday is for lessons you have booked. Book a lesson first.';
      final app = _app(
        screen: () => {
          ..._none,
          'none_hint': null,
          'nobody_line': nobody,
          'add': null,
        },
      );
      await _onHolidays(t, app);
      expect(find.text(nobody), findsOneWidget);
      expect(find.text('Add a holiday'), findsNothing);
      expect(_see, findsNothing);
      await t.tap(find.text('Find a coach'));
      await t.pumpAndSettle();
      expect(_router(app).state.uri.path, Routes.studentFind);
    },
  );

  testPhone('shows the wait, then the screen', (t) async {
    final answer = Completer<void>();
    final app = _app();
    await app.pump(t);
    _router(app).go(Routes.studentAccount);
    await t.pumpAndSettle();
    app.adapter.hold = answer.future;
    _router(app).push(Routes.studentHolidays);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(find.text('Sat 19 Dec – Sat 9 Jan'), findsOneWidget);
  });

  testPhone('says when it could not load, and tries again', (t) async {
    var fail = true;
    final app = await _onHolidays(
      t,
      _app(
        reply: (o) => o.method == 'GET' && o.path == _path && fail
            ? errorReply(500, 'server_error')
            : null,
      ),
    );
    expect(find.text("Couldn't load your holidays."), findsOneWidget);
    fail = false;
    await _tap(t, find.text('Try again'));
    expect(find.text("Couldn't load your holidays."), findsNothing);
    expect(find.text('Sat 19 Dec – Sat 9 Jan'), findsOneWidget);
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  testPhone('adds a holiday: the review asks first, "Go back" changes '
      'nothing, and setting shows the notice and the new screen', (t) async {
    final app = await _onHolidays(t, _app(screen: () => _none));
    // Nothing before the earliest day can be picked.
    expect(_day('Fri 11 Dec, past'), findsOneWidget);
    await _tap(t, _day('Sat 19 Dec'));
    _expectDays('Sat 19 Dec', 'Tap a day');
    await _tap(t, find.byTooltip('Next month'));
    await _tap(t, _day('Sat 9 Jan'));
    _expectDays('Sat 19 Dec', 'Sat 9 Jan');

    await _tap(t, _see);
    expect(app.requestsTo('GET', '$_path/preview').last.queryParameters, {
      'starts_on': '2026-12-19',
      'ends_on': '2027-01-09',
    }, reason: 'nobody to pick, so no learner_ids');
    for (final text in [
      'Holiday, Sat 19 Dec – Sat 9 Jan',
      'Away: Chloe.',
      'Sat 19 Dec, 11:00 am with Daniel, for Chloe',
      'Sat 2 Jan, 11:00 am with Daniel, for Chloe',
      'Sat 9 Jan, 11:00 am with Daniel, for Chloe',
      'No lesson that week.',
      "Chloe's weekly lesson with Daniel starts again on Sat 16 Jan.",
      'Daniel is told.',
      'Go back',
    ]) {
      expect(_inSheet(find.text(text)), findsOneWidget, reason: text);
    }
    expect(
      _inSheet(
        find.text(
          'Cancelled. Nothing is charged. Your 1 h of credit comes back.',
        ),
      ),
      findsNWidgets(2),
    );

    await _tap(t, _inSheet(find.text('Go back')));
    expect(_sheet, findsNothing);
    expect(app.requestsTo('POST', _path), isEmpty);
    _expectDays('Sat 19 Dec', 'Sat 9 Jan');

    await _tap(t, _see);
    await _tap(t, _inSheet(find.widgetWithText(FilledButton, 'Set holiday')));
    expect(app.requestsTo('POST', _path).single.data, {
      'starts_on': '2026-12-19',
      'ends_on': '2027-01-09',
      'learner_ids': [_chloe],
      'shown': _example('holiday_preview')['shown'],
    });
    expect(
      find.text(
        'Your holiday, Sat 19 Dec – Sat 9 Jan, is set. Daniel has been told.',
      ),
      findsOneWidget,
    );
    expect(_card(_id), findsOneWidget);
    expect(find.text('No holidays set'), findsNothing);
    // Drawn from the answer, with no second read, and the form is empty.
    expect(app.requestsTo('GET', _path), hasLength(1));
    expect(find.text('Tap a day'), findsNWidgets(2));
  });

  testPhone('a review closed by a tap above it sets nothing', (t) async {
    final app = await _onHolidays(t, _app(screen: () => _none));
    await _pickDays(t, 'Sat 19 Dec', 'Sat 26 Dec');
    await _tap(t, _see);
    expect(_sheet, findsOneWidget);
    await t.tapAt(const Offset(195, 20));
    await t.pumpAndSettle();
    expect(_sheet, findsNothing);
    expect(app.requestsTo('POST', _path), isEmpty);
  });

  testPhone('dates the other parent changed meanwhile are refused, and the '
      'list shows the new ones', (t) async {
    const changed = 'This holiday has other dates by now.';
    var other = false;
    await _onHolidays(
      t,
      _app(
        reply: (o) {
          if (o.method != 'DELETE') return null;
          other = true;
          return _refused(409, 'holiday_changed', changed);
        },
        screen: () => other
            ? _screenWith([
                {..._holiday, 'dates': 'Sat 19 – Sat 26 Dec'},
              ])
            : _screen,
      ),
    );
    await _tap(t, _inCard(find.text('Remove holiday')));
    await _tap(t, _inSheet(find.text('Remove holiday')));
    expect(find.text(changed), findsOneWidget);
    expect(_inCard(find.textContaining('Sat 19 – Sat 26 Dec')), findsOneWidget);
  });

  testPhone('set again after a lost answer: sent as confirmed, without a new '
      'review, and other days are refused', (t) async {
    const said = 'Chloe already has a holiday in those dates.';
    var set = false;
    final app = await _onHolidays(
      t,
      _app(
        screen: () => _none,
        reply: (o) {
          if (o.path == '$_path/preview' && set) {
            return _refused(409, 'holiday_overlaps', said);
          }
          if (o.method == 'POST' && o.path == _path && !set) {
            set = true;
            return noAnswer(o);
          }
          return null;
        },
      ),
    );
    await _tap(t, _day('Sat 19 Dec'));
    await _tap(t, find.byTooltip('Next month'));
    await _tap(t, _day('Sat 9 Jan'));
    await _tap(t, _see);
    await _tap(t, _inSheet(find.widgetWithText(FilledButton, 'Set holiday')));
    expect(app.requestsTo('POST', _path), hasLength(1));

    // Other days than those sent are a holiday of their own.
    await _pickDays(t, 'Mon 11 Jan', 'Tue 12 Jan');
    await _tap(t, _see);
    expect(find.text(said), findsOneWidget);
    expect(app.requestsTo('POST', _path), hasLength(1));

    await _tap(t, find.byTooltip('Previous month'));
    await _tap(t, _day('Sat 19 Dec'));
    await _tap(t, find.byTooltip('Next month'));
    await _tap(t, _day('Sat 9 Jan'));
    await _tap(t, _see);
    expect(_sheet, findsNothing);
    final sent = app.requestsTo('POST', _path).map((o) => o.data).toList();
    expect(sent, hasLength(2));
    expect(sent.last, sent.first);
    expect(find.textContaining('Sat 19 Dec – Sat 9 Jan, is set.'), findsOne);
    expect(find.text('Tap a day'), findsNWidgets(2));
  });

  testPhone('what it does has changed: asked again with the reason, and one '
      'more press sets it', (t) async {
    const said = 'test message for shown_changed';
    const late = 'Cancelled. S\$80 is charged.';
    var changed = false;
    final app = await _onHolidays(
      t,
      _app(
        screen: () => _none,
        reply: (o) {
          if (o.path == '$_path/preview' && changed) {
            return jsonReply(200, {
              ..._example('holiday_preview'),
              'lines': [
                {'title': 'Sat 19 Dec', 'detail': late, 'charged': true},
              ],
              'shown': 'now',
            });
          }
          if (o.method == 'POST' && o.path == _path && !changed) {
            changed = true;
            return errorReply(409, 'shown_changed');
          }
          return null;
        },
      ),
    );
    await _pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    await _tap(t, _see);
    await _tap(t, _inSheet(find.widgetWithText(FilledButton, 'Set holiday')));
    expect(_inSheet(find.text(said)), findsOneWidget);
    expect(_inSheet(find.text(late)), findsOneWidget);

    await _tap(t, _inSheet(find.widgetWithText(FilledButton, 'Set holiday')));
    expect(_sheet, findsNothing);
    expect(
      [for (final o in app.requestsTo('POST', _path)) (o.data as Map)['shown']],
      [_example('holiday_preview')['shown'], 'now'],
    );
    expect(find.textContaining('is set.'), findsOneWidget);
  });

  testPhone('new dates: what they do has changed, so it is asked again', (
    t,
  ) async {
    var sent = 0;
    await _onHolidays(
      t,
      _app(
        reply: (o) => o.method == 'PATCH' && sent++ == 0
            ? errorReply(409, 'shown_changed')
            : null,
      ),
    );
    await _tap(t, _inCard(find.text('Change dates')));
    await _pickDays(t, 'Sat 19 Dec, first day of the holiday', 'Sat 26 Dec');
    await _tap(t, _see);
    await _tap(t, _inSheet(find.widgetWithText(FilledButton, 'Change dates')));
    expect(_inSheet(find.text('test message for shown_changed')), findsOne);
    await _tap(t, _inSheet(find.widgetWithText(FilledButton, 'Change dates')));
    expect(sent, 2);
    expect(find.textContaining('The holiday is now'), findsOneWidget);
  });

  testPhone('a long holiday shows the server\'s warning, and a late lesson '
      'its charge', (t) async {
    const warning = 'This holiday is 3 months long. Is that right?';
    const late =
        "Cancelled. It's less than 24 hours before the lesson, so your 1 h "
        "of credit for the lesson is used and doesn't come back.";
    await _onHolidays(
      t,
      _app(
        screen: () => _none,
        reply: (o) => o.path == '$_path/preview'
            ? jsonReply(200, {
                ..._example('holiday_preview'),
                'warning': warning,
                'lines': [
                  {
                    'title': 'Sat 12 Dec, 11:00 am with Daniel, for Chloe',
                    'detail': late,
                    'charged': true,
                  },
                ],
                'resume_lines': <String>[],
              })
            : null,
      ),
    );
    await _pickDays(t, 'Sat 12 Dec, today', 'Sun 13 Dec');
    await _tap(t, _see);
    expect(_inSheet(find.text(warning)), findsOneWidget);
    expect(_inSheet(find.text(late)), findsOneWidget);
    expect(_inSheet(find.text('Set holiday')), findsOneWidget);
  });

  testPhone('with nothing booked, the review says so', (t) async {
    const nothing = 'Nothing is booked in these dates.';
    await _onHolidays(
      t,
      _app(
        screen: () => _none,
        reply: (o) => o.path == '$_path/preview'
            ? jsonReply(200, {
                ..._example('holiday_preview'),
                'lines': <Object>[],
                'nothing_line': nothing,
                'resume_lines': <String>[],
                'told_line': null,
              })
            : null,
      ),
    );
    await _pickDays(t, 'Mon 28 Dec', 'Tue 29 Dec');
    await _tap(t, _see);
    expect(_inSheet(find.text(nothing)), findsOneWidget);
  });

  group('a refusal says the server\'s sentence where Lisa is looking and '
      'keeps what she picked', () {
    testPhone('dates the server refuses, by the dates', (t) async {
      final app = await _onHolidays(
        t,
        _app(
          screen: () => _none,
          reply: (o) => o.path == '$_path/preview'
              ? _refused(422, 'invalid_date', _datesRefusal)
              : null,
        ),
      );
      // One day only: the server says what to pick.
      await _tap(t, _day('Sat 19 Dec'));
      await _tap(t, _see);
      expect(app.requestsTo('GET', '$_path/preview').single.queryParameters, {
        'starts_on': '2026-12-19',
        'ends_on': '',
      });
      expect(_sheet, findsNothing);
      final said = find.text(_datesRefusal);
      expect(said, findsOneWidget);
      // Under the month, above the button.
      expect(
        t.getTopLeft(said).dy,
        greaterThan(t.getTopLeft(find.byTooltip('Next month')).dy),
      );
      expect(t.getTopLeft(said).dy, lessThan(t.getTopLeft(_see).dy));
      _expectDays('Sat 19 Dec', 'Tap a day');
    });

    testPhone('a holiday already set in those dates, when setting', (t) async {
      const overlap = 'Chloe already has a holiday in those dates.';
      await _onHolidays(
        t,
        _app(
          screen: () => _none,
          reply: (o) => o.method == 'POST'
              ? _refused(409, 'holiday_overlaps', overlap)
              : null,
        ),
      );
      await _pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
      await _tap(t, _see);
      await _tap(t, _inSheet(find.text('Set holiday')));
      expect(_sheet, findsNothing);
      expect(find.text(overlap), findsOneWidget);
      expect(
        t.getTopLeft(find.text(overlap)).dy,
        lessThan(t.getTopLeft(_see).dy),
      );
      _expectDays('Sat 19 Dec', 'Sun 20 Dec');
      expect(find.text('No holidays set'), findsOneWidget);
    });

    testPhone('nobody ticked, by "Who is away?"', (t) async {
      const nobody = 'Tick who is away.';
      final app = await _onHolidays(
        t,
        _app(
          screen: () => _askingWho(_none),
          reply: (o) => o.path == '$_path/preview'
              ? _refused(409, 'holiday_nobody', nobody)
              : null,
        ),
      );
      expect(find.text('Who is away?'), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('who-$_me')));
      await _tap(t, find.byKey(const ValueKey('who-$_chloe')));
      await _pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
      await _tap(t, _see);
      expect(app.requestsTo('GET', '$_path/preview').single.queryParameters, {
        'starts_on': '2026-12-19',
        'ends_on': '2026-12-20',
        'learner_ids[]': <String>[],
      }, reason: 'nobody ticked');
      final said = find.text(nobody);
      expect(said, findsOneWidget);
      // Under the people, above the button.
      expect(
        t.getTopLeft(said).dy,
        greaterThan(t.getTopLeft(find.byKey(const ValueKey('who-$_chloe'))).dy),
      );
      expect(t.getTopLeft(said).dy, lessThan(t.getTopLeft(_see).dy));
      for (final id in [_me, _chloe]) {
        expect(
          t.widget<CheckboxListTile>(find.byKey(ValueKey('who-$id'))).value,
          isFalse,
        );
      }
      _expectDays('Sat 19 Dec', 'Sun 20 Dec');
    });
  });

  testPhone('with lessons of her own, Lisa ticks who is away and the server '
      'gets the ones ticked', (t) async {
    final app = await _onHolidays(t, _app(screen: () => _askingWho(_none)));
    for (final name in ['Me', 'Chloe']) {
      expect(find.text(name), findsOneWidget);
    }
    // Everyone is ticked to start.
    await _tap(t, find.byKey(const ValueKey('who-$_me')));
    await _pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    await _tap(t, _see);
    expect(app.requestsTo('GET', '$_path/preview').single.queryParameters, {
      'starts_on': '2026-12-19',
      'ends_on': '2026-12-20',
      'learner_ids[]': [_chloe],
    });
  });

  testPhone('changes the dates: the review asks first, and Holidays shows '
      'the notice and the new dates', (t) async {
    final app = await _onHolidays(t, _app());
    await _tap(t, _inCard(find.text('Change dates')));
    expect(_at(app), Routes.studentHolidayChange(_id));
    // The holiday's own dates, picked.
    _expectDays('Sat 19 Dec', 'Sat 9 Jan');
    await _pickDays(t, 'Sat 19 Dec, first day of the holiday', 'Sat 26 Dec');
    _expectDays('Sat 19 Dec', 'Sat 26 Dec');
    await _tap(t, _see);
    expect(
      app
          .requestsTo('GET', '$_path/$_id/change_preview')
          .single
          .queryParameters,
      {'starts_on': '2026-12-19', 'ends_on': '2026-12-26'},
    );
    final change = _example('holiday_change_preview');
    for (final text in [
      "Change Chloe's holiday?",
      'From Sat 19 Dec – Sat 9 Jan to Sat 19 – Sat 26 Dec.',
      'Sat 2 Jan, 11:00 am with Daniel, for Chloe',
      ((change['rejoins'] as List).single as Map)['line'] as String,
      'Daniel is told.',
      'Keep the holiday as it is',
    ]) {
      expect(_inSheet(find.text(text)), findsOneWidget, reason: text);
    }
    expect(_inSheet(find.text('Back on.')), findsNWidgets(2));
    // The class opens over the review, which waits under it.
    await _tap(t, _inSheet(find.text('Open the class')));
    expect(_at(app), Routes.studentClassLink('AB12C-D34EF'));
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();

    final told = browserHistory(t);
    await _tap(t, _inSheet(find.widgetWithText(FilledButton, 'Change dates')));
    expect(told.single.$2, isTrue, reason: "takes the form's place");
    expect(app.requestsTo('PATCH', '$_path/$_id').single.data, {
      'starts_on': '2026-12-19',
      'ends_on': '2026-12-26',
      'seen_starts_on': '2026-12-19',
      'seen_ends_on': '2027-01-09',
      'shown': _example('holiday_change_preview')['shown'],
    });
    expect(_at(app), Routes.studentHolidays);
    expect(
      find.text(
        'The holiday is now Sat 19 – Sat 26 Dec. 2 weekly lessons are back '
        'on. Daniel has been told.',
      ),
      findsOneWidget,
    );
    expect(_inCard(find.text('Sat 19 – Sat 26 Dec')), findsOneWidget);
  });

  testPhone('new dates the server refuses are said by the dates, and kept', (
    t,
  ) async {
    const started =
        'This holiday has started, so its first day stays. To start it on '
        'another day, remove it and set a new one.';
    final app = await _onHolidays(
      t,
      _app(
        reply: (o) => o.method == 'GET' && o.path.endsWith('/change_preview')
            ? _refused(422, 'invalid_date', started)
            : null,
      ),
    );
    await _tap(t, _inCard(find.text('Change dates')));
    await _pickDays(t, 'Sat 19 Dec, first day of the holiday', 'Sun 27 Dec');
    await _tap(t, _see);
    expect(_sheet, findsNothing);
    expect(find.text(started), findsOneWidget);
    _expectDays('Sat 19 Dec', 'Sun 27 Dec');
    expect(_at(app), Routes.studentHolidayChange(_id));
    expect(app.requestsTo('PATCH', '$_path/$_id'), isEmpty);
  });

  testPhone('a holiday that has started keeps its first day', (t) async {
    final app = await _onHolidays(
      t,
      _app(
        screen: () => _screenWith([
          {
            ..._holiday,
            'dates': 'Thu 10 Dec – Sat 9 Jan',
            'starts_on': '2026-12-10',
            'first_day_stays': true,
          },
        ]),
      ),
    );
    await _tap(t, _inCard(find.text('Change dates')));
    expect(
      find.text(
        'It has started, so its first day stays. Tap the new last day.',
      ),
      findsOneWidget,
    );
    await _tap(t, _day('Sat 26 Dec, in the holiday'));
    _expectDays('Thu 10 Dec', 'Sat 26 Dec');
    await _tap(t, _see);
    expect(
      app
          .requestsTo('GET', '$_path/$_id/change_preview')
          .single
          .queryParameters,
      {'starts_on': '2026-12-10', 'ends_on': '2026-12-26'},
    );
  });

  testPhone('removes a holiday after its review, and "Keep the holiday as '
      'it is" changes nothing', (t) async {
    final app = await _onHolidays(t, _app());
    await _tap(t, _inCard(find.text('Remove holiday')));
    expect(
      app
          .requestsTo('GET', '$_path/$_id/change_preview')
          .single
          .queryParameters,
      isEmpty,
    );
    expect(_inSheet(find.text("Remove Chloe's holiday?")), findsOneWidget);
    expect(_inSheet(find.text('Back on.')), findsNWidgets(3));
    await _tap(t, _inSheet(find.text('Keep the holiday as it is')));
    expect(app.requestsTo('DELETE', '$_path/$_id'), isEmpty);
    expect(_card(_id), findsOneWidget);

    await _tap(t, _inCard(find.text('Remove holiday')));
    // The Danger button.
    await _tap(
      t,
      _inSheet(find.widgetWithText(OutlinedButton, 'Remove holiday')),
    );
    expect(app.requestsTo('DELETE', '$_path/$_id').single.data, {
      'seen_starts_on': '2026-12-19',
      'seen_ends_on': '2027-01-09',
      'shown': _example('holiday_change_preview')['shown'],
    });
    expect(
      find.text(
        'The holiday is removed. 3 weekly lessons are back on. Daniel has '
        'been told.',
      ),
      findsOneWidget,
    );
    expect(_card(_id), findsNothing);
    expect(find.text('No holidays set'), findsOneWidget);
  });

  testPhone('a removal the server refuses is said in the holiday\'s card', (
    t,
  ) async {
    const over = 'That holiday is over, so there is nothing to change.';
    await _onHolidays(
      t,
      _app(
        reply: (o) =>
            o.method == 'DELETE' ? _refused(409, 'holiday_over', over) : null,
      ),
    );
    await _tap(t, _inCard(find.text('Remove holiday')));
    await _tap(t, _inSheet(find.text('Remove holiday')));
    expect(_inCard(find.text(over)), findsOneWidget);
    expect(_card(_id), findsOneWidget);
  });

  testPhone('a holiday removed on another phone says so and leaves the list', (
    t,
  ) async {
    const gone = "That holiday isn't in your schedule.";
    var removed = false;
    await _onHolidays(
      t,
      _app(
        reply: (o) {
          if (o.method != 'DELETE') return null;
          removed = true;
          return _refused(404, 'not_found', gone);
        },
        screen: () => removed ? _none : _screen,
      ),
    );
    await _tap(t, _inCard(find.text('Remove holiday')));
    await _tap(t, _inSheet(find.text('Remove holiday')));
    expect(find.text(gone), findsOneWidget);
    expect(_card(_id), findsNothing);
    expect(find.text('No holidays set'), findsOneWidget);
  });

  testPhone('removed again after a lost answer: says it is removed', (t) async {
    // The list can't be read either, so the card stays to press again.
    var sent = 0;
    var offline = false;
    await _onHolidays(
      t,
      _app(
        screen: () => sent > 0 ? _none : _screen,
        reply: (o) {
          if (o.method == 'DELETE') {
            sent++;
            offline = true;
            return noAnswer(o);
          }
          if (offline && o.path == _path) return noAnswer(o);
          return o.path.startsWith('$_path/$_id') && sent > 0
              ? _refused(404, 'not_found', "That holiday isn't there any more.")
              : null;
        },
      ),
    );
    await _tap(t, _inCard(find.text('Remove holiday')));
    await _tap(t, _inSheet(find.text('Remove holiday')));
    expect(find.text('The holiday is removed.'), findsNothing);
    offline = false;
    await _tap(t, _inCard(find.text('Remove holiday')));
    expect(find.text('The holiday is removed.'), findsOneWidget);
    expect(_card(_id), findsNothing);
    expect(sent, 1);
  });

  testPhone('a screen reader hears which holiday each button is for', (
    t,
  ) async {
    await _onHolidays(t, _app());
    final which = '${_holiday['dates']}, ${_holiday['who']}';
    expect(find.bySemanticsLabel('Change dates, $which'), findsOneWidget);
    expect(find.bySemanticsLabel('Remove holiday, $which'), findsOneWidget);
  });

  testPhone('with reduce motion, a double tap in the review closes only it', (
    t,
  ) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final app = await _onHolidays(t, _app());
    await _tap(t, _inCard(find.text('Remove holiday')));
    final keep = _inSheet(find.text('Keep the holiday as it is'));
    await t.tap(keep);
    await t.tap(keep, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentHolidays);
    expect(app.requestsTo('DELETE', '$_path/$_id'), isEmpty);
  });

  testPhone('a second tap while a review is on its way asks once', (t) async {
    final answer = Completer<void>();
    final app = await _onHolidays(t, _app());
    app.adapter.hold = answer.future;
    await t.tap(_inCard(find.text('Remove holiday')));
    await t.pump();
    await t.tap(_inCard(find.text('Remove holiday')), warnIfMissed: false);
    await t.tap(_inCard(find.text('Change dates')), warnIfMissed: false);
    await t.pump();
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', '$_path/$_id/change_preview'), hasLength(1));
    expect(_at(app), Routes.studentHolidays);
  });

  testPhone('without may_change, there is no Change dates or Remove holiday', (
    t,
  ) async {
    await _onHolidays(
      t,
      _app(
        screen: () => _screenWith([
          {..._holiday, 'may_change': false},
        ]),
      ),
    );
    expect(_inCard(find.text('Sat 19 Dec – Sat 9 Jan')), findsOneWidget);
    expect(find.text('Change dates'), findsNothing);
    expect(find.text('Remove holiday'), findsNothing);
  });

  testWidgets('fits large text on a phone, with the review sheet', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _onHolidays(t, _app(screen: () => _askingWho(_screen)));
    expect(t.takeException(), isNull);
    // The intro, whole.
    final intro = find.text(_screen['intro'] as String);
    expect(t.renderObject<RenderParagraph>(intro).didExceedMaxLines, isFalse);
    await _pickDays(t, 'Sat 19 Dec', 'Sun 20 Dec');
    expect(find.text('Who is away?'), findsOneWidget);
    await _tap(t, _see);
    expect(t.takeException(), isNull);
    // The sheet scrolls to its button.
    await _tap(t, _inSheet(find.text('Set holiday')));
    expect(app.requestsTo('POST', _path), hasLength(1));
    expect(t.takeException(), isNull);

    await _tap(t, _inCard(find.text('Change dates')));
    expect(t.takeException(), isNull);
    await t.ensureVisible(_see);
    expect(t.takeException(), isNull);
  });
}
