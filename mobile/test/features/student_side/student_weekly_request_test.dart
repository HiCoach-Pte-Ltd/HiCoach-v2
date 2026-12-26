import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/student_side/agenda_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/find_words.dart';

// A weekly request's own page (piece A6), on the API's example answer
// (docs/api/examples/student_weekly_request.json). The app says only the
// API's words.

const _id = '00000000-0000-4000-8000-000000000040';
const _path = '/api/v1/student/weekly_requests/$_id';
const _homePath = '/api/v1/student/home';
const _lessonsPath = '/api/v1/student/lessons';
const _notice = 'You took your request back. Nothing is charged.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The example request with [changes].
Map<String, dynamic> _request([Map<String, dynamic> changes = const {}]) => {
  ..._example('weekly_request'),
  ...changes,
};

/// As it reads once taken back.
Map<String, dynamic> get _takenBack => _request({
  'status': 'Not booked',
  'buttons': {'take_back': null},
});

/// The weekly request's card, as Home and Lessons list it.
Map<String, dynamic> get _card => {
  ...(_example('lessons')['lessons'] as List).first as Map<String, dynamic>,
  'kind': 'weekly_request',
  'id': _id,
  'state': 'waiting_for_coach',
  'day': 'Wed 16 Dec',
  'time': '7:00 am',
  'line': 'Every Wednesday.',
  'status': 'Waiting for Daniel',
};

/// A parent's phone, signed in, with the weekly request in "Waiting for your
/// coach" and on Lessons. [reply] answers first.
TestApp _app({ResponseBody? Function(RequestOptions)? reply}) => TestApp(
  token: 'tok',
  reply: (o) =>
      reply?.call(o) ??
      switch (o.path) {
        '/api/v1/me' => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        _homePath => jsonReply(200, {
          ..._example('home'),
          'waiting_for_coach': [_card],
        }),
        _lessonsPath => jsonReply(200, {
          'lessons': [_card],
        }),
        _path => jsonReply(200, _request()),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

/// Opens the page over Home, as its card does.
Future<TestApp> _open(WidgetTester t, TestApp app, {String id = _id}) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.studentWeeklyRequest(id));
  await t.pumpAndSettle();
  return app;
}

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

Finder get _takeBack =>
    find.widgetWithText(OutlinedButton, 'Take back request');

void main() {
  testPhone('shows what the API gives', (t) async {
    await _open(t, _app());
    for (final text in [
      'Waiting for Daniel',
      'Wednesdays at 7:00 am',
      'Tennis with Daniel\nChloe, 1 h',
      "Daniel has until Wed 16 Dec, 6:00 am to answer. If someone else is confirmed for this "
          "time first, you'll be told and can pick another time.",
      'First lesson',
      'Wed 16 Dec',
      'Condo court, East Coast',
      'You book the court',
      'S\$80 a lesson',
      'From you',
      'Before school',
    ]) {
      expect(find.words(text), findsOneWidget, reason: text);
    }
    expect(_takeBack, findsOneWidget);
    expect(find.text('Move lesson'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testPhone('takes it back once, then reads as answered', (t) async {
    final gate = Completer<void>();
    var takenBack = false;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/take_back') => () {
            takenBack = true;
            return jsonReply(200, {
              'notice': _notice,
              'weekly_request': _takenBack,
            });
          }(),
          ('GET', _homePath) when takenBack => jsonReply(200, {
            ..._example('home'),
            'waiting_for_coach': <Object>[],
          }),
          _ => null,
        },
      ),
    );
    app.adapter.hold = gate.future;
    await t.tap(_takeBack);
    await t.pump();
    await t.tap(_takeBack, warnIfMissed: false);
    await t.pump();
    expect(t.widget<OutlinedButton>(_takeBack).onPressed, isNull);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();

    expect(app.requestsTo('POST', '$_path/take_back'), hasLength(1));
    expect(find.text(_notice), findsOneWidget);
    expect(find.text('Not booked'), findsOneWidget);
    expect(find.text('Take back request'), findsNothing);

    // Home is read again: its card is gone.
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentHome);
    expect(find.text('Every Wednesday.'), findsNothing);
  });

  testPhone("one no longer waiting says the server's sentence", (t) async {
    var answered = false;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/take_back') => () {
            answered = true;
            return errorReply(409, 'not_waiting');
          }(),
          ('GET', _path) when answered => jsonReply(200, _takenBack),
          _ => null,
        },
      ),
    );
    await t.tap(_takeBack);
    await t.pumpAndSettle();
    expect(find.text('test message for not_waiting'), findsOneWidget);
    // Read again: it says how it stands now.
    expect(app.requestsTo('GET', _path), hasLength(2));
    expect(find.text('Not booked'), findsOneWidget);
    expect(find.text('Take back request'), findsNothing);
  });

  testPhone("opens from its card on Home and on Lessons", (t) async {
    final app = _app();
    await app.pump(t);
    final card = find.ancestor(
      of: find.text('Every Wednesday.'),
      matching: find.byType(AgendaCardView),
    );
    await t.tap(card);
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentWeeklyRequest(_id));
    expect(find.words('Wednesdays at 7:00 am'), findsOneWidget);

    app.container.read(routerProvider).go(Routes.studentLessons);
    await t.pumpAndSettle();
    await t.tap(card);
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentWeeklyRequest(_id));
    expect(find.words('Wednesdays at 7:00 am'), findsOneWidget);
  });

  testPhone('waits, then shows it', (t) async {
    final gate = Completer<void>();
    final app = _app();
    await app.pump(t);
    app.adapter.hold = gate.future;
    app.container.read(routerProvider).push(Routes.studentWeeklyRequest(_id));
    // Past the page's slide in; the answer is still held.
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.words('Wednesdays at 7:00 am'), findsOneWidget);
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
    expect(find.text("Couldn't load this request."), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.words('Wednesdays at 7:00 am'), findsOneWidget);
  });

  testPhone('that is not theirs shows no request', (t) async {
    await _open(t, _app(), id: 'other');
    expect(find.text('test message for not_found'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Take back request'), findsNothing);
  });
}
