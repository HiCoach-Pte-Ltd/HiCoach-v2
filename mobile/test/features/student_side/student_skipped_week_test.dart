import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/format/sg_format.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/agenda_card.dart';
import 'package:hi_coach/features/student_side/student_models.dart';
import 'package:hi_coach/features/student_side/student_move_screen.dart'
    show MoveFooter;
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/find_words.dart';

// Another time for a skipped week (piece A9, 4), opened from its card on
// Lessons, on the API's example answers (docs/api/examples/
// student_skipped_week*.json). The app says only the API's words.

const _cardId = '00000000-0000-4000-8000-000000000005';
const _week = '/api/v1/student/skipped_weeks/$_cardId';
const _lessons = '/api/v1/student/lessons';
const _lessonId = '00000000-0000-4000-8000-000000000041';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The example screen with [changes].
Map<String, dynamic> _screen([Map<String, dynamic> changes = const {}]) => {
  ..._example('skipped_week'),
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

/// Lisa's phone, signed in. [reply] answers first; the examples the rest.
TestApp _app({
  FutureOr<ResponseBody>? Function(RequestOptions)? reply,
  Map<String, dynamic>? screen,
  Sharing? sharing,
}) => TestApp(
  token: 'tok',
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  reply: (o) =>
      reply?.call(o) ??
      switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
        ('GET', _lessons) => jsonReply(200, _example('lessons')),
        ('GET', _week) => jsonReply(200, screen ?? _screen()),
        ('POST', _week) => jsonReply(200, _example('skipped_week_sent')),
        ('GET', '$_lessons/$_lessonId') => jsonReply(
          200,
          _example('skipped_week_sent')['lesson'],
        ),
        ('GET', '/api/v1/student/chats/daniel-reyes') => jsonReply(
          200,
          _example('chat'),
        ),
        ('POST', '/api/v1/student/chats/daniel-reyes/read') => jsonReply(200, {
          'unread': 0,
        }),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  Size size = const Size(390, 1800),
}) => testWidgets(name, (t) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

String _path(TestApp app) => app.container.read(routerProvider).state.uri.path;

/// Lessons, then the skipped week's card, as Lisa taps it.
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).go(Routes.studentLessons);
  await t.pumpAndSettle();
  final card = find.text(
    SgFormat.wholeDates('Pick another time by Sat 23 Jan.'),
  );
  await t.scrollUntilVisible(
    card,
    200,
    scrollable: find.ancestor(
      of: find.byType(AgendaCardView).first,
      matching: find.byType(Scrollable),
    ),
  );
  await _tap(t, card);
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// A time's button, by what a screen reader says for it.
Finder _time(String label) => find.bySemanticsLabel(label);

Finder get _ask => find.widgetWithText(FilledButton, 'Ask Daniel');

Iterable<RequestOptions> _posts(TestApp app) => app.requestsTo('POST', _week);

double _top(WidgetTester t, Finder f) => t.getTopLeft(f).dy;

void main() {
  test('the examples parse', () {
    final screen = SkippedWeekScreen.fromJson(_example('skipped_week'));
    expect(screen.suggested?.slots, hasLength(3));
    final sent = SkippedWeekSent.fromJson(_example('skipped_week_sent'));
    expect(sent.lessonId, _lessonId);
  });

  testPhone("the card on Lessons opens the week's own screen", (t) async {
    final app = await _open(t, _app());
    expect(_path(app), Routes.studentSkippedWeek(_cardId));
    expect(app.requestsTo('GET', _week), hasLength(1));
    expect(find.text('Pick another time for Sat 2 Jan'), findsOneWidget);
    await _tap(t, find.text('Back to your lessons'));
    expect(_path(app), Routes.studentLessons);
  });

  testPhone("shows the server's words, the suggestions first", (t) async {
    await _open(t, _app());
    final screen = _example('skipped_week');
    for (final words in [
      'Pick another time for Sat 2 Jan',
      'Sat 2 Jan, 11:00 am',
      'Daniel Reyes',
      'Chloe, 1 h',
      ...(screen['intro_lines'] as List).cast<String>(),
      'Note for Daniel (optional)',
      'Back to your lessons',
    ]) {
      expect(find.words(words), findsOneWidget, reason: words);
    }
    expect(
      _top(t, find.text('Suggested')),
      lessThan(_top(t, find.text('Sun 13 Dec'))),
    );
    expect(
      _top(t, find.text('Sun 13 Dec')),
      lessThan(_top(t, find.text('Mon 14 Dec'))),
    );
    // Each time says its day.
    expect(_time('Suggested, Sat 2 Jan, 10:00 am'), findsOneWidget);
    expect(_time('Mon 14 Dec, 7:30 am'), findsOneWidget);
    // Nothing to ask until a time is ticked.
    expect(t.widget<FilledButton>(_ask).onPressed, isNull);
  });

  testPhone('ticks several, and stops at the most the coach takes', (t) async {
    await _open(t, _app(screen: _screen({'max_times': 2})));
    await _tap(t, _time('Suggested, Sat 2 Jan, 10:00 am'));
    await _tap(t, _time('Sun 13 Dec, 9:00 am'));
    expect(find.text('Chosen'), findsNWidgets(2));
    // A third is off: tapping it picks nothing.
    await _tap(t, _time('Mon 14 Dec, 7:00 am'));
    expect(find.text('Chosen'), findsNWidgets(2));
    expect(
      t.getSemantics(_time('Mon 14 Dec, 7:00 am')).flagsCollection.isEnabled,
      Tristate.isFalse,
    );
    // Untick one, and another can be ticked.
    await _tap(t, _time('Sun 13 Dec, 9:00 am, chosen'));
    await _tap(t, _time('Mon 14 Dec, 7:00 am'));
    expect(find.text('Chosen'), findsNWidgets(2));
    expect(_time('Mon 14 Dec, 7:00 am, chosen'), findsOneWidget);
  });

  testPhone('"Back to your lessons" asks before a typed note is lost', (
    t,
  ) async {
    final app = await _open(t, _app());
    await t.enterText(find.byType(TextField), 'Mornings are best');
    await t.pumpAndSettle();
    await _tap(t, find.text('Back to your lessons'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await _tap(t, find.text('Leave'));
    expect(_path(app), Routes.studentLessons);
  });

  testPhone('a suggested time picked is named above the button', (t) async {
    await _open(t, _app());
    final named = find.text(SgFormat.wholeTimes('Sat 2 Jan, 10:00 am'));
    final before = named.evaluate().length;
    await _tap(t, _time('Suggested, Sat 2 Jan, 10:00 am'));
    expect(named, findsNWidgets(before + 1));
  });

  testPhone('one time only: picking another replaces it', (t) async {
    final app = await _open(
      t,
      _app(screen: _screen({'one_time': true, 'max_times': 1})),
    );
    await _tap(t, _time('Sun 13 Dec, 7:00 am'));
    await _tap(t, _time('Mon 14 Dec, 7:30 am'));
    expect(find.text('Chosen'), findsOneWidget);
    expect(_time('Mon 14 Dec, 7:30 am, chosen'), findsOneWidget);
    await _tap(t, _ask);
    expect(_posts(app).single.data, {
      'times': ['2026-12-14T07:30:00+08:00'],
      'shown_cents': 8000,
    });
  });

  testPhone(
    "asks with a note, says the notice and opens the request's lesson",
    (t) async {
      final app = await _open(t, _app());
      final lessonsRead = app.requestsTo('GET', _lessons).length;
      await _tap(t, _time('Suggested, Sat 2 Jan, 10:00 am'));
      await _tap(t, _time('Sun 13 Dec, 7:00 am'));
      await t.enterText(find.byType(TextField), 'Mornings are best');
      final told = browserHistory(t);
      await _tap(t, _ask);
      expect(told.single.$2, isTrue, reason: "takes the form's place");
      expect(_posts(app).single.data, {
        'times': ['2027-01-02T10:00:00+08:00', '2026-12-13T07:00:00+08:00'],
        'note': 'Mornings are best',
        'shown_cents': 8000,
      });
      expect(
        find.text(
          "Daniel has your request. You'll be told when Daniel answers.",
        ),
        findsOneWidget,
      );
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(find.text('Waiting for Daniel'), findsOneWidget);
      // Back on Lessons, it is read again: the week has left it.
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentLessons);
      expect(app.requestsTo('GET', _lessons).length, greaterThan(lessonsRead));
    },
  );

  testPhone('a time the login is busy at says so', (t) async {
    const line =
        'Busy for you: your Google Calendar has something then. '
        'You can still book it.';
    final day = {
      'label': 'Sun 13 Dec',
      'slots': [
        {
          'label': '7:00 am',
          'value': '2026-12-13T07:00:00+08:00',
          'note': null,
          'busy_label': 'Busy for you',
        },
      ],
    };
    await _open(
      t,
      _app(
        screen: _screen({
          'busy_line': line,
          'days': [day],
        }),
      ),
    );
    expect(find.text(line), findsOneWidget);
    expect(_time('Sun 13 Dec, 7:00 am, Busy for you'), findsOneWidget);
  });

  testPhone('a time suggested and on its own day is ticked and sent once', (
    t,
  ) async {
    final shared = {
      'label': 'Sun 13 Dec, 9:00 am',
      'value': '2026-12-13T09:00:00+08:00',
      'note': null,
    };
    final app = await _open(
      t,
      _app(
        screen: _screen({
          'suggested': {
            'label': 'Suggested',
            'slots': [shared],
          },
        }),
      ),
    );
    await _tap(t, _time('Suggested, Sun 13 Dec, 9:00 am'));
    // Chosen in both places.
    expect(find.text('Chosen'), findsNWidgets(2));
    await _tap(t, _ask);
    expect(_posts(app).single.data, {
      'times': ['2026-12-13T09:00:00+08:00'],
      'shown_cents': 8000,
    });
  });

  testPhone(
    'with no card saved, "Your card" opens in the app and the times stay',
    (t) async {
      final sharing = _FakeSharing();
      final app = await _open(
        t,
        _app(
          sharing: sharing,
          reply: (o) => o.method == 'POST' && o.path == _week
              ? jsonReply(409, {
                  'error': {
                    'code': 'card_needed',
                    'message': 'Add a card to book.',
                    'web_url': 'https://hicoach.app/account/card?return_to=/home/weeks/w1',
                  },
                })
              : null,
        ),
      );
      await _tap(t, _time('Sun 13 Dec, 7:00 am'));
      await _tap(t, _ask);
      expect(_path(app), Routes.studentCard);
      expect(sharing.opened, isEmpty);

      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentSkippedWeek(_cardId));
      expect(find.text('Add a card to book.'), findsOneWidget);
      expect(_time('Sun 13 Dec, 7:00 am, chosen'), findsOneWidget);
    },
  );

  testPhone('a hold the bank wants approved opens its approval screen', (
    t,
  ) async {
    final sharing = _FakeSharing();
    final app = await _open(
      t,
      _app(
        sharing: sharing,
        reply: (o) => o.method == 'POST' && o.path == _week
            ? jsonReply(200, {
                ..._example('skipped_week_sent'),
                'approve': {
                  'lesson_id': _lessonId,
                  'line': 'Your bank wants you to approve the S\$80 hold.',
                  'web_url': 'https://hicoach.app/account/pay/$_lessonId',
                },
              })
            : null,
      ),
    );
    await _tap(t, _time('Sun 13 Dec, 7:00 am'));
    await _tap(t, _ask);
    expect(_path(app), Routes.studentLessonPayment(_lessonId));
    expect(sharing.opened, isEmpty);
    expect(
      find.textContaining('Your bank wants you to approve the S\$80 hold.'),
      findsOneWidget,
    );

    // Back from it, the lesson's page.
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(_path(app), Routes.studentLesson(_lessonId));
  });

  testPhone("Lisa's hold asked by Tom shows the line and opens no page", (
    t,
  ) async {
    final sharing = _FakeSharing();
    const line =
        "Lisa's bank wants Lisa to approve the payment for this lesson.";
    final app = await _open(
      t,
      _app(
        sharing: sharing,
        reply: (o) => o.method == 'POST' && o.path == _week
            ? jsonReply(200, {
                ..._example('skipped_week_sent'),
                'approve': {
                  'lesson_id': _lessonId,
                  'line': line,
                  'web_url': null,
                },
              })
            : null,
      ),
    );
    await _tap(t, _time('Sun 13 Dec, 7:00 am'));
    await _tap(t, _ask);
    expect(sharing.opened, isEmpty);
    expect(find.textContaining(line), findsOneWidget);
    // The lesson's page, with no approval screen over it.
    expect(_path(app), Routes.studentLesson(_lessonId));
  });

  group('what the times picked cost is said by the button and sent:', () {
    const held = r'S$80 is held on your card, not taken.';
    const later = r'S$80 is paid by card.';
    Finder money(String line) =>
        find.descendant(of: find.byType(MoveFooter), matching: find.text(line));

    testPhone('for the earliest of them, whatever order they are picked in', (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          screen: _screen({
            'amounts': [
              ..._example('skipped_week')['amounts'] as List,
              {
                'from': '2027-01-01T07:00:00+08:00',
                'shown_cents': 9000,
                'line': r'S$90 is paid by card.',
              },
            ],
          }),
        ),
      );
      expect(money(held), findsNothing);
      await _tap(t, _time('Suggested, Sat 2 Jan, 10:00 am'));
      expect(money(r'S$90 is paid by card.'), findsOneWidget);
      // A screen reader says it as it changes.
      expect(
        t.getSemantics(money(r'S$90 is paid by card.')),
        isSemantics(isLiveRegion: true),
      );
      await _tap(t, _time('Sun 13 Dec, 9:00 am'));
      expect(money(held), findsOneWidget);
      expect(money(r'S$90 is paid by card.'), findsNothing);
      // Less than 24 hours away: what the server says of cancelling is there.
      await _tap(t, _time('Sun 13 Dec, 7:00 am'));
      expect(
        money(
          '$held For a time less than 24 hours away: once Daniel accepts, '
          'you pay for the lesson even if you cancel.',
        ),
        findsOneWidget,
      );
      await _tap(t, _time('Sun 13 Dec, 7:00 am, chosen'));
      await _tap(t, _time('Sun 13 Dec, 9:00 am, chosen'));
      await _tap(t, _ask);
      expect(_posts(app).single.data, containsPair('shown_cents', 9000));
    });

    testPhone('when it changed, nothing is asked, the new one shows and the '
        'next press sends it', (t) async {
      const changed = 'The price changed. Check the new price and try again.';
      const dearer = r'S$90 is held on your card, not taken.';
      var now = 8000;
      final app = await _open(
        t,
        _app(
          reply: (o) {
            if (o.path != _week) return null;
            if (o.method == 'GET') {
              return jsonReply(
                200,
                _screen({
                  'amounts': [
                    {
                      'from': '2026-12-13T07:00:00+08:00',
                      'shown_cents': now,
                      'line': now == 8000 ? held : dearer,
                    },
                  ],
                }),
              );
            }
            now = 9000;
            return (o.data as Map)['shown_cents'] == now
                ? null
                : jsonReply(409, {
                    'error': {'code': 'book_price_changed', 'message': changed},
                  });
          },
        ),
      );
      await _tap(t, _time('Sun 13 Dec, 9:00 am'));
      await t.enterText(find.byType(TextField), 'Mornings are best');
      await _tap(t, _ask);
      expect(_path(app), Routes.studentSkippedWeek(_cardId));
      expect(find.text(changed), findsOneWidget);
      expect(money(dearer), findsOneWidget);
      expect(money(held), findsNothing);
      expect(_time('Sun 13 Dec, 9:00 am, chosen'), findsOneWidget);
      expect(find.text('Mornings are best'), findsOneWidget);

      await _tap(t, _ask);
      expect(_posts(app).last.data, {
        ..._posts(app).first.data as Map,
        'shown_cents': 9000,
      });
      expect(_path(app), Routes.studentLesson(_lessonId));
    });

    testPhone("the other parent's amount is sent and no line is said", (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          screen: _screen({
            'amounts': [
              {
                'from': '2026-12-13T07:00:00+08:00',
                'shown_cents': 8000,
                'line': null,
              },
            ],
          }),
        ),
      );
      await _tap(t, _time('Sun 13 Dec, 7:00 am'));
      expect(money(held), findsNothing);
      expect(money(later), findsNothing);
      await _tap(t, _ask);
      expect(_posts(app).single.data, containsPair('shown_cents', 8000));
    });

    testPhone('a server from before this sends no amount, and none is sent', (
      t,
    ) async {
      final app = await _open(t, _app(screen: _screen()..remove('amounts')));
      await _tap(t, _time('Sun 13 Dec, 7:00 am'));
      await _tap(t, _ask);
      expect(
        (_posts(app).single.data as Map).containsKey('shown_cents'),
        isFalse,
      );
    });
  });

  group('A refusal is said where Lisa is looking, keeping her picks:', () {
    for (final (status, code, at) in [
      (422, 'book_times', 'times'),
      (422, 'too_many_times', 'times'),
      (422, 'slot_not_offered', 'times'),
      (422, 'text_too_long', 'note'),
      (409, 'coach_off', 'button'),
      (409, 'card_declined', 'button'),
      (409, 'card_still_checked', 'button'),
      (409, 'payment_owed', 'button'),
    ]) {
      testPhone('$code by the $at', (t) async {
        final app = await _open(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == _week
                ? errorReply(status, code)
                : null,
          ),
        );
        await _tap(t, _time('Sun 13 Dec, 9:00 am'));
        await t.enterText(find.byType(TextField), 'Mornings are best');
        await _tap(t, _ask);
        if (code == 'payment_owed') {
          // "Your card" opened over the week; back from it.
          expect(_path(app), Routes.studentCard);
          app.container.read(routerProvider).pop();
          await t.pumpAndSettle();
        }
        final said = find.text('test message for $code');
        expect(said, findsOneWidget);
        final note = find.text('Note for Daniel (optional)');
        switch (at) {
          case 'times':
            expect(_top(t, said), lessThan(_top(t, note)));
            expect(
              _top(t, said),
              greaterThan(_top(t, find.text('Mon 14 Dec'))),
            );
          case 'note':
            expect(_top(t, said), greaterThan(_top(t, note)));
          default:
            expect(
              find.descendant(of: find.byType(MoveFooter), matching: said),
              findsOneWidget,
            );
        }
        // What was ticked and typed is kept, and can be asked again.
        expect(_time('Sun 13 Dec, 9:00 am, chosen'), findsOneWidget);
        expect(find.text('Mornings are best'), findsOneWidget);
        expect(t.widget<FilledButton>(_ask).onPressed, isNotNull);
        // A time gone meanwhile: the screen is read again.
        expect(
          app.requestsTo('GET', _week),
          hasLength(code == 'slot_not_offered' ? 2 : 1),
        );
        // Another time picked, only what is wrong with the note still stands.
        await _tap(t, _time('Mon 14 Dec, 7:00 am'));
        expect(said, at == 'note' ? findsOneWidget : findsNothing);
      });
    }
  });

  testPhone('a time gone meanwhile is no longer ticked once read again', (
    t,
  ) async {
    var gone = false;
    await _open(
      t,
      _app(
        reply: (o) {
          if (o.path != _week) return null;
          if (o.method == 'POST') {
            gone = true;
            return errorReply(422, 'slot_not_offered');
          }
          if (!gone) return null;
          final days = _example('skipped_week')['days'] as List;
          return jsonReply(200, _screen({'days': days.sublist(1)}));
        },
      ),
    );
    await _tap(t, _time('Sun 13 Dec, 9:00 am'));
    await _tap(t, _time('Mon 14 Dec, 7:00 am'));
    await _tap(t, _ask);
    expect(find.text('test message for slot_not_offered'), findsOneWidget);
    expect(find.text('Sun 13 Dec'), findsNothing);
    expect(find.text('Chosen'), findsOneWidget);
  });

  testPhone(
    'on a slow re-read after "no longer free", the screen still scrolls to it',
    size: const Size(390, 844),
    (t) async {
      var gone = false;
      await _open(
        t,
        _app(
          reply: (o) {
            if (o.path != _week) return null;
            if (o.method == 'POST') {
              gone = true;
              return errorReply(422, 'slot_not_offered');
            }
            if (!gone) return null;
            return Future.delayed(
              const Duration(seconds: 1),
              () => jsonReply(200, _screen()),
            );
          },
        ),
      );
      await _tap(t, _time('Sun 13 Dec, 9:00 am'));
      await _tap(t, _ask);
      final said = find.text('test message for slot_not_offered');
      expect(said.hitTestable(), findsOneWidget);
      // Once read again, it is still there to be read.
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(said.hitTestable(), findsOneWidget);
    },
  );

  testPhone('a week that is no longer open says so and goes to Lessons', (
    t,
  ) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == _week
            ? errorReply(409, 'week_not_open')
            : null,
      ),
    );
    final lessonsRead = app.requestsTo('GET', _lessons).length;
    await _tap(t, _time('Sun 13 Dec, 9:00 am'));
    await _tap(t, _ask);
    expect(find.text('test message for week_not_open'), findsOneWidget);
    expect(_path(app), Routes.studentLessons);
    expect(app.requestsTo('GET', _lessons).length, greaterThan(lessonsRead));
  });

  testPhone('the answer is lost and Ask Daniel is pressed again: the request '
      'the first made opens, with its notice', (t) async {
    var tries = 0;
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == _week && tries++ == 0
            ? offline(o)
            : null,
      ),
    );
    await _tap(t, _time('Sun 13 Dec, 9:00 am'));
    await t.enterText(find.byType(TextField), 'Mornings are best');
    await _tap(t, _ask);
    expect(_path(app), Routes.studentSkippedWeek(_cardId));
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    await _tap(t, _ask);
    final sent = _posts(app).map((o) => o.data).toList();
    expect(sent, hasLength(2));
    expect(sent.last, sent.first);
    expect(_path(app), Routes.studentLesson(_lessonId));
    expect(
      find.text(_example('skipped_week_sent')['notice'] as String),
      findsOneWidget,
    );
  });

  for (final (moment, method) in [
    ('when it opens', 'GET'),
    ('on Ask Daniel', 'POST'),
  ]) {
    testPhone("a week that isn't theirs any more $moment says so on Lessons", (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == method && o.path == _week
              ? errorReply(404, 'not_found')
              : null,
        ),
      );
      if (method == 'POST') {
        await _tap(t, _time('Sun 13 Dec, 9:00 am'));
        await _tap(t, _ask);
      }
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(_path(app), Routes.studentLessons);
    });
  }

  testPhone('times that can\'t be read again after one went are not shown as '
      'free, and come back with what was picked', (t) async {
    // 0: up; 1: a time went, no signal; 2: signal again.
    var step = 0;
    await _open(
      t,
      _app(
        reply: (o) {
          if (o.path != _week) return null;
          if (o.method == 'POST') {
            step = 1;
            return errorReply(422, 'slot_not_offered');
          }
          return step == 1 ? offline(o) : null;
        },
      ),
    );
    await _tap(t, _time('Sun 13 Dec, 9:00 am'));
    await t.enterText(find.byType(TextField), 'Mornings are best');
    await _tap(t, _ask);
    expect(find.text('Sun 13 Dec'), findsNothing);
    expect(_ask, findsNothing);
    step = 2;
    await _tap(t, find.text('Try again'));
    expect(_time('Sun 13 Dec, 9:00 am, chosen'), findsOneWidget);
    expect(find.text('Mornings are best'), findsOneWidget);
  });

  testPhone('a note takes no more than the server does, and Back asks before '
      'it is lost', (t) async {
    final app = await _open(t, _app());
    await t.enterText(find.byType(TextField), 'a' * 301);
    await t.pumpAndSettle();
    for (final back in [
      () => t.tap(find.byTooltip('Back')),
      () => t.binding.handlePopRoute(),
    ]) {
      await back();
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await _tap(t, find.text('Keep writing'));
      expect(find.text('a' * 300), findsOneWidget);
    }
    expect(_path(app), Routes.studentSkippedWeek(_cardId));
  });

  testPhone('opening a week that is no longer open says so too', (t) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.path == _week ? errorReply(409, 'week_not_open') : null,
      ),
    );
    expect(find.text('test message for week_not_open'), findsOneWidget);
    expect(_path(app), Routes.studentLessons);
  });

  testPhone('no free time: the line, and Message Daniel opens the chat', (
    t,
  ) async {
    final app = await _open(
      t,
      _app(
        screen: _screen({
          'suggested': null,
          'days': <Object?>[],
          'none_line':
              'Daniel has no free times before Sat 30 Jan. Message Daniel to '
              'find a time.',
          'message_label': 'Message Daniel',
          'note_label': null,
          'button': null,
        }),
      ),
    );
    expect(find.textContaining('Daniel has no free times'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(_ask, findsNothing);
    await _tap(t, find.text('Message Daniel'));
    expect(_path(app), Routes.studentChat('daniel-reyes'));
  });

  testPhone('waits, then says when it could not load, with a retry', (t) async {
    var up = false;
    final app = _app(
      reply: (o) => o.path == _week && !up ? errorReply(500, 'oops') : null,
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.studentLessons);
    await t.pumpAndSettle();
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(
      find.text(SgFormat.wholeDates('Pick another time by Sat 23 Jan.')),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('test message for oops'), findsOneWidget);
    up = true;
    await _tap(t, find.text('Try again'));
    expect(find.text('Pick another time for Sat 2 Jan'), findsOneWidget);
  });

  testPhone('a double tap asks once', (t) async {
    final app = await _open(t, _app());
    await _tap(t, _time('Sun 13 Dec, 9:00 am'));
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    // Twice before the first shows on the screen.
    await t.tap(_ask);
    await t.tap(_ask);
    await t.pump();
    // Nothing can be changed meanwhile.
    expect(
      t
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'Back to your lessons'),
          )
          .onPressed,
      isNull,
    );
    expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    for (final time in [
      'Suggested, Sat 2 Jan, 10:00 am',
      'Mon 14 Dec, 7:00 am',
    ]) {
      await t.tap(_time(time), warnIfMissed: false);
    }
    await t.pump();
    expect(find.text('Chosen'), findsOneWidget);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(_posts(app), hasLength(1));
  });

  testPhone('fits a phone at 200% text', size: const Size(390, 844), (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _open(t, _app());
    expect(t.takeException(), isNull);
    await t.scrollUntilVisible(
      _time('Mon 14 Dec, 7:30 am'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _tap(t, _time('Mon 14 Dec, 7:30 am'));
    expect(t.takeException(), isNull);
    await _tap(t, _ask);
    expect(_posts(app), hasLength(1));
  });

  group('A long refusal above the button at 200% text leaves the times:', () {
    for (final size in const [Size(390, 844), Size(320, 640)]) {
      testPhone('${size.width.toInt()}x${size.height.toInt()}', size: size, (
        t,
      ) async {
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        const long =
            "Daniel can't take lessons right now, so nothing was asked. "
            'Message Daniel to find a time, or try again later today. ' // x3
            "Daniel can't take lessons right now, so nothing was asked. "
            'Message Daniel to find a time, or try again later today.';
        await _open(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == _week
                ? jsonReply(409, {
                    'error': {'code': 'coach_off', 'message': long},
                  })
                : null,
          ),
        );
        final time = _time('Sun 13 Dec, 9:00 am');
        await t.scrollUntilVisible(
          time,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _tap(t, time);
        await _tap(t, _ask);
        expect(t.takeException(), isNull);
        expect(find.text(long), findsOneWidget);
        // The times keep a third of the screen to scroll in.
        expect(
          t.getSize(find.byType(ListView).first).height,
          greaterThan(size.height / 3),
        );
        await t.scrollUntilVisible(
          _time('Mon 14 Dec, 7:00 am'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        expect(_time('Mon 14 Dec, 7:00 am').hitTestable(), findsOneWidget);
      });
    }
  });
}
