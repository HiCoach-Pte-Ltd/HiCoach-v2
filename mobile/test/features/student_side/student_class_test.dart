import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/agenda_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../links/links_test.dart' show FakeSharing;

// A group class's page (piece A7), on the API's example answer
// (docs/api/examples/student_group_class.json): Lisa booked Chloe a place in
// Daniel's class, and Ethan is in line. The app says only the API's words.

const _id = '00000000-0000-4000-8000-000000000501';
const _chloe = '00000000-0000-4000-8000-000000000104';
const _ethan = '00000000-0000-4000-8000-000000000105';
const _path = '/api/v1/student/group_classes/$_id';
const _homePath = '/api/v1/student/home';
const _lessonsPath = '/api/v1/student/lessons';
const _webUrl = 'https://hicoach.app/g/K7QM4-XP2RD';
const _cancelled = 'The place is cancelled. Daniel has been told.';
const _leftLine = 'The place in line is given up.';
const _lateLine =
    'Chloe cancelled after free cancellation ended, so you pay S\$50 for the '
    'place. If someone else takes it, you pay nothing.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The example class with [changes].
Map<String, dynamic> _class([Map<String, dynamic> changes = const {}]) => {
  ..._example('group_class'),
  ...changes,
};

/// Chloe's place, with [changes].
Map<String, dynamic> _learner([Map<String, dynamic> changes = const {}]) => {
  ...((_class()['learners'] as List).single as Map<String, dynamic>),
  ...changes,
};

/// As it reads once it can't be joined or left any more.
Map<String, dynamic> _closed(String state, String title, List<String> lines) =>
    _class({
      'state': state,
      'title': title,
      'lines': lines,
      'waits': <Object>[],
      'approvals': <Object>[],
      'description': null,
      'rows': <Object>[],
      'notes': <Object>[],
      'learners': <Object>[],
      'buttons': {'join': null, 'wait': null, 'message': 'Message Daniel'},
    });

/// The class's card, as Home and Lessons have it.
Map<String, dynamic> _card(String state, {String? line}) => {
  ...(_example('lessons')['lessons'] as List).first as Map<String, dynamic>,
  'kind': 'group_class',
  'id': _id,
  'state': state,
  'day': 'Wed 16 Dec',
  'time': '8:00 am',
  'title': "Beginners' clinic with Daniel",
  'place': 'Kallang Tennis Centre',
  'line': line,
};

/// Lisa's phone, signed in: Chloe's class is her next lesson on Home, and
/// Ethan's place in line is on Lessons. [reply] answers first.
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
        _homePath => jsonReply(200, {
          ..._example('home'),
          'next_lesson': _card('booked'),
        }),
        _lessonsPath => jsonReply(200, {
          'lessons': [
            _card('waiting_list', line: "Full. You're on the waiting list."),
          ],
        }),
        _path => jsonReply(200, _class()),
        _ => errorReply(404, 'not_found'),
      },
);

/// [reply] for the class's page, the rest from the examples.
ResponseBody? Function(RequestOptions) _page(Map<String, dynamic> json) =>
    (o) => o.method == 'GET' && o.path == _path ? jsonReply(200, json) : null;

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  double width = 390,
}) => testWidgets(name, (t) async {
  t.view.physicalSize = Size(width, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

/// Opens the page over Home, as its card does.
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.studentClass(_id));
  await t.pumpAndSettle();
  return app;
}

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

Finder _cardWith(String line) =>
    find.ancestor(of: find.text(line), matching: find.byType(AgendaCardView));

Finder get _yes => find.widgetWithText(OutlinedButton, 'Yes, cancel the place');

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _askToCancel(WidgetTester t) =>
    _tap(t, find.text("Cancel Chloe's place"));

Map<String, dynamic> _sent(TestApp app, String action) =>
    app.requestsTo('POST', '$_path/$action').single.data
        as Map<String, dynamic>;

void main() {
  testPhone("shows the class in the API's words", (t) async {
    await _open(t, _app());
    for (final text in [
      'Wed 16 Dec, 8:00 am',
      'Your place is booked',
      "Daniel has been told. Chloe is in Beginners' clinic on Wed 16 Dec, "
          '8:00 am.',
      '1 person is ahead of Ethan.',
      'Take Ethan off the waiting list',
      "Your bank wants to approve the payment for Chloe's place. Approve it "
          'by Tue 15 Dec, 8:00 am, or the place is given up.',
      'Approve the payment',
      'Grips, rallying and serving.',
      'Kallang Tennis Centre',
      '1 of 4 taken',
      'S\$50 to S\$60 each',
      'What each student pays',
      'Before you join',
      'Bring a racket.',
      'Add to the class',
      'Message Daniel',
      "Cancel Chloe's place",
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(
      find.textContaining('Free to cancel until Tue 15 Dec, 8:00 am.'),
      findsOneWidget,
    );
    // Nothing of paying monthly, which the API leaves out.
    expect(find.textContaining('monthly'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testPhone('opens from its card on Home and on Lessons', (t) async {
    final app = _app();
    await app.pump(t);
    await t.tap(_cardWith("Beginners' clinic with Daniel"));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentClass(_id));
    expect(find.text('Your place is booked'), findsOneWidget);

    app.container.read(routerProvider).go(Routes.studentLessons);
    await t.pumpAndSettle();
    await t.tap(_cardWith("Full. You're on the waiting list."));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentClass(_id));
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  testPhone('Cancel asks first, and "Keep the place" sends nothing', (t) async {
    const cost =
        "It's less than 24 hours before the class, so you pay S\$50 for the "
        'place.';
    final app = await _open(
      t,
      _app(
        reply: _page(
          _class({
            'learners': [
              _learner({'cost': cost, 'line': 'Daniel is told.'}),
            ],
          }),
        ),
      ),
    );
    await _askToCancel(t);
    expect(find.text("Cancel Chloe's place in this class?"), findsOneWidget);
    expect(find.text(cost), findsOneWidget);
    expect(find.text('Daniel is told.'), findsOneWidget);
    expect(_yes, findsOneWidget);
    await t.tap(find.text('Keep the place'));
    await t.pumpAndSettle();
    expect(find.text("Cancel Chloe's place in this class?"), findsNothing);
    expect(app.requestsTo('POST', '$_path/leave'), isEmpty);
    expect(find.text('Your place is booked'), findsOneWidget);
  });

  testPhone('cancelling sends once, says so, and goes back when nothing is '
      'left of the class', (t) async {
    final gate = Completer<void>();
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/leave'
            ? jsonReply(200, {'notice': _cancelled, 'group_class': null})
            : null,
      ),
    );
    await _askToCancel(t);
    app.adapter.hold = gate.future;
    await t.tap(_yes);
    await t.pump();
    await t.tap(_yes, warnIfMissed: false);
    await t.pump();
    expect(t.widget<OutlinedButton>(_yes).onPressed, isNull);
    expect(
      t
          .widget<TextButton>(find.widgetWithText(TextButton, 'Keep the place'))
          .onPressed,
      isNull,
    );
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();

    expect(_sent(app, 'leave'), {'learner_id': _chloe, 'scope': 'this_class'});
    expect(find.text(_cancelled), findsOneWidget);
    expect(_at(app), Routes.studentHome);
    // Home is read again.
    expect(app.requestsTo('GET', _homePath), hasLength(2));
  });

  testPhone('a place cancelled late stays, with what it costs', (t) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/leave'
            ? jsonReply(200, {
                'notice': _cancelled,
                'group_class': _class({
                  'title': 'Chloe cancelled her place',
                  'lines': [_lateLine],
                  'learners': <Object>[],
                }),
              })
            : null,
      ),
    );
    await _askToCancel(t);
    await t.tap(_yes);
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentClass(_id));
    expect(find.text(_cancelled), findsOneWidget);
    expect(find.text(_lateLine), findsOneWidget);
    expect(find.text('Chloe cancelled her place'), findsOneWidget);
    expect(find.text("Cancel Chloe's place"), findsNothing);
    // Shown as it came back, not read again.
    expect(app.requestsTo('GET', _path), hasLength(1));
  });

  testPhone('a weekly class asks which, and sends the one picked', (t) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', _path) => jsonReply(
            200,
            _class({
              'weekly': true,
              'learners': [
                _learner({
                  'question':
                      'Do you want to cancel just this class, or the entire '
                      'series?',
                  'note':
                      'Just this class is Wed 16 Dec. The entire series is '
                      'every Wednesday from then on.',
                  'choices': [
                    {'scope': 'this_class', 'label': 'Just this class'},
                    {'scope': 'every_week', 'label': 'The entire series'},
                  ],
                }),
              ],
            }),
          ),
          ('POST', '$_path/leave') => jsonReply(200, {
            'notice': 'The entire series is cancelled. Daniel has been told.',
            'group_class': null,
          }),
          _ => null,
        },
      ),
    );
    await _askToCancel(t);
    expect(
      find.text('Do you want to cancel just this class, or the entire series?'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Just this class is Wed 16 Dec. The entire series is every Wednesday '
        'from then on.',
      ),
      findsOneWidget,
    );
    expect(find.text('Just this class'), findsOneWidget);
    await t.tap(find.text('The entire series'));
    await t.pumpAndSettle();
    expect(_sent(app, 'leave'), {'learner_id': _chloe, 'scope': 'every_week'});
    expect(
      find.text('The entire series is cancelled. Daniel has been told.'),
      findsOneWidget,
    );
  });

  testPhone('leaving the line sends at once and shows the class as it reads '
      'now', (t) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/stop_waiting'
            ? jsonReply(200, {
                'notice': _leftLine,
                'group_class': _class({'waits': <Object>[]}),
              })
            : null,
      ),
    );
    await _tap(t, find.text('Take Ethan off the waiting list'));
    expect(_sent(app, 'stop_waiting'), {'learner_id': _ethan});
    expect(find.text(_leftLine), findsOneWidget);
    expect(find.text('1 person is ahead of Ethan.'), findsNothing);
    expect(_at(app), Routes.studentClass(_id));
  });

  testPhone('leaving the line of a class that was only in line goes back', (
    t,
  ) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/stop_waiting'
            ? jsonReply(200, {'notice': _leftLine, 'group_class': null})
            : null,
      ),
    );
    await _tap(t, find.text('Take Ethan off the waiting list'));
    expect(app.requestsTo('POST', '$_path/stop_waiting'), hasLength(1));
    expect(find.text(_leftLine), findsOneWidget);
    expect(_at(app), Routes.studentHome);
  });

  testPhone('joining and the bank open hicoach.app, Message the app\'s chat', (
    t,
  ) async {
    final sharing = FakeSharing();
    final app = await _open(t, _app(sharing: sharing));
    await _tap(t, find.text('Approve the payment'));
    expect(sharing.opened, [
      Uri.parse(
        'https://hicoach.app/account/pay/class/'
        '00000000-0000-4000-8000-000000000601',
      ),
    ]);
    await _tap(t, find.text('Add to the class'));
    expect(sharing.opened.last, Uri.parse(_webUrl));
    await _tap(t, find.text('Message Daniel'));
    expect(sharing.opened, hasLength(2));
    expect(
      app.container.read(routerProvider).state.uri.path,
      Routes.studentChat('daniel-reyes'),
    );
    expect(app.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testPhone('a full class offers its waiting list on hicoach.app', (t) async {
    final sharing = FakeSharing();
    await _open(
      t,
      _app(
        sharing: sharing,
        reply: _page(
          _class({
            'state': 'full',
            'title': 'This class is full',
            'lines': ['4 of 4 places are taken.'],
            'waits': <Object>[],
            'approvals': <Object>[],
            'learners': <Object>[],
            'buttons': {
              'join': null,
              'wait': 'Join the waiting list',
              'message': 'Message Daniel',
            },
          }),
        ),
      ),
    );
    expect(find.text('This class is full'), findsOneWidget);
    expect(find.text('Add to the class'), findsNothing);
    await _tap(t, find.text('Join the waiting list'));
    expect(sharing.opened, [Uri.parse(_webUrl)]);
  });

  testPhone('the place opens its map', (t) async {
    const maps = 'https://www.google.com/maps/search/?api=1&query=Kallang';
    final sharing = FakeSharing();
    await _open(
      t,
      _app(
        sharing: sharing,
        reply: _page(
          _class({
            'rows': [
              {
                'label': 'Place',
                'value': 'Kallang Tennis Centre',
                'maps_url': maps,
              },
            ],
          }),
        ),
      ),
    );
    await _tap(
      t,
      find.textContaining('Kallang Tennis Centre', findRichText: true),
    );
    expect(sharing.opened, [Uri.parse(maps)]);
  });

  testPhone("a refused cancel says the server's sentence and how the class "
      'stands now', (t) async {
    var refused = false;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/leave') => () {
            refused = true;
            return errorReply(409, 'class_started');
          }(),
          ('GET', _path) when refused => jsonReply(
            200,
            _closed('started', 'This class has started', [
              "It's too late to join this one. Ask Daniel if another class is "
                  'coming up.',
            ]),
          ),
          _ => null,
        },
      ),
    );
    await _askToCancel(t);
    await t.tap(_yes);
    await t.pumpAndSettle();
    expect(find.text("Cancel Chloe's place in this class?"), findsNothing);
    expect(find.text('test message for class_started'), findsOneWidget);
    expect(app.requestsTo('GET', _path), hasLength(2));
    expect(find.text('This class has started'), findsOneWidget);
    expect(find.text("Cancel Chloe's place"), findsNothing);
    expect(_at(app), Routes.studentClass(_id));
  });

  testPhone('a cancel with no connection can be sent again from the sheet', (
    t,
  ) async {
    var tries = 0;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/leave') when tries++ == 0 => offline(o),
          ('POST', '$_path/leave') => jsonReply(200, {
            'notice': _cancelled,
            'group_class': null,
          }),
          _ => null,
        },
      ),
    );
    await _askToCancel(t);
    await t.tap(_yes);
    await t.pumpAndSettle();
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text("Cancel Chloe's place in this class?"), findsOneWidget);
    await t.tap(_yes);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/leave'), hasLength(2));
    expect(find.text(_cancelled), findsOneWidget);
    expect(_at(app), Routes.studentHome);
  });

  testPhone("a refused leave of the line says the server's sentence", (
    t,
  ) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/stop_waiting'
            ? errorReply(409, 'class_not_in_line')
            : null,
      ),
    );
    await _tap(t, find.text('Take Ethan off the waiting list'));
    expect(find.text('test message for class_not_in_line'), findsOneWidget);
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  group('a class that can no longer be joined or left offers only Message', () {
    final states = {
      'cancelled by the coach': _closed(
        'cancelled',
        'Daniel cancelled this class',
        ['Not enough students joined. Nobody is charged.'],
      ),
      'started': _closed('started', 'This class has started', [
        "It's too late to join this one. Ask Daniel if another class is "
            'coming up.',
      ]),
      'taken': _closed('taken', 'This time has been taken', [
        'Someone booked this time with Daniel before anyone joined the class.',
      ]),
    };
    for (final MapEntry(key: name, value: json) in states.entries) {
      testPhone(name, (t) async {
        await _open(t, _app(reply: _page(json)));
        expect(find.text(json['title'] as String), findsOneWidget);
        for (final line in json['lines'] as List) {
          expect(find.text(line as String), findsOneWidget);
        }
        expect(find.text('Message Daniel'), findsOneWidget);
        expect(find.byType(FilledButton), findsNothing);
        expect(find.byType(OutlinedButton), findsNothing);
        expect(find.textContaining('Cancel'), findsNothing);
        expect(find.text('What each student pays'), findsNothing);
      });
    }
  });

  testPhone('waits, then shows it', (t) async {
    final gate = Completer<void>();
    final app = _app();
    await app.pump(t);
    app.adapter.hold = gate.future;
    app.container.read(routerProvider).push(Routes.studentClass(_id));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('Your place is booked'), findsOneWidget);
  });

  testPhone('can try again when it fails', (t) async {
    var fail = true;
    await _open(
      t,
      _app(
        reply: (o) =>
            o.path == _path && fail ? errorReply(500, 'server_error') : null,
      ),
    );
    expect(find.text("Couldn't load this class."), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Your place is booked'), findsOneWidget);
  });

  testPhone("says so for a class that isn't the family's, with Back", (
    t,
  ) async {
    final app = await _open(
      t,
      _app(reply: (o) => o.path == _path ? errorReply(404, 'not_found') : null),
    );
    expect(find.text("Couldn't load this class."), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentHome);
  });

  testPhone('every button says what it does to a screen reader', (t) async {
    final semantics = t.ensureSemantics();
    await _open(t, _app());
    // Back is named by its tooltip.
    expect(find.byTooltip('Back'), findsOneWidget);
    for (final label in [
      'Take Ethan off the waiting list',
      'Approve the payment',
      'Add to the class',
      'Message Daniel',
      "Cancel Chloe's place",
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      expect(
        t.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(isButton: true, hasTapAction: true),
        reason: label,
      );
    }
    semantics.dispose();
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('fits a small phone at ${scale}x text, the sheet too', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(t, _app());
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.text("Cancel Chloe's place"),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.text("Cancel Chloe's place"));
      await t.pumpAndSettle();
      expect(find.text("Cancel Chloe's place in this class?"), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
