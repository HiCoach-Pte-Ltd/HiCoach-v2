import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/agenda_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';

import 'package:hi_coach/features/student_side/student_page.dart'
    show openOnTheWebsite;

import '../links/links_test.dart' show FakeSharing;
import '../../support/find_words.dart';

// A group class's page (piece A7), on the API's example answer
// (docs/api/examples/student_group_class.json): Lisa booked Chloe a place in
// Daniel's class, and Ethan is in line. The app says only the API's words.

/// What `errorReply` says of a refusal, here one that lands late.
const _late = 'test message for closed';
const _id = '00000000-0000-4000-8000-000000000501';
const _chloe = '00000000-0000-4000-8000-000000000104';
const _ethan = '00000000-0000-4000-8000-000000000105';
const _path = '/api/v1/student/group_classes/$_id';
const _homePath = '/api/v1/student/home';
const _lessonsPath = '/api/v1/student/lessons';
const _cancelled = 'The place is cancelled. Daniel has been told.';
const _leftLine = 'The place in line is given up.';
const _lateLine =
    'Chloe cancelled after free cancellation ended, so you pay S\$50 for the '
    'place. If the class still fills up, you pay nothing.';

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
      'invite': null,
      'buttons': {
        'join': null,
        'wait': null,
        'message': 'Message Daniel',
        'coach_page': "Daniel's page",
        'booking_page': null,
      },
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
  // Tall enough for the whole page, the place in line's two buttons included.
  t.view.physicalSize = Size(width, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

/// Opens the page over Home, as its card does.
Future<TestApp> _open(WidgetTester t, TestApp app, {String? at}) async {
  await app.pump(t);
  app.container.read(routerProvider).push(at ?? Routes.studentClass(_id));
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
      "Your bank wants you to approve the payment for Chloe's place. Approve it "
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
      "Daniel's page",
      "Cancel Chloe's place",
    ]) {
      expect(find.words(text), findsWidgets, reason: text);
    }
    expect(
      find.textContaining('Free to cancel until Tue 15 Dec, 8:00 am.'),
      findsOneWidget,
    );
    // The heading says when, so the rows under it don't.
    expect(find.text('When'), findsNothing);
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

    expect(_sent(app, 'leave'), {
      'learner_id': _chloe,
      'scope': 'this_class',
      'shown_cost': '0',
    });
    expect(find.text(_cancelled), findsOneWidget);
    expect(_at(app), Routes.studentHome);
    // Home is read again.
    expect(app.requestsTo('GET', _homePath), hasLength(2));
  });

  testPhone('a double tap on the yes cancels once', (t) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/leave'
            ? jsonReply(200, {'notice': _cancelled, 'group_class': null})
            : null,
      ),
    );
    await _askToCancel(t);
    await t.tap(_yes);
    await t.tap(_yes);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/leave'), hasLength(1));
  });

  testPhone('a weekly class cancelled late says the charge before the choice', (
    t,
  ) async {
    const cost =
        "It's less than 24 hours before the class, so you pay S\$60 for the "
        'place.';
    await _open(
      t,
      _app(
        reply: (o) => o.method == 'GET' && o.path == _path
            ? jsonReply(
                200,
                _class({
                  'weekly': true,
                  'learners': [
                    _learner({
                      'note': 'The entire series is every Wednesday.',
                      'cost': cost,
                    }),
                  ],
                }),
              )
            : null,
      ),
    );
    await _askToCancel(t);
    expect(find.text('The entire series is every Wednesday.'), findsOneWidget);
    expect(find.text(cost), findsOneWidget);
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

  testPhone('the class stays when its sheet was closed before a slow answer', (
    t,
  ) async {
    final gate = Completer<void>();
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/leave'
            ? jsonReply(200, {
                'notice': _cancelled,
                'group_class': _class({
                  'title': 'Chloe cancelled her place',
                  'learners': <Object>[],
                }),
              })
            : null,
      ),
    );
    await _askToCancel(t);
    app.adapter.hold = gate.future;
    await t.tap(_yes);
    await t.pump();
    // The sheet closed by hand while the answer is on its way.
    await t.tapAt(const Offset(195, 20));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentClass(_id));
    expect(find.text(_cancelled), findsOneWidget);
    expect(find.text('Chloe cancelled her place'), findsOneWidget);
  });

  testPhone(
    'a refusal that comes once the sheet was closed is said on the page',
    (t) async {
      final gate = Completer<void>();
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_path/leave'
              ? errorReply(409, 'closed')
              : null,
        ),
      );
      await _askToCancel(t);
      app.adapter.hold = gate.future;
      await t.tap(_yes);
      await t.pump();
      // The sheet closed by hand while the answer is on its way.
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text(_late), findsOneWidget);
      expect(_at(app), Routes.studentClass(_id));
      // The class is read again.
      expect(app.requestsTo('GET', _path), hasLength(2));
    },
  );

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
                      'Just this class is Wed 16 Dec, 8:00 am. The entire '
                      'series is every Wednesday from then on.',
                  'choices': [
                    {'scope': 'this_class', 'label': 'Just this class'},
                    {
                      'scope': 'every_week',
                      'label': 'The entire series',
                      'shown_cost': '6000',
                    },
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
      find.words(
        'Just this class is Wed 16 Dec, 8:00 am. The entire series is every '
        'Wednesday from then on.',
      ),
      findsOneWidget,
    );
    expect(find.text('Just this class'), findsOneWidget);
    await t.tap(find.text('The entire series'));
    await t.pumpAndSettle();
    expect(_sent(app, 'leave'), {
      'learner_id': _chloe,
      'scope': 'every_week',
      'shown_cost': '6000',
    });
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

  testPhone('someone in line changes to the other way: sent once, and the '
      "page says the API's notice and reads as it now is", (t) async {
    const told =
        "We'll tell you when there's a place. You won't join "
        'automatically.';
    const button = 'Change to "Tell me when there\'s a place" for Ethan';
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/wait_way'
            ? jsonReply(200, {
                'notice': told,
                'group_class': _class({
                  'waits': [
                    {
                      'learner_id': _ethan,
                      'line': "We'll tell you when there's a place for Ethan.",
                      'button': 'Take Ethan off the waiting list',
                      'other_way': {
                        'way': 'automatic',
                        'button': 'Change to "Join automatically" for Ethan',
                        'api_path': '$_path/wait_way',
                      },
                    },
                  ],
                }),
              })
            : null,
      ),
    );
    await t.ensureVisible(find.text(button));
    await t.pumpAndSettle();
    await t.tap(find.text(button));
    await t.tap(find.text(button), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/wait_way'), hasLength(1));
    expect(_sent(app, 'wait_way'), {
      'learner_id': _ethan,
      'way': 'tell',
      'shown': '5f0c',
    });
    expect(find.text(told), findsOneWidget);
    expect(
      find.text("We'll tell you when there's a place for Ethan."),
      findsOneWidget,
    );
    expect(
      find.text('Change to "Join automatically" for Ethan'),
      findsOneWidget,
    );
  });

  testPhone('changing to automatic with no card says so, with the way to '
      '"Your card" in the app', (t) async {
    const button = 'Change to "Tell me when there\'s a place" for Ethan';
    final sharing = FakeSharing();
    final app = await _open(
      t,
      _app(
        sharing: sharing,
        reply: (o) => o.method == 'POST' && o.path == '$_path/wait_way'
            ? jsonReply(409, {
                'error': {
                  'code': 'card_needed',
                  'message': 'Add a card before you join.',
                  'web_url': 'https://hicoach.app/account/card',
                },
              })
            : null,
      ),
    );
    await _tap(t, find.text(button));
    expect(find.text('Add a card before you join.'), findsOneWidget);
    await _tap(t, find.widgetWithText(FilledButton, 'Your card'));
    expect(_at(app), Routes.studentCard);
    expect(sharing.opened, isEmpty);
  });

  testPhone('a place in line with no other way offered has only its leave '
      'button', (t) async {
    await _open(
      t,
      _app(
        reply: _page(
          _class({
            'waits': [
              {
                'learner_id': _ethan,
                'line':
                    "Automatic joining has stopped. We'll tell you when "
                    "there's a place for Ethan.",
                'button': 'Take Ethan off the waiting list',
                'other_way': null,
              },
            ],
          }),
        ),
      ),
    );
    expect(find.text('Take Ethan off the waiting list'), findsOneWidget);
    expect(find.textContaining('Change to'), findsNothing);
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

  testPhone('the bank opens the app\'s approval screen, and the class is read '
      'again on the way back; Message the app\'s chat', (t) async {
    final sharing = FakeSharing();
    final app = await _open(t, _app(sharing: sharing));
    await _tap(t, find.text('Approve the payment'));
    expect(
      _at(app),
      Routes.studentClassPlacePayment('00000000-0000-4000-8000-000000000601'),
    );
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _path), hasLength(2));
    expect(find.bySemanticsLabel('About this class'), findsOneWidget);
    await _tap(t, find.text('Message Daniel'));
    expect(sharing.opened, isEmpty);
    expect(
      app.container.read(routerProvider).state.uri.path,
      Routes.studentChat('daniel-reyes'),
    );
    expect(app.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testPhone("the coach's page opens from the class", (t) async {
    final app = await _open(t, _app());
    await _tap(t, find.text("Daniel's page"));
    expect(_at(app), Routes.studentBook('daniel-reyes'));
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
    final answer = slow(app);
    await t.tap(_yes);
    await t.pump();
    expect(find.textContaining('Could not reach HiCoach'), findsNothing);
    answer();
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/leave'), hasLength(2));
    expect(find.text(_cancelled), findsOneWidget);
    expect(_at(app), Routes.studentHome);
  });

  // The second is an answer lost: it may have been done all the same.
  for (final status in [409, 500]) {
    testPhone("a refused leave of the line says the server's sentence "
        '($status)', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_path/stop_waiting'
              ? errorReply(status, 'class_not_in_line')
              : null,
        ),
      );
      await _tap(t, find.text('Take Ethan off the waiting list'));
      expect(find.text('test message for class_not_in_line'), findsOneWidget);
      expect(app.requestsTo('GET', _path), hasLength(2));
      // Home is as old: read again on the way back.
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _homePath), hasLength(2));
    });
  }

  testPhone('a refused leave of the line, sent again or pulled down, is not '
      'said any more', (t) async {
    var refuse = true;
    final app = await _open(
      t,
      _app(
        reply: (o) => o.path != '$_path/stop_waiting'
            ? null
            : refuse
            ? errorReply(422, 'class_not_in_line')
            : jsonReply(200, {'notice': _leftLine, 'group_class': _class()}),
      ),
    );
    final said = find.text('test message for class_not_in_line');
    final leave = find.text('Take Ethan off the waiting list');
    await _tap(t, leave);
    expect(said, findsOneWidget);
    // The class may have changed meanwhile, so it is read again.
    expect(app.requestsTo('GET', _path), hasLength(2));
    await t.drag(find.byType(Scrollable).first, const Offset(0, 400));
    await t.pumpAndSettle();
    expect(said, findsNothing);

    await _tap(t, leave);
    expect(said, findsOneWidget);
    refuse = false;
    await _tap(t, leave);
    expect(find.text(_leftLine), findsOneWidget);
    expect(said, findsNothing);
  });

  testPhone('while a place in line changes, its other buttons wait', (t) async {
    final app = await _open(t, _app());
    final answer = slow(app);
    await t.tap(
      find.text('Change to "Tell me when there\'s a place" for Ethan'),
    );
    await t.pump();
    for (final label in [
      'Take Ethan off the waiting list',
      'Add to the class',
    ]) {
      expect(
        t
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, label))
            .onPressed,
        isNull,
        reason: label,
      );
    }
    answer();
    await t.pumpAndSettle();
  });

  for (final (what, action, press) in [
    (
      'a place in line',
      'stop_waiting',
      (WidgetTester t) => _tap(t, find.text('Take Ethan off the waiting list')),
    ),
    (
      'a place',
      'leave',
      (WidgetTester t) async {
        await _askToCancel(t);
        await _tap(t, _yes);
      },
    ),
  ]) {
    testPhone('giving up $what in a class that is gone says so and goes to '
        'Lessons', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) =>
              o.path == '$_path/$action' ? errorReply(404, 'not_found') : null,
        ),
      );
      await press(t);
      expect(app.requestsTo('POST', '$_path/$action'), hasLength(1));
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(_at(app), Routes.studentLessons);
    });
  }

  testPhone('Lessons and past lessons are read again after a change', (
    t,
  ) async {
    const historyPath = '$_lessonsPath/history';
    final app = _app(
      reply: (o) => switch (o.path) {
        historyPath => jsonReply(200, _example('history')),
        '$_path/stop_waiting' => jsonReply(200, {
          'notice': _leftLine,
          'group_class': _class({'waits': <Object>[]}),
        }),
        _ => null,
      },
    );
    await app.pump(t);
    final router = app.container.read(routerProvider);
    for (final route in [
      Routes.studentLessons,
      Routes.studentHistory,
      Routes.studentClass(_id),
    ]) {
      unawaited(router.push(route));
      await t.pumpAndSettle();
    }
    int reads(String path) => app.requestsTo('GET', path).length;
    final (lessons, history) = (reads(_lessonsPath), reads(historyPath));
    await _tap(t, find.text('Take Ethan off the waiting list'));
    router.pop();
    await t.pumpAndSettle();
    expect(reads(historyPath), history + 1);
    router.pop();
    await t.pumpAndSettle();
    expect(reads(_lessonsPath), lessons + 1);
  });

  group('Joining', () {
    const joinPath = '$_path/join';
    const waitPath = '$_path/wait';
    const payLine =
        'Payment comes in a later update: on this test site you join without '
        'paying.';
    const cardUrl = 'https://hicoach.app/account/card?return_to=%2Fg%2FK7QM4';
    const joined =
        "Daniel has been told. Chloe and Ethan are in Beginners' "
        'clinic on Wed 16 Dec, 8:00 am.';

    Map<String, dynamic> step([Map<String, dynamic> changes = const {}]) => {
      ...(_class()['join'] as Map<String, dynamic>),
      ...changes,
    };

    /// The class as it reads with nobody to tick but the login.
    Map<String, dynamic> who(Map<String, dynamic> changes) => {
      ...(step()['who'] as Map<String, dynamic>),
      ...changes,
    };

    Finder inSheet(Finder f) =>
        find.descendant(of: find.byType(BottomSheet), matching: f);
    Finder sheetButton(String label) =>
        inSheet(find.widgetWithText(FilledButton, label));
    final send = sheetButton('Add to the class');

    Future<void> openSheet(
      WidgetTester t, [
      String label = 'Add to the class',
    ]) => _tap(t, find.text(label).first);

    ResponseBody? Function(RequestOptions) answering(
      String path,
      ResponseBody Function() answer,
    ) =>
        (o) => o.method == 'POST' && o.path == path ? answer() : null;

    testPhone("the sheet asks who, in the API's words", (t) async {
      await _open(t, _app());
      await openSheet(t);
      for (final text in [
        'Who is joining?',
        'Me, Lisa Moh',
        'Chloe',
        'Add a child',
        payLine,
      ]) {
        expect(inSheet(find.text(text)), findsOneWidget, reason: text);
      }
      expect(send, findsOneWidget);
      // With a child on the login nobody starts ticked, as the API says.
      final ticks = t.widgetList<CheckboxListTile>(
        inSheet(find.byType(CheckboxListTile)),
      );
      expect([for (final c in ticks) c.value], [false, false]);
      expect(inSheet(find.text("A child's name")), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('once joined, the title is in view and read out', (t) async {
      final app = await _open(
        t,
        _app(
          reply: answering(
            joinPath,
            () => jsonReply(200, {
              'notice': null,
              'group_class': _class({'title': 'Your places are booked'}),
            }),
          ),
        ),
      );
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await openSheet(t);
      await _tap(t, inSheet(find.text('Me, Lisa Moh')));
      await _tap(t, inSheet(find.text('Chloe')));
      expect(find.text('Your places are booked').hitTestable(), findsNothing);
      await _tap(t, send);

      expect(app.requestsTo('POST', joinPath), hasLength(1));
      expect(find.text('Your places are booked').hitTestable(), findsOneWidget);
      expect([
        for (final said in t.takeAnnouncements()) said.message,
      ], contains('Your places are booked'));
    });

    testPhone('someone with no children starts ticked', (t) async {
      final page = _page(
        _class({
          'join': step({
            'who': who({
              'myself': {'label': 'Me, Lisa Moh', 'ticked': true, 'in': false},
              'children': <Object>[],
            }),
          }),
        }),
      );
      await _open(t, _app(reply: page));
      await openSheet(t);
      final tick = t.widget<CheckboxListTile>(
        inSheet(find.byType(CheckboxListTile)),
      );
      expect(tick.value, isTrue);
    });

    testPhone('adding a child unticks "Me", once, unless it was set by hand', (
      t,
    ) async {
      final page = _page(
        _class({
          'join': step({
            'who': who({
              'myself': {'label': 'Me, Lisa Moh', 'ticked': true, 'in': false},
              'children': <Object>[],
            }),
          }),
        }),
      );
      await _open(t, _app(reply: page));
      await openSheet(t);
      bool me() => t
          .widget<CheckboxListTile>(
            find.ancestor(
              of: inSheet(find.text('Me, Lisa Moh')),
              matching: find.byType(CheckboxListTile),
            ),
          )
          .value!;
      expect(me(), isTrue);
      await _tap(t, inSheet(find.text('Add a child')));
      expect(me(), isFalse);
      // She joins as well.
      await _tap(t, inSheet(find.text('Me, Lisa Moh')));
      await _tap(t, inSheet(find.text('Add a child')));
      expect(me(), isTrue);
    });

    testPhone('sends who was ticked and each new child with a year, then '
        'shows the class as it now reads', (t) async {
      final app = await _open(
        t,
        _app(
          reply: answering(
            joinPath,
            () => jsonReply(200, {
              'notice': null,
              'group_class': _class({
                'lines': [joined],
                'join': null,
                'buttons': {
                  'join': null,
                  'wait': null,
                  'message': 'Message Daniel',
                  'booking_page': null,
                },
              }),
            }),
          ),
        ),
      );
      await openSheet(t);
      await _tap(t, inSheet(find.text('Chloe')));
      await _tap(t, inSheet(find.text('Add a child')));
      expect(
        inSheet(find.text('Needed for a child you haven\'t added before.')),
        findsOneWidget,
      );
      await t.enterText(inSheet(find.byType(TextField)), '  Ethan ');
      await _tap(t, inSheet(find.text('Choose a year')));
      await t.tap(find.text('2025').last);
      await t.pumpAndSettle();
      // A second new child left empty is not sent.
      await _tap(t, inSheet(find.text('Add a child')));
      // Chloe and two new children: the form takes no more.
      expect(inSheet(find.text('Add a child')), findsNothing);
      await _tap(t, send);

      expect(_sent(app, 'join'), {
        'myself': false,
        'child_names': ['Chloe', 'Ethan'],
        'child_birth_years': [null, 2025],
        'one_week_class': _id,
        'shown': '5f0c',
      });
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.words(joined), findsOneWidget);
      expect(find.text('Add to the class'), findsNothing);
      // No notice came, so none is shown.
      expect(find.byType(SnackBar), findsNothing);
      // Shown as it came back, not read again.
      expect(app.requestsTo('GET', _path), hasLength(1));
      expect(_at(app), Routes.studentClass(_id));
      // Home is read again.
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _homePath), hasLength(2));
    });

    testPhone('two new children keep their own years, and taking one tick '
        'off leaves the other', (t) async {
      final page = _page(
        _class({
          'join': step({
            'who': who({
              'children': [
                {'name': 'Chloe', 'in': false},
                {'name': 'Ethan', 'in': false},
              ],
              'most_children': 6,
            }),
          }),
        }),
      );
      final app = await _open(t, _app(reply: page));
      await openSheet(t);
      await _tap(t, inSheet(find.text('Chloe')));
      await _tap(t, inSheet(find.text('Ethan')));
      await _tap(t, inSheet(find.text('Chloe')));
      for (final (i, (name, year)) in [
        ('Mia', '2025'),
        ('Leo', '2024'),
      ].indexed) {
        await _tap(t, inSheet(find.text('Add a child')));
        await t.enterText(inSheet(find.byType(TextField)).at(i), name);
        await _tap(t, inSheet(find.text('Choose a year')));
        await t.tap(find.text(year).last);
        await t.pumpAndSettle();
      }
      await _tap(t, send);
      expect(_sent(app, 'join'), {
        'myself': false,
        'child_names': ['Ethan', 'Mia', 'Leo'],
        'child_birth_years': [null, 2025, 2024],
        'one_week_class': _id,
        'shown': '5f0c',
      });
    });

    testPhone('a child who has a place is ticked, says so, can not be changed '
        'and is not sent again', (t) async {
      final semantics = t.ensureSemantics();
      final page = _page(
        _class({
          'join': step({
            'who': who({
              'children': [
                {'name': 'Chloe', 'in': true},
                {'name': 'Ethan', 'in': false},
              ],
            }),
          }),
        }),
      );
      final sent = answering(
        joinPath,
        () => jsonReply(200, {
          'notice': null,
          'group_class': _class({'join': null}),
        }),
      );
      final app = await _open(t, _app(reply: (o) => sent(o) ?? page(o)));
      await openSheet(t);
      expect(inSheet(find.text('Has a place')), findsOneWidget);
      expect(
        t.getSemantics(inSheet(find.text('Chloe'))),
        isSemantics(
          label: 'Chloe\nHas a place',
          hasCheckedState: true,
          isChecked: true,
          hasTapAction: false,
        ),
      );
      // Tapping her changes nothing; Ethan can be ticked.
      await _tap(t, inSheet(find.text('Chloe')));
      await _tap(t, inSheet(find.text('Ethan')));
      final ticks = t.widgetList<CheckboxListTile>(
        inSheet(find.byType(CheckboxListTile)),
      );
      expect([for (final c in ticks) c.value], [false, true, true]);
      await _tap(t, send);
      expect(_sent(app, 'join'), {
        'myself': false,
        'child_names': ['Ethan'],
        'child_birth_years': [null],
        'one_week_class': _id,
        'shown': '5f0c',
      });
      semantics.dispose();
    });

    testPhone('sends back who the page said this week only for', (t) async {
      const line =
          'Joining gives you a place in the class every week. Adding Chloe '
          'back is for Wed 16 Dec only: you pay for that class, and Lisa '
          'still pays for the other weeks.';
      final page = _page(
        _class({
          'join': step({
            'one_week': ['chloe-id'],
            'one_week_class': 'class-16-dec',
            'lines': [line],
          }),
        }),
      );
      final sent = answering(
        joinPath,
        () => jsonReply(200, {
          'notice': null,
          'group_class': _class({'join': null}),
        }),
      );
      final app = await _open(t, _app(reply: (o) => sent(o) ?? page(o)));
      await openSheet(t);
      expect(inSheet(find.text(line)), findsOneWidget);
      await _tap(t, inSheet(find.text('Chloe')));
      await _tap(t, send);
      expect(_sent(app, 'join'), {
        'myself': false,
        'child_names': ['Chloe'],
        'child_birth_years': [null],
        'one_week': ['chloe-id'],
        'one_week_class': 'class-16-dec',
        'shown': '5f0c',
      });
    });

    testWidgets('one with a place fits a 390x844 phone at 200% text', (
      t,
    ) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(
        t,
        _app(
          reply: _page(
            _class({
              'join': step({
                'who': who({
                  'children': [
                    {'name': 'Chloe', 'in': true},
                  ],
                }),
              }),
            }),
          ),
        ),
      );
      await openSheet(t);
      expect(t.takeException(), isNull);
      expect(inSheet(find.text('Has a place')), findsOneWidget);
      for (final tile in t.widgetList(inSheet(find.byType(CheckboxListTile)))) {
        expect(t.getSize(find.byWidget(tile)).height, greaterThanOrEqualTo(48));
      }
    });

    testPhone('everyone listed has a place: all ticked and fixed, and a new '
        "child's name is asked for", (t) async {
      await _open(
        t,
        _app(
          reply: _page(
            _class({
              'join': step({
                'who': who({
                  'myself': {
                    'label': 'Me, Lisa Moh',
                    'ticked': false,
                    'in': true,
                  },
                  'children': [
                    {'name': 'Chloe', 'in': true},
                  ],
                }),
              }),
            }),
          ),
        ),
      );
      await openSheet(t);
      expect(inSheet(find.text('Has a place')), findsNWidgets(2));
      final ticks = t.widgetList<CheckboxListTile>(
        inSheet(find.byType(CheckboxListTile)),
      );
      expect([for (final c in ticks) c.value], [true, true]);
      expect(inSheet(find.text("A child's name")), findsOneWidget);
    });

    testPhone('a new child is asked for at once when there is nobody to '
        'tick', (t) async {
      await _open(
        t,
        _app(
          reply: _page(
            _class({
              'join': step({
                'who': who({
                  'myself': {
                    'label': 'Me, Lisa Moh',
                    'ticked': false,
                    'in': false,
                  },
                  'children': <Object>[],
                }),
              }),
            }),
          ),
        ),
      );
      await openSheet(t);
      expect(inSheet(find.text("A child's name")), findsOneWidget);
      expect(inSheet(find.text("That child's birth year")), findsOneWidget);
    });

    group('the coach changed the class while the page was open', () {
      const changed =
          'Something about this class has changed, so no place is booked yet. '
          'Check it and press again.';
      Map<String, dynamic> dearer(Map<String, dynamic>? join) => _class({
        'rows': [
          {'label': 'Place', 'value': 'Bishan Sports Hall', 'maps_url': null},
        ],
        'notes': [
          {
            'label': 'What each student pays',
            'lines': ['2 students: S\$90 each'],
          },
        ],
        'join': join,
      });

      /// The first press is refused; the class then reads as [now].
      Future<TestApp> press(WidgetTester t, Map<String, dynamic> now) async {
        var presses = 0;
        final app = await _open(
          t,
          _app(
            reply: (o) => switch ((o.method, o.path)) {
              ('POST', joinPath) when presses++ == 0 => jsonReply(409, {
                'error': {'code': 'shown_changed', 'message': changed},
              }),
              ('POST', joinPath) => jsonReply(200, {
                'notice': null,
                'group_class': _class({'title': 'Your places are booked'}),
              }),
              ('GET', _path) when presses > 0 => jsonReply(200, now),
              _ => null,
            },
          ),
        );
        await openSheet(t);
        await _tap(t, inSheet(find.text('Chloe')));
        await _tap(t, send);
        return app;
      }

      testPhone('the sheet says so and shows it as it is now, with the same '
          'people ticked, and one more press joins', (t) async {
        final app = await press(
          t,
          dearer(
            step({
              'shown': 'now',
              'shown_card': 'Mastercard ending 1111',
              'lines': ['Paying with Mastercard ending 1111.'],
            }),
          ),
        );
        for (final text in [
          'Paying with Mastercard ending 1111.',
          changed,
          'Bishan Sports Hall',
          '2 students: S\$90 each',
        ]) {
          expect(inSheet(find.words(text)), findsOneWidget, reason: text);
        }
        expect(t.takeException(), isNull);
        await _tap(t, send);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('Your places are booked'), findsOneWidget);
        expect(
          app.requestsTo('POST', joinPath).last.data,
          containsPair('shown_card', 'Mastercard ending 1111'),
        );
        expect(
          [
            for (final r in app.requestsTo('POST', joinPath))
              [(r.data as Map)['shown'], (r.data as Map)['child_names']],
          ],
          [
            [
              '5f0c',
              ['Chloe'],
            ],
            [
              'now',
              ['Chloe'],
            ],
          ],
        );
      });

      testPhone('when a card is needed by then, the sheet closes and the page '
          'says so', (t) async {
        await press(
          t,
          dearer(
            step({
              'shown': 'now',
              'blocked': {
                'line': 'Classes are paid by card.',
                'button': 'Add a card to join',
                'web_url': cardUrl,
              },
            }),
          ),
        );
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.words(changed), findsOneWidget);
      });

      testPhone('the sheet closed while the class is read again: the page says '
          'so', (t) async {
        late final TestApp app;
        late final void Function() read;
        app = _app(
          reply: answering(joinPath, () {
            read = slow(app);
            return errorReply(409, 'shown_changed');
          }),
        );
        await _open(t, app);
        await openSheet(t);
        await t.tap(send);
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(app.requestsTo('GET', _path), hasLength(2));
        await t.tapAt(const Offset(195, 20));
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        read();
        await t.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('test message for shown_changed'), findsOneWidget);
      });

      testPhone("when it can't be joined any more, the sheet closes and the "
          'page says so', (t) async {
        await press(t, dearer(null));
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.words(changed), findsOneWidget);
        expect(find.words('Bishan Sports Hall'), findsOneWidget);
      });
    });

    testPhone(
      'a refusal that comes once the sheet was closed is said on the page',
      (t) async {
        final gate = Completer<void>();
        final app = await _open(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == joinPath
                ? errorReply(409, 'closed')
                : null,
          ),
        );
        await openSheet(t);
        app.adapter.hold = gate.future;
        await t.tap(send);
        await t.pump();
        // The sheet closed by hand while the answer is on its way.
        await t.tapAt(const Offset(195, 20));
        await t.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        app.adapter.hold = null;
        gate.complete();
        await t.pumpAndSettle();
        expect(find.text(_late), findsOneWidget);
        expect(_at(app), Routes.studentClass(_id));
        // The class is read again.
        expect(app.requestsTo('GET', _path), hasLength(2));
      },
    );

    testPhone('sends once, with a spinner, however often it is tapped', (
      t,
    ) async {
      final gate = Completer<void>();
      final app = await _open(
        t,
        _app(
          reply: answering(
            joinPath,
            () => jsonReply(200, {
              'notice': 'Chloe is in.',
              'group_class': _class(),
            }),
          ),
        ),
      );
      await openSheet(t);
      await _tap(t, inSheet(find.text('Add a child')));
      app.adapter.hold = gate.future;
      await t.tap(send);
      await t.pump();
      await t.tap(send, warnIfMissed: false);
      await t.pump();
      expect(t.widget<FilledButton>(send).onPressed, isNull);
      expect(
        t.widget<TextField>(inSheet(find.byType(TextField))).enabled,
        isFalse,
      );
      expect(inSheet(find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(
        t
            .widget<CheckboxListTile>(
              inSheet(find.byType(CheckboxListTile).first),
            )
            .onChanged,
        isNull,
      );
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', joinPath), hasLength(1));
      // A notice the API gives is said.
      expect(find.text('Chloe is in.'), findsOneWidget);
    });

    testPhone('a double tap joins once', (t) async {
      final app = await _open(
        t,
        _app(
          reply: answering(
            joinPath,
            () => jsonReply(200, {'notice': null, 'group_class': _class()}),
          ),
        ),
      );
      await openSheet(t);
      await t.tap(send);
      await t.tap(send);
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', joinPath), hasLength(1));
    });

    const placeUrl =
        'https://hicoach.app/account/pay/class/'
        '00000000-0000-4000-8000-000000000602?return_to=%2Fg%2FK7QM4';
    for (final (code, url, button, screen) in [
      ('card_needed', cardUrl, 'Your card', Routes.studentCard),
      ('card_declined', cardUrl, 'Change your card', Routes.studentCard),
      ('payment_owed', cardUrl, 'Your card', Routes.studentCard),
      (
        'card_needs_approval',
        placeUrl,
        'Approve the payment',
        Routes.studentClassPlacePayment('00000000-0000-4000-8000-000000000602'),
      ),
    ]) {
      testPhone('$code says the sentence with a button to the app\'s own '
          'screen, and reads the class again on the way back', (t) async {
        final sharing = FakeSharing();
        final app = await _open(
          t,
          _app(
            sharing: sharing,
            reply: answering(
              joinPath,
              () => jsonReply(409, {
                'error': {
                  'code': code,
                  'message': 'test message for $code',
                  'web_url': url,
                },
              }),
            ),
          ),
        );
        await openSheet(t);
        await _tap(t, send);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('test message for $code'), findsOneWidget);
        expect(app.requestsTo('GET', _path), hasLength(1));
        // Joining again stays possible, as the quieter button.
        expect(
          find.widgetWithText(OutlinedButton, 'Add to the class'),
          findsOneWidget,
        );
        // The refusal's, above the page's own approval box.
        await _tap(t, find.widgetWithText(FilledButton, button).first);
        expect(_at(app), screen);
        expect(sharing.opened, isEmpty);
        app.container.read(routerProvider).pop();
        await t.pumpAndSettle();
        expect(app.requestsTo('GET', _path), hasLength(2));
      });
    }

    testPhone('another refusal says the sentence and reads the class again', (
      t,
    ) async {
      var refused = false;
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('POST', joinPath) => () {
              refused = true;
              return errorReply(409, 'class_full');
            }(),
            ('GET', _path) when refused => jsonReply(
              200,
              _class({
                'title': 'This class is full',
                'join': null,
                'buttons': {
                  'join': null,
                  'wait': null,
                  'message': 'Message Daniel',
                  'booking_page': null,
                },
              }),
            ),
            _ => null,
          },
        ),
      );
      await openSheet(t);
      await _tap(t, send);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('test message for class_full'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, openOnTheWebsite), findsNothing);
      expect(app.requestsTo('GET', _path), hasLength(2));
      expect(find.text('This class is full'), findsOneWidget);
    });

    testPhone('a refusal is on the screen though the button was far down', (
      t,
    ) async {
      final app = _app(
        reply: answering(joinPath, () => errorReply(409, 'class_full')),
      );
      t.view.physicalSize = const Size(390, 700);
      await _open(t, app);
      final lines = find.textContaining('Daniel has been told.');
      await openSheet(t);
      expect(lines.hitTestable(), findsNothing);
      await _tap(t, send);
      final said = find.text('test message for class_full');
      expect(said.hitTestable(), findsOneWidget);
      // Asked again, it isn't said behind the sheet.
      await openSheet(t);
      expect(said, findsNothing);
    });

    testPhone('a refusal of what was ticked or typed stays in the sheet, '
        'which keeps it', (t) async {
      final app = await _open(
        t,
        _app(
          reply: answering(joinPath, () => errorReply(422, 'child_birth_year')),
        ),
      );
      await openSheet(t);
      await _tap(t, inSheet(find.text('Add a child')));
      await t.enterText(inSheet(find.byType(TextField)), 'Ethan');
      await _tap(t, send);
      expect(
        inSheet(find.text('test message for child_birth_year')),
        findsOneWidget,
      );
      expect(inSheet(find.text('Ethan')), findsOneWidget);
      expect(t.widget<FilledButton>(send).onPressed, isNotNull);
      // The class is read again too.
      expect(app.requestsTo('GET', _path), hasLength(2));
    });

    testPhone('a refusal, then the sheet closed: a screen reader is not told '
        'the title as if someone had joined', (t) async {
      await _open(
        t,
        _app(
          reply: answering(joinPath, () => errorReply(422, 'child_birth_year')),
        ),
      );
      await openSheet(t);
      await _tap(t, send);
      t.takeAnnouncements();
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect([
        for (final said in t.takeAnnouncements()) said.message,
      ], isNot(contains('Your place is booked')));
    });

    testPhone('with no connection it can be sent again from the sheet', (
      t,
    ) async {
      var tries = 0;
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('POST', joinPath) when tries++ == 0 => offline(o),
            ('POST', joinPath) => jsonReply(200, {
              'notice': null,
              'group_class': _class(),
            }),
            _ => null,
          },
        ),
      );
      await openSheet(t);
      await _tap(t, send);
      expect(
        inSheet(
          find.text(
            'Could not reach HiCoach. Check your connection and try again.',
          ),
        ),
        findsOneWidget,
      );
      await _tap(t, send);
      expect(app.requestsTo('POST', joinPath), hasLength(2));
      expect(find.byType(BottomSheet), findsNothing);
    });

    testPhone('blocked: the line and its button to "Your card", nothing to '
        'tick or send', (t) async {
      const line = 'Lessons are paid by card. Add a card to join.';
      final sharing = FakeSharing();
      final app = await _open(
        t,
        _app(
          sharing: sharing,
          reply: _page(
            _class({
              'join': step({
                'blocked': {
                  'line': line,
                  'button': 'Add a card to join',
                  'web_url': cardUrl,
                },
              }),
            }),
          ),
        ),
      );
      await openSheet(t);
      expect(inSheet(find.text(line)), findsOneWidget);
      expect(inSheet(find.byType(CheckboxListTile)), findsNothing);
      expect(send, findsNothing);
      await _tap(t, sheetButton('Add a card to join'));
      expect(_at(app), Routes.studentCard);
      expect(sharing.opened, isEmpty);
      expect(find.byType(BottomSheet), findsNothing);
      expect(app.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      // Back from "Your card", the class is read again: with a card now, the
      // sheet has its form.
      expect(app.requestsTo('GET', _path), hasLength(1));
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _path), hasLength(2));
      expect(find.byType(BottomSheet), findsNothing);
    });

    testPhone('a card saved to join comes back to the sheet, with the join '
        'button left to tap', (t) async {
      var saved = false;
      final app = await _open(
        t,
        _app(
          reply: (options) => _page(
            _class({
              'join': step(
                saved
                    ? const {}
                    : {
                        'blocked': {
                          'line': 'Classes are paid by card.',
                          'button': 'Add a card to join',
                          'web_url': cardUrl,
                        },
                      },
              ),
            }),
          )(options),
        ),
      );
      await openSheet(t);
      await _tap(t, sheetButton('Add a card to join'));
      expect(_at(app), Routes.studentCard);
      // As "Your card" does once Airwallex has the card.
      saved = true;
      app.container.read(routerProvider).pop(true);
      await t.pumpAndSettle();
      expect(send, findsOneWidget);
      expect(app.requestsTo('POST', joinPath), isEmpty);
      await _tap(t, send);
      expect(app.requestsTo('POST', joinPath), hasLength(1));
    });

    testPhone('a card saved for a class that is full by then says so', (
      t,
    ) async {
      var saved = false;
      final app = await _open(
        t,
        _app(
          reply: (o) => _page(
            _class({
              'join': saved
                  ? null
                  : step({
                      'blocked': {
                        'line': 'Classes are paid by card.',
                        'button': 'Add a card to join',
                        'web_url': cardUrl,
                      },
                    }),
            }),
          )(o),
        ),
      );
      await openSheet(t);
      await _tap(t, sheetButton('Add a card to join'));
      saved = true;
      app.container.read(routerProvider).pop(true);
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Your card is saved.'), findsOneWidget);
    });

    testPhone('joined after leaving, with a payment the bank wants approved: '
        'that is said', (t) async {
      final app = await _open(
        t,
        _app(
          reply: answering(
            joinPath,
            () => jsonReply(200, {'notice': null, 'group_class': _class()}),
          ),
        ),
      );
      await openSheet(t);
      await answeredAfter(
        t,
        app,
        send,
        () => goTo(t, app, Routes.studentAccount),
      );
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.textContaining('Your bank wants you to approve'),
        ),
        findsOneWidget,
      );
    });

    testPhone('a class that is gone says so and goes to Lessons', (t) async {
      final app = await _open(
        t,
        _app(reply: answering(joinPath, () => errorReply(404, 'not_found'))),
      );
      await openSheet(t);
      await _tap(t, send);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(_at(app), Routes.studentLessons);
    });

    testPhone('signed out meanwhile, it goes to Sign in without a failure', (
      t,
    ) async {
      final app = await _open(
        t,
        _app(reply: answering(joinPath, () => errorReply(401, 'unauthorized'))),
      );
      await openSheet(t);
      await _tap(t, send);
      expect(find.text('test message for unauthorized'), findsNothing);
      expect(_at(app), Routes.signIn);
    });

    const waitLine =
        'Automatic joining stops 3 hours before the class. After that, '
        'everyone on the list is told when a place opens.';
    const automaticLine =
        "You're in the class as soon as a place opens and you're first in "
        'line.';
    const tellLine =
        'We tell you and everyone else who asked. The first to join the '
        'class gets the place.';
    const pickLine =
        'Choose "Join automatically" or "Tell me when there\'s a place".';
    final waitSend = sheetButton('Join the waiting list');

    /// A full class whose waiting list can be joined; [answer] to the wait.
    TestApp fullClass([ResponseBody Function()? answer]) => _app(
      reply: (o) => switch ((o.method, o.path)) {
        ('GET', _path) => jsonReply(
          200,
          _class({
            'state': 'full',
            'title': 'This class is full',
            'waits': <Object>[],
            'approvals': <Object>[],
            'learners': <Object>[],
            'buttons': {
              'join': null,
              'wait': 'Join the waiting list',
              'message': 'Message Daniel',
              'booking_page': null,
            },
            'join': null,
            'wait': step({
              'api_path': waitPath,
              'who': who({'label': 'Who is joining the waiting list?'}),
              'lines': [waitLine],
              'ways': {
                'label': 'When a place opens',
                'options': [
                  {
                    'way': 'automatic',
                    'label': 'Join automatically',
                    'line': automaticLine,
                  },
                  {
                    'way': 'tell',
                    'label': "Tell me when there's a place",
                    'line': tellLine,
                  },
                ],
              },
              'button': 'Join the waiting list',
            }),
          }),
        ),
        ('POST', waitPath) =>
          answer?.call() ??
              jsonReply(200, {'notice': null, 'group_class': _class()}),
        _ => null,
      },
    );

    Future<TestApp> openWaitSheet(WidgetTester t, [TestApp? app]) async {
      final opened = await _open(t, app ?? fullClass());
      await openSheet(t, 'Join the waiting list');
      return opened;
    }

    // On the answer the backend's own test checks
    // (docs/api/examples/student_group_class_full.json), not one made up here.
    testPhone('a full class opens as the API sends it, waiting list and all', (
      t,
    ) async {
      await _open(
        t,
        _app(
          reply: (o) => (o.method, o.path) == ('GET', _path)
              ? jsonReply(200, _example('group_class_full'))
              : null,
        ),
      );
      expect(find.text('This class is full'), findsOneWidget);
      await openSheet(t, 'Join the waiting list');
      expect(inSheet(find.text('Me, Lisa Moh')), findsOneWidget);
    });

    testPhone("a full class's waiting list has its own sheet, which asks "
        "who and which of the two ways, in the API's words", (t) async {
      await _open(t, fullClass());
      expect(find.text('Add to the class'), findsNothing);
      await openSheet(t, 'Join the waiting list');
      for (final text in [
        'Who is joining the waiting list?',
        'When a place opens',
        'Join automatically',
        automaticLine,
        "Tell me when there's a place",
        tellLine,
        waitLine,
      ]) {
        expect(inSheet(find.text(text)), findsOneWidget, reason: text);
      }
      // Neither way is picked for the person.
      expect(
        t
            .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
            .groupValue,
        isNull,
      );
    });

    for (final (label, way) in [
      ('Join automatically', 'automatic'),
      ("Tell me when there's a place", 'tell'),
    ]) {
      testPhone('"$label" is sent as the way, once on a double tap', (t) async {
        final app = await openWaitSheet(t);
        await _tap(t, inSheet(find.text('Me, Lisa Moh')));
        await _tap(t, inSheet(find.text(label)));
        await t.ensureVisible(waitSend);
        await t.pumpAndSettle();
        await t.tap(waitSend);
        await t.pump();
        await t.tap(waitSend, warnIfMissed: false);
        await t.pumpAndSettle();
        expect(app.requestsTo('POST', waitPath), hasLength(1));
        expect(_sent(app, 'wait'), {
          'way': way,
          'myself': true,
          'child_names': <Object>[],
          'child_birth_years': <Object>[],
          'one_week_class': _id,
          'shown': '5f0c',
        });
        expect(find.text('Your place is booked'), findsOneWidget);
      });
    }

    testPhone('with no way picked the API says to choose one, and the sheet '
        'stays for the choice', (t) async {
      var refuse = true;
      final app = await openWaitSheet(
        t,
        fullClass(
          () => refuse
              ? jsonReply(422, {
                  'error': {'code': 'class_way', 'message': pickLine},
                })
              : jsonReply(200, {'notice': null, 'group_class': _class()}),
        ),
      );
      await _tap(t, waitSend);
      expect(_sent(app, 'wait')['way'], isNull);
      expect(inSheet(find.text(pickLine)), findsOneWidget);
      refuse = false;
      await _tap(t, inSheet(find.text("Tell me when there's a place")));
      await _tap(t, waitSend);
      expect(
        app.requestsTo('POST', waitPath).last.data,
        containsPair('way', 'tell'),
      );
      expect(find.byType(BottomSheet), findsNothing);
    });

    testPhone('the two ways wait while it is being sent', (t) async {
      final app = await openWaitSheet(t);
      await _tap(t, inSheet(find.text('Join automatically')));
      final answer = slow(app);
      await t.ensureVisible(waitSend);
      await t.tap(waitSend);
      await t.pump();
      final tell = inSheet(find.text("Tell me when there's a place"));
      await t.tap(tell, warnIfMissed: false);
      await t.pump();
      expect(
        t
            .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
            .groupValue,
        'automatic',
      );
      expect(
        t
            .widgetList<RadioListTile<String>>(
              find.byType(RadioListTile<String>),
            )
            .map((way) => way.enabled),
        everyElement(isFalse),
      );
      answer();
      await t.pumpAndSettle();
    });

    testPhone('a screen reader hears the two ways as one choice, each with '
        'what it means', (t) async {
      final semantics = t.ensureSemantics();
      await openWaitSheet(t);
      expect(
        find.semantics
            .byLabel('When a place opens')
            .evaluate()
            .single
            .flagsCollection
            .isHeader,
        isTrue,
      );
      // The name, what it means and the radio are one node.
      Matcher way(String label, String line, bool on) => isSemantics(
        label: '$label\n$line',
        hasCheckedState: true,
        isChecked: on,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
        hasEnabledState: true,
        isEnabled: true,
      );
      SemanticsNode option(String label) =>
          t.getSemantics(inSheet(find.text(label)));
      const tell = "Tell me when there's a place";
      expect(
        option('Join automatically'),
        way('Join automatically', automaticLine, false),
      );
      expect(option(tell), way(tell, tellLine, false));
      await _tap(t, inSheet(find.text(tell)));
      expect(option(tell), way(tell, tellLine, true));
      expect(
        option('Join automatically'),
        way('Join automatically', automaticLine, false),
      );
      // Each way is at least 48 high to tap.
      for (final tile in t.widgetList(
        inSheet(find.byType(RadioListTile<String>)),
      )) {
        expect(t.getSize(find.byWidget(tile)).height, greaterThanOrEqualTo(48));
      }
      semantics.dispose();
    });

    testWidgets('the two ways fit a 390x844 phone at 200% text', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await openWaitSheet(t);
      expect(t.takeException(), isNull);
      final scrollable = inSheet(find.byType(Scrollable)).first;
      await t.scrollUntilVisible(
        inSheet(find.text("Tell me when there's a place")),
        200,
        scrollable: scrollable,
      );
      await t.tap(inSheet(find.text("Tell me when there's a place")));
      await t.scrollUntilVisible(waitSend, 200, scrollable: scrollable);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(waitSend);
      await t.pumpAndSettle();
      expect(_sent(app, 'wait')['way'], 'tell');
      expect(t.takeException(), isNull);
    });

    testPhone('a screen reader hears the heading, each tick and the button', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      SemanticsNode node(String label) =>
          find.semantics.byLabel(label).evaluate().single;
      await _open(t, _app());
      await openSheet(t);
      expect(node('Who is joining?').flagsCollection.isHeader, isTrue);
      // The name and its tick are one node.
      Matcher ticked(String label, bool on) => isSemantics(
        label: label,
        hasCheckedState: true,
        isChecked: on,
        hasTapAction: true,
      );
      SemanticsNode tick(String label) =>
          t.getSemantics(inSheet(find.text(label)));
      expect(tick('Me, Lisa Moh'), ticked('Me, Lisa Moh', false));
      expect(tick('Chloe'), ticked('Chloe', false));
      await _tap(t, inSheet(find.text('Chloe')));
      expect(tick('Chloe'), ticked('Chloe', true));
      expect(node('Add a child').flagsCollection.isButton, isTrue);
      expect(
        t.getSemantics(inSheet(find.bySemanticsLabel('Add to the class'))),
        isSemantics(isButton: true, hasTapAction: true),
      );
      semantics.dispose();
    });

    testWidgets('fits a 390x844 phone at 200% text, with a new child', (
      t,
    ) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(t, _app());
      await openSheet(t);
      expect(t.takeException(), isNull);
      await _tap(t, inSheet(find.text('Add a child')));
      await t.scrollUntilVisible(
        send,
        200,
        scrollable: inSheet(find.byType(Scrollable)).first,
      );
      await t.pumpAndSettle();
      expect(send, findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testPhone('with reduce motion the sheet opens at once and the spinner '
        'stands still', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final gate = Completer<void>();
      final app = await _open(t, _app());
      await t.ensureVisible(find.text('Add to the class'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add to the class'));
      await t.pump();
      expect(send, findsOneWidget);
      // A sheet takes no tap while a double tap lasts.
      await t.pumpAndSettle();
      app.adapter.hold = gate.future;
      await t.tap(send);
      // Settles while the answer is on its way: nothing turns.
      await t.pumpAndSettle();
      final spinner = t.widget<CircularProgressIndicator>(
        inSheet(find.byType(CircularProgressIndicator)),
      );
      expect(spinner.value, isNotNull);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
    });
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

  testPhone('while a payment waits for the bank, approving it is the one main '
      'button', (t) async {
    Finder join(Type button) => find.widgetWithText(button, 'Add to the class');
    await _open(t, _app());
    expect(
      find.widgetWithText(FilledButton, 'Approve the payment'),
      findsOneWidget,
    );
    expect(join(OutlinedButton), findsOneWidget);
    expect(join(FilledButton), findsNothing);

    await _open(t, _app(reply: _page(_class({'approvals': <Object>[]}))));
    expect(join(FilledButton), findsOneWidget);
  });

  testPhone('refused for want of a card, "Your card" is the one main button', (
    t,
  ) async {
    final open = _page(_class({'approvals': <Object>[]}));
    await _open(
      t,
      _app(
        reply: (o) => o.path == '$_path/wait_way'
            ? jsonReply(409, {
                'error': {
                  'code': 'card_needed',
                  'message': 'Add a card before you join.',
                  'web_url': 'https://hicoach.app/account/card',
                },
              })
            : open(o),
      ),
    );
    await _tap(
      t,
      find.text('Change to "Tell me when there\'s a place" for Ethan'),
    );
    expect(find.widgetWithText(FilledButton, 'Your card'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Add to the class'),
      findsOneWidget,
    );
  });

  testPhone('"Invite a friend" opens the sheet a link is sent from', (t) async {
    final sharing = FakeSharing();
    await _open(t, _app(sharing: sharing));
    final invite = _class()['invite'] as Map<String, dynamic>;
    final share = invite['share'] as Map<String, dynamic>;
    expect(find.text('Bring a friend'), findsOneWidget);
    expect(find.text(invite['line'] as String), findsOneWidget);
    await _tap(t, find.text('Invite a friend'));
    expect(find.text(share['heading'] as String), findsOneWidget);
    expect(find.text(share['message'] as String), findsOneWidget);
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    expect(sharing.copied, ['https://hicoach.app/g/K7QM4-XP2RD']);
  });

  group('opened by its link', () {
    const byCode = '/api/v1/student/group_classes/K7QM4-XP2RD';

    /// The class for someone who isn't in it yet.
    Map<String, dynamic> open() => _class({
      'state': 'open',
      'title': "Beginners' clinic with Daniel Reyes",
      'lines': <Object>[],
      'waits': <Object>[],
      'approvals': <Object>[],
      'learners': <Object>[],
      'invite': null,
      'buttons': {
        'join': 'Join the class',
        'wait': null,
        'message': 'Message Daniel',
        'booking_page': null,
      },
      'join': {
        ..._class()['join'] as Map<String, dynamic>,
        'api_path': '$byCode/join',
        'button': 'Join the class',
      },
    });

    Future<TestApp> openLink(WidgetTester t, TestApp app, {String? week}) =>
        _open(t, app, at: Routes.studentClassLink('K7QM4-XP2RD', week: week));

    for (final (name, platform) in [
      ('a phone', TargetPlatform.android),
      ("a computer's browser", TargetPlatform.linux),
    ]) {
      testPhone('once joined, the page is back at its title on $name', (
        t,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await openLink(
            t,
            _app(
              reply: (o) => switch ((o.method, o.path)) {
                ('GET', byCode) => jsonReply(200, open()),
                ('POST', '$byCode/join') => jsonReply(200, {
                  'notice': null,
                  'group_class': _class(),
                }),
                _ => null,
              },
            ),
          );
          t.view.physicalSize = const Size(390, 600);
          await t.pumpAndSettle();
          await _tap(t, find.text('Join the class'));
          await _tap(t, find.text('Join the class').last);
          expect(
            find.text('Your place is booked').hitTestable(),
            findsOneWidget,
          );
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    testPhone('with reduce motion it is back at its title at once', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await openLink(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', byCode) => jsonReply(200, open()),
            ('POST', '$byCode/join') => jsonReply(200, {
              'notice': null,
              'group_class': _class(),
            }),
            _ => null,
          },
        ),
      );
      t.view.physicalSize = const Size(390, 600);
      await t.pumpAndSettle();
      await _tap(t, find.text('Join the class'));
      final scroll = Scrollable.of(
        t.element(find.text('Message Daniel', skipOffstage: false)),
      ).position;
      final places = <double>{};
      scroll.addListener(() => places.add(scroll.pixels));
      await _tap(t, find.text('Join the class').last);
      expect(places, {0});
    });

    testPhone('it can be joined from there; a place then goes by the class, '
        'not the link', (t) async {
      final app = await openLink(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', byCode) => jsonReply(200, open()),
            ('POST', '$byCode/join') => jsonReply(200, {
              'notice': null,
              'group_class': _class(),
            }),
            ('POST', '$_path/leave') => jsonReply(200, {
              'notice': _cancelled,
              'group_class': null,
            }),
            _ => null,
          },
        ),
      );
      expect(app.requestsTo('GET', byCode).single.queryParameters, isEmpty);
      await _tap(t, find.text('Join the class'));
      await _tap(t, find.text('Join the class').last);
      expect(app.requestsTo('POST', '$byCode/join'), hasLength(1));
      expect(find.text('Your place is booked'), findsOneWidget);

      await _tap(t, find.text("Cancel Chloe's place"));
      await _tap(t, _yes);
      expect(app.requestsTo('POST', '$_path/leave'), hasLength(1));
      expect(find.text(_cancelled), findsOneWidget);
    });

    testPhone('another week of a weekly class is asked for', (t) async {
      final app = await openLink(
        t,
        _app(reply: (o) => o.path == byCode ? jsonReply(200, _class()) : null),
        week: '2026-12-30',
      );
      expect(app.requestsTo('GET', byCode).single.queryParameters, {
        'week': '2026-12-30',
      });
    });

    testPhone('once its time is taken, its button opens the booking page', (
      t,
    ) async {
      const label = "Go to Daniel's booking page";
      final app = await openLink(
        t,
        _app(
          reply: (o) => o.path == byCode
              ? jsonReply(200, {
                  ..._closed('taken', 'This time has been taken', []),
                  'buttons': {
                    'join': null,
                    'wait': null,
                    'message': 'Message Daniel',
                    'booking_page': label,
                  },
                })
              : null,
        ),
      );
      await _tap(t, find.text(label));
      expect(_at(app), Routes.studentBook('daniel-reyes'));
    });

    testPhone('the coach, who has nobody to message, sees no Message', (
      t,
    ) async {
      await openLink(
        t,
        _app(
          reply: (o) => o.path == byCode
              ? jsonReply(200, {
                  ...open(),
                  'buttons': {
                    'join': 'Join the class',
                    'wait': null,
                    'message': null,
                    'booking_page': null,
                  },
                })
              : null,
        ),
      );
      expect(find.text('Message Daniel'), findsNothing);
      expect(t.takeException(), isNull);
    });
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
    expect(find.text('test message for not_found'), findsOneWidget);
    expect(find.text('Go to your lessons'), findsOneWidget);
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

  group("my coach didn't show up", () {
    const tile = "My coach didn't show up";
    const back = 'Daniel is here now';
    const noShow = '$_path/no_show';
    const said = "Daniel has your report. You'll be told when Daniel answers.";
    const waiting =
        "You reported that Daniel didn't show up for Chloe. Daniel can answer "
        'until midnight.';
    const late = 'test message for not_reportable';
    final open = _class({
      'report_no_show': [
        {'learner_id': _chloe, 'label': tile, 'api_path': noShow},
      ],
    });
    final reported = _class({
      'lines': [waiting],
      'take_back_no_show': [
        {'learner_id': _chloe, 'label': back, 'api_path': '$noShow/take_back'},
      ],
    });

    /// The class on now: what it reads follows what was sent.
    TestApp app({ResponseBody Function()? send, ResponseBody Function()? ask}) {
      var now = open;
      return _app(
        reply: (o) {
          if (o.path == noShow && o.method == 'GET') {
            return ask?.call() ?? jsonReply(200, _example('class_no_show'));
          }
          if (o.path == noShow && send != null) return send();
          if (o.path == noShow || o.path == '$noShow/take_back') {
            now = o.path == noShow ? reported : open;
            return jsonReply(200, {
              'notice': o.path == noShow ? said : 'The report is taken back.',
              'group_class': now,
            });
          }
          return o.path == _path ? jsonReply(200, now) : null;
        },
      );
    }

    testPhone('is asked first, reported for that child, and taken back', (
      t,
    ) async {
      final phone = await _open(t, app());
      await _tap(t, find.text(tile));
      expect(_at(phone), Routes.studentClassNoShow(_id, _chloe));
      expect(phone.requestsTo('GET', noShow).single.queryParameters, {
        'learner_id': _chloe,
      });
      for (final words in [
        "Daniel didn't show up?",
        "Beginners' clinic with Daniel",
        "If Daniel says the class went ahead, Chloe's place is charged in full.",
        'Back to the class',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      final told = browserHistory(t);
      await _tap(t, find.text('Yes, report it'));
      expect(told.single.$2, isTrue, reason: "takes the form's place");
      expect(phone.requestsTo('POST', noShow).single.data, {
        'learner_id': _chloe,
      });
      expect(_at(phone), Routes.studentClass(_id));
      expect(find.text(said), findsOneWidget);
      expect(find.text(waiting), findsOneWidget);
      expect(find.text(tile), findsNothing);

      await _tap(t, find.text(back));
      expect(phone.requestsTo('POST', '$noShow/take_back').single.data, {
        'learner_id': _chloe,
      });
      expect(find.text(tile), findsOneWidget);
      expect(find.text(waiting), findsNothing);
    });

    testPhone('one that is over by the time it is opened only goes back', (
      t,
    ) async {
      await _open(t, app(ask: () => errorReply(409, 'not_reportable')));
      await _tap(t, find.text(tile));
      expect(find.text(late), findsOneWidget);
      expect(find.text('Yes, report it'), findsNothing);
      await _tap(t, find.text('Back to the class'));
      expect(find.text('Your place is booked'), findsOneWidget);
    });

    testPhone('a report that was refused shows the class again, and one that '
        "didn't get through can be sent again", (t) async {
      var answer = errorReply(500, 'internal');
      final phone = await _open(t, app(send: () => answer));
      await _tap(t, find.text(tile));
      await _tap(t, find.text('Yes, report it'));
      expect(_at(phone), Routes.studentClassNoShow(_id, _chloe));
      expect(find.text('test message for internal'), findsOneWidget);
      answer = errorReply(409, 'not_reportable');
      await _tap(t, find.text('Yes, report it'));
      expect(_at(phone), Routes.studentClass(_id));
      expect(find.text(late), findsOneWidget);
    });

    testPhone("a form that didn't load can be tried again", (t) async {
      var fails = true;
      await _open(
        t,
        app(
          ask: () => fails
              ? errorReply(500, 'internal')
              : jsonReply(200, _example('class_no_show')),
        ),
      );
      await _tap(t, find.text(tile));
      expect(find.text('Yes, report it'), findsNothing);
      fails = false;
      await _tap(t, find.text('Try again'));
      expect(find.text('Yes, report it'), findsOneWidget);
    });

    testPhone('of two children in the class, the report is for the one '
        'pressed, also on the page a link opened', (t) async {
      const tile = "My coach didn't show up for Ethan";
      const byCode = '/api/v1/student/group_classes/K7QM4-XP2RD';
      final both = _class({
        'report_no_show': [
          {
            'learner_id': _chloe,
            'label': "My coach didn't show up for Chloe",
            'api_path': noShow,
          },
          {'learner_id': _ethan, 'label': tile, 'api_path': noShow},
        ],
      });
      var sent = false;
      final phone = await _open(
        t,
        _app(
          reply: (o) {
            if (o.path == noShow && o.method == 'GET') {
              return jsonReply(200, _example('class_no_show'));
            }
            if (o.path == noShow) {
              sent = true;
              return jsonReply(200, {'notice': said, 'group_class': reported});
            }
            return o.path == byCode || o.path == _path
                ? jsonReply(200, sent ? reported : both)
                : null;
          },
        ),
        at: Routes.studentClassLink('K7QM4-XP2RD'),
      );
      await _tap(t, find.text(tile));
      await _tap(t, find.text('Yes, report it'));
      expect(phone.requestsTo('POST', noShow).single.data, {
        'learner_id': _ethan,
      });
      expect(find.text(waiting), findsOneWidget);
      expect(find.text(tile), findsNothing);
    });

    testPhone('of two children reported, the report taken back is the one '
        'pressed', (t) async {
      final both = _class({
        'take_back_no_show': [
          for (final (id, name) in [(_chloe, 'Chloe'), (_ethan, 'Ethan')])
            {
              'learner_id': id,
              'label': "Take back $name's report",
              'api_path': '$noShow/take_back',
            },
        ],
      });
      final phone = await _open(t, _app(reply: _page(both)));
      await _tap(t, find.text("Take back Ethan's report"));
      expect(phone.requestsTo('POST', '$noShow/take_back').single.data, {
        'learner_id': _ethan,
      });
    });

    testPhone('a double tap reports once', (t) async {
      final phone = await _open(t, app());
      await _tap(t, find.text(tile));
      final gate = Completer<void>();
      phone.adapter.hold = gate.future;
      final report = find.widgetWithText(FilledButton, 'Yes, report it');
      await t.tap(report);
      await t.pump();
      await t.tap(report, warnIfMissed: false);
      await t.pump();
      phone.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(phone.requestsTo('POST', noShow), hasLength(1));
      expect(find.text(said), findsOneWidget);
    });

    testPhone('a second report, after one whose answer was lost, shows how the '
        'class stands', (t) async {
      var sent = false;
      await _open(
        t,
        _app(
          reply: (o) {
            if (o.path == noShow && o.method == 'GET') {
              return jsonReply(200, _example('class_no_show'));
            }
            if (o.path == noShow) {
              sent = true;
              return errorReply(409, 'not_reportable');
            }
            return o.path == _path
                ? jsonReply(200, sent ? reported : open)
                : null;
          },
        ),
      );
      await _tap(t, find.text(tile));
      await _tap(t, find.text('Yes, report it'));
      expect(find.text(waiting), findsOneWidget);
      expect(find.text(tile), findsNothing);
    });

    testPhone('a class that is gone says so and goes to Lessons', (t) async {
      final phone = await _open(
        t,
        app(send: () => errorReply(404, 'not_found')),
      );
      await _tap(t, find.text(tile));
      await _tap(t, find.text('Yes, report it'));
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(_at(phone), Routes.studentLessons);
    });

    testPhone('a server from before the report offers nothing', (t) async {
      await _open(
        t,
        _app(
          reply: _page(
            _class()
              ..remove('report_no_show')
              ..remove('take_back_no_show'),
          ),
        ),
      );
      expect(find.text('Your place is booked'), findsOneWidget);
      expect(find.text(tile), findsNothing);
    });
  });

  group('reporting weather on a class', () {
    const weather = '$_path/weather';
    final open = _class({
      'report_weather': {
        'learner_id': _chloe,
        'label': 'Report weather',
        'api_path': weather,
      },
    });
    const said =
        "Daniel has your weather report. You'll be told when Daniel answers.";

    testPhone('asks when it stopped play, and sends the time picked', (
      t,
    ) async {
      final phone = await _open(
        t,
        _app(
          reply: (o) => switch ((o.path, o.method)) {
            (weather, 'GET') => jsonReply(200, _example('class_weather')),
            (weather, _) => jsonReply(200, {
              'notice': said,
              'group_class': _class(),
            }),
            (_path, _) => jsonReply(200, open),
            _ => null,
          },
        ),
      );
      await _tap(t, find.text('Report weather'));
      expect(_at(phone), Routes.studentClassWeather(_id, _chloe));
      expect(find.text('When did weather stop play?'), findsOneWidget);
      // Nothing is picked yet, so nothing is sent.
      await _tap(t, find.text('Report weather'));
      expect(phone.requestsTo('POST', weather), isEmpty);
      await _tap(t, find.words('8:30 am · 30 min counts as played'));
      await _tap(t, find.text('Report weather'));
      expect(phone.requestsTo('POST', weather).single.data, {
        'learner_id': _chloe,
        'stopped_at': '2026-12-16T08:30:00+08:00',
      });
      expect(_at(phone), Routes.studentClass(_id));
      expect(find.text(said), findsOneWidget);
    });

    testPhone('a time not offered is said, and the times are read again', (
      t,
    ) async {
      final phone = await _open(
        t,
        _app(
          reply: (o) => switch ((o.path, o.method)) {
            (weather, 'GET') => jsonReply(200, _example('class_weather')),
            (weather, _) => errorReply(422, 'invalid_time'),
            (_path, _) => jsonReply(200, open),
            _ => null,
          },
        ),
      );
      await _tap(t, find.text('Report weather'));
      await _tap(t, find.words('8:30 am · 30 min counts as played'));
      await _tap(t, find.text('Report weather'));
      expect(find.text('test message for invalid_time'), findsOneWidget);
      expect(phone.requestsTo('GET', weather), hasLength(2));
      // The refused time is not sent again: one has to be picked first.
      await _tap(t, find.text('Report weather'));
      expect(phone.requestsTo('POST', weather), hasLength(1));
    });

    testPhone('before the class it asks the coach to cancel, with no time', (
      t,
    ) async {
      final before = _example('class_weather')
        ..['before_start'] = true
        ..['choices'] = <Object>[]
        ..['title'] = 'Ask Daniel to cancel for the weather?'
        ..['button'] = 'Ask to cancel';
      final phone = await _open(
        t,
        _app(
          reply: (o) => switch ((o.path, o.method)) {
            (weather, 'GET') => jsonReply(200, before),
            (weather, _) => jsonReply(200, {
              'notice': said,
              'group_class': _class(),
            }),
            (_path, _) => jsonReply(200, open),
            _ => null,
          },
        ),
      );
      await _tap(t, find.text('Report weather'));
      await _tap(t, find.text('Ask to cancel'));
      expect(phone.requestsTo('POST', weather).single.data, {
        'learner_id': _chloe,
      });
    });
  });
}
