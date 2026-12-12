import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/agenda_card.dart';
import 'package:hi_coach/features/student_side/student_page.dart'
    show answerOnTheWebsite;
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../links/links_test.dart' show FakeSharing;

// A lesson the coach sent (piece A7), on the API's example answer
// (docs/api/examples/student_lesson_link.json): Daniel sent Lisa a lesson for
// Chloe. The app says only the API's words.

const _code = 'K7QM4-XP2RD';
const _path = '/api/v1/student/lesson_links/$_code';
const _homePath = '/api/v1/student/home';
const _lessonsPath = '/api/v1/student/lessons';
const _notice = 'You declined this lesson. Nothing is charged.';
const _webUrl = 'https://hicoach.app/l/K7QM4-XP2RD';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The example link with [changes].
Map<String, dynamic> _link([Map<String, dynamic> changes = const {}]) => {
  ..._example('lesson_link'),
  ...changes,
};

/// As it reads when this login can't answer it any more.
Map<String, dynamic> _closed(String title, List<String> lines) => _link({
  'title': title,
  'question': null,
  'lines': lines,
  'rows': <Object>[],
  'notes': <Object>[],
  'payment_line': null,
  'buttons': {'accept': null, 'decline': null, 'message': 'Message Daniel'},
  'decline': null,
});

Map<String, dynamic> get _declined => _closed('You declined this lesson', [
  'Nothing is charged. If another time suits you better, message Daniel.',
]);

/// Home without the link's card, as it reads once declined.
Map<String, dynamic> get _homeWithoutLink {
  final home = _example('home');
  return {
    ...home,
    'waiting_for_you': [
      for (final card in home['waiting_for_you'] as List)
        if (card['kind'] != 'lesson_link') card,
    ],
  };
}

/// The link's card on Lessons, as Home has it.
Map<String, dynamic> get _card => (_example('home')['waiting_for_you'] as List)
    .cast<Map<String, dynamic>>()
    .firstWhere((c) => c['kind'] == 'lesson_link');

/// Lisa's phone, signed in, with Daniel's lesson in "Waiting for you" on Home
/// and Lessons. [reply] answers first.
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
        _lessonsPath => jsonReply(200, {
          'lessons': [_card],
        }),
        _path => jsonReply(200, _link()),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  double width = 390,
}) => testWidgets(name, (t) async {
  t.view.physicalSize = Size(width, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

/// Opens the page over Home, as its card does.
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.studentLink(_code));
  await t.pumpAndSettle();
  return app;
}

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

Finder get _accept => find.widgetWithText(FilledButton, 'Accept');

/// Decline on the page, and in the sheet that asks.
Finder get _decline => find.widgetWithText(OutlinedButton, 'Decline');

/// The card on Home or Lessons that says [line].
Finder _cardWith(String line) =>
    find.ancestor(of: find.text(line), matching: find.byType(AgendaCardView));

Future<void> _askToDecline(WidgetTester t) async {
  await t.tap(_decline);
  await t.pumpAndSettle();
}

/// Decline in the sheet, which is the last one on the screen.
Future<void> _confirmDecline(WidgetTester t) async {
  await t.tap(_decline.last);
  await t.pump();
}

void main() {
  testPhone('shows what Daniel sent, in the API\'s words', (t) async {
    await _open(t, _app());
    for (final text in [
      'Wed 16 Dec, 8:00 am',
      "Chloe's serve with Daniel Reyes",
      'Accept this lesson?',
      'Others can still book this time until you accept.',
      '1 h',
      'Condo court, East Coast',
      'You book the court',
      'S\$80',
      'From Daniel',
      'Bring water.',
      'Message Daniel',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(_accept, findsOneWidget);
    expect(_decline, findsOneWidget);
    // Side by side, as drawn.
    expect(t.getRect(_decline).top, t.getRect(_accept).top);
    expect(find.text(answerOnTheWebsite), findsNothing);
    expect(t.takeException(), isNull);
  });

  testPhone('says how it is paid when the API says it', (t) async {
    const line =
        'S\$80 is held on your card 6 days before the lesson. It is charged '
        'when the lesson ends.';
    await _open(
      t,
      _app(
        reply: (o) => o.path == _path
            ? jsonReply(200, _link({'payment_line': line}))
            : null,
      ),
    );
    expect(find.text(line), findsOneWidget);
  });

  testPhone('Accept opens the link on hicoach.app, Message the app\'s chat', (
    t,
  ) async {
    final sharing = FakeSharing();
    final app = await _open(t, _app(sharing: sharing));
    await t.tap(_accept);
    await t.pumpAndSettle();
    expect(sharing.opened, [Uri.parse(_webUrl)]);
    expect(_at(app), Routes.studentLink(_code));
    await t.tap(find.text('Message Daniel'));
    await t.pumpAndSettle();
    expect(sharing.opened, hasLength(1));
    expect(_at(app), Routes.studentChat('daniel-reyes'));
    // Nothing was sent from the app.
    expect(app.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testPhone('Decline asks first, and "Keep it" changes nothing', (t) async {
    final app = await _open(t, _app());
    await _askToDecline(t);
    expect(find.text('Decline this lesson?'), findsOneWidget);
    expect(
      find.text("You can't undo this. Nothing is charged, and Daniel is told."),
      findsOneWidget,
    );
    await t.tap(find.text('Keep it'));
    await t.pumpAndSettle();
    expect(find.text('Decline this lesson?'), findsNothing);
    expect(app.requestsTo('POST', '$_path/decline'), isEmpty);
    expect(find.text('Accept this lesson?'), findsOneWidget);
  });

  testPhone('declining sends once, says so, and goes back to a Home read '
      'again', (t) async {
    final gate = Completer<void>();
    var declined = false;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/decline') => () {
            declined = true;
            return jsonReply(200, {
              'notice': _notice,
              'lesson_link': _declined,
            });
          }(),
          ('GET', _homePath) when declined => jsonReply(200, _homeWithoutLink),
          _ => null,
        },
      ),
    );
    await _askToDecline(t);
    app.adapter.hold = gate.future;
    await _confirmDecline(t);
    await t.tap(_decline.last, warnIfMissed: false);
    await t.pump();
    expect(t.widget<OutlinedButton>(_decline.last).onPressed, isNull);
    expect(
      t
          .widget<TextButton>(find.widgetWithText(TextButton, 'Keep it'))
          .onPressed,
      isNull,
    );
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();

    expect(app.requestsTo('POST', '$_path/decline'), hasLength(1));
    expect(find.text(_notice), findsOneWidget);
    expect(_at(app), Routes.studentHome);
    expect(find.text('Accept this lesson?'), findsNothing);
  });

  testPhone('declining from Lessons goes back to Lessons, read again', (
    t,
  ) async {
    var declined = false;
    final app = _app(
      reply: (o) => switch ((o.method, o.path)) {
        ('POST', '$_path/decline') => () {
          declined = true;
          return jsonReply(200, {'notice': _notice, 'lesson_link': _declined});
        }(),
        ('GET', _lessonsPath) when declined => jsonReply(200, {
          'lessons': <Object>[],
        }),
        _ => null,
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.studentLessons);
    await t.pumpAndSettle();
    await t.tap(_cardWith('Accept this lesson?'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLink(_code));
    await _askToDecline(t);
    await _confirmDecline(t);
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLessons);
    expect(find.text(_notice), findsOneWidget);
    expect(find.text('Accept this lesson?'), findsNothing);
  });

  testPhone('a decline whose answer was lost can be sent again, and then '
      'reads as declined', (t) async {
    var tries = 0;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          // The first reached the server, but its answer never came back;
          // the API answers a second send as it did the first.
          ('POST', '$_path/decline') when tries++ == 0 => offline(o),
          ('POST', '$_path/decline') => jsonReply(200, {
            'notice': _notice,
            'lesson_link': _declined,
          }),
          _ => null,
        },
      ),
    );
    await _askToDecline(t);
    await _confirmDecline(t);
    await t.pumpAndSettle();
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Decline this lesson?'), findsOneWidget);
    await _confirmDecline(t);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/decline'), hasLength(2));
    expect(find.text(_notice), findsOneWidget);
    expect(find.textContaining('Could not reach'), findsNothing);
    expect(_at(app), Routes.studentHome);
  });

  testPhone("a refused decline says the server's sentence and how the link "
      'stands now', (t) async {
    var refused = false;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/decline') => () {
            refused = true;
            return errorReply(409, 'link_closed');
          }(),
          ('GET', _path) when refused => jsonReply(
            200,
            _closed('Daniel cancelled this lesson', [
              "Ask Daniel for a new link if you'd like another lesson.",
            ]),
          ),
          _ => null,
        },
      ),
    );
    await _askToDecline(t);
    await _confirmDecline(t);
    await t.pumpAndSettle();
    expect(find.text('Decline this lesson?'), findsNothing);
    expect(find.text('test message for link_closed'), findsOneWidget);
    expect(app.requestsTo('GET', _path), hasLength(2));
    expect(find.text('Daniel cancelled this lesson'), findsOneWidget);
    expect(_accept, findsNothing);
    expect(_decline, findsNothing);
    expect(_at(app), Routes.studentLink(_code));
  });

  group('a link that can no longer be answered shows how it stands', () {
    final states = {
      'declined already': _declined,
      'confirmed already': _closed('Your lesson is booked', [
        'Daniel has been told. See you on Wed 16 Dec, 8:00 am.',
      ]),
      'closed at its end': _closed('This link has closed', [
        "It wasn't confirmed before the lesson's end. Ask Daniel for a new "
            'link.',
      ]),
      'taken back by the coach': _closed('Daniel cancelled this lesson', [
        "Ask Daniel for a new link if you'd like another lesson.",
      ]),
      'taken by another booking': _closed('This time has been taken', [
        "Someone else booked this time before it was confirmed. Pick a new "
            "time on Daniel's booking page.",
      ]),
      'for another account': _closed('This link is for another account', [
        'Daniel sent this lesson to another HiCoach account. Sign out, then '
            'sign in with the account it was sent to.',
      ]),
    };
    for (final MapEntry(key: name, value: json) in states.entries) {
      testPhone(name, (t) async {
        await _open(
          t,
          _app(reply: (o) => o.path == _path ? jsonReply(200, json) : null),
        );
        expect(find.text(json['title'] as String), findsOneWidget);
        for (final line in json['lines'] as List) {
          expect(find.text(line as String), findsOneWidget);
        }
        expect(find.text('Wed 16 Dec, 8:00 am'), findsOneWidget);
        expect(find.text('Accept this lesson?'), findsNothing);
        expect(_accept, findsNothing);
        expect(_decline, findsNothing);
        expect(find.text('Message Daniel'), findsOneWidget);
      });
    }
  });

  testPhone('a weekly lesson is asked about as a whole', (t) async {
    await _open(
      t,
      _app(
        reply: (o) => o.path == _path
            ? jsonReply(
                200,
                _link({
                  'weekly': true,
                  'when': 'Tuesdays at 6:00 pm, from Tue 22 Dec',
                  'question': 'Accept this weekly lesson?',
                  'decline': {
                    ...(_link()['decline'] as Map<String, dynamic>),
                    'question': 'Decline this weekly lesson?',
                  },
                }),
              )
            : null,
      ),
    );
    expect(find.text('Tuesdays at 6:00 pm, from Tue 22 Dec'), findsOneWidget);
    expect(find.text('Accept this weekly lesson?'), findsOneWidget);
    await _askToDecline(t);
    expect(find.text('Decline this weekly lesson?'), findsOneWidget);
  });

  testPhone('opens from its card on Home and on Lessons', (t) async {
    final app = _app();
    await app.pump(t);
    // Every card here opens its page, so nothing points to hicoach.app.
    expect(find.text(answerOnTheWebsite), findsNothing);
    await t.tap(_cardWith('Accept this lesson?'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLink(_code));
    expect(find.text("Chloe's serve with Daniel Reyes"), findsOneWidget);

    app.container.read(routerProvider).go(Routes.studentLessons);
    await t.pumpAndSettle();
    await t.tap(_cardWith('Accept this lesson?'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLink(_code));
  });

  testPhone('waits, then shows it', (t) async {
    final gate = Completer<void>();
    final app = _app();
    await app.pump(t);
    app.adapter.hold = gate.future;
    app.container.read(routerProvider).push(Routes.studentLink(_code));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('Accept this lesson?'), findsOneWidget);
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
    expect(find.text("Couldn't load this lesson."), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Accept this lesson?'), findsOneWidget);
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
      await t.ensureVisible(
        find.widgetWithText(OutlinedButton, 'Decline', skipOffstage: false),
      );
      await t.pumpAndSettle();
      // Too wide side by side: Decline goes under Accept, the width of both.
      final accept = t.getRect(_accept);
      final decline = t.getRect(_decline);
      expect(decline.top, greaterThan(accept.bottom));
      expect(decline.width, accept.width);
      await _askToDecline(t);
      expect(find.text('Decline this lesson?'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
