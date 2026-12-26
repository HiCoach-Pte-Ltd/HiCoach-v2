import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/student_side/student_page.dart'
    show StudentSending;
import 'package:material_ui/material_ui.dart';

import '../students/students_screen_test.dart' show loadAppFonts;
import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../../support/slow_sheet.dart';
import '../../support/small_large.dart';
import '../../support/find_words.dart';

// Changing a lesson from its page (piece A4): cancel, move, answering the
// coach's request and taking a request back, on the API's example answers
// (docs/api/examples/student_*.json). The app says only the API's words.

const _id = '00000000-0000-4000-8000-000000000001';
const _lessonPath = '/api/v1/student/lessons/$_id';
const _homePath = '/api/v1/student/home';
const _noButtons = {
  'move': null,
  'cancel': null,
  'take_back': null,
  'no_moves_line': null,
};

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The example lesson with [changes].
Map<String, dynamic> _lesson([Map<String, dynamic> changes = const {}]) => {
  ..._example('lesson'),
  ...changes,
};

/// What a change answers: the notice and the lesson as it now is.
Map<String, dynamic> _changed(String notice, [Map<String, dynamic>? lesson]) =>
    {'notice': notice, 'lesson': lesson ?? _lesson()};

/// The lesson once it is cancelled.
Map<String, dynamic> get _cancelled => _lesson({
  'status': 'Cancelled',
  'tone': 'cancelled',
  'buttons': _noButtons,
});

const _request = {
  'id': 'r1',
  'title': 'Daniel asks to move this lesson',
  'lines': [
    "If you don't answer by Mon 14 Dec, 4:00 pm, nothing changes.",
    'Moving a lesson is free.',
  ],
  'choices': [
    {
      'starts_at': '2026-12-13T09:00:00.000+08:00',
      'free': true,
      'label': 'Accept Sun 13 Dec, 9:00 am',
    },
    {
      'starts_at': '2026-12-14T17:00:00.000+08:00',
      'shown': 'free',
      'free': true,
      'label': 'Accept Mon 14 Dec, 5:00 pm',
    },
    {
      'starts_at': '2026-12-15T07:00:00.000+08:00',
      'free': false,
      'label': 'Tue 15 Dec, 7:00 am: No longer free',
    },
  ],
  'decline_label': 'Decline',
};

/// A parent's phone, signed in, with lesson [lesson] (the example's by
/// default). [reply] answers first.
TestApp _app({
  Map<String, dynamic>? lesson,
  FutureOr<ResponseBody>? Function(RequestOptions)? reply,
}) => TestApp(
  token: 'tok',
  reply: (o) =>
      reply?.call(o) ??
      switch (o.path) {
        '/api/v1/me' => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        _homePath => jsonReply(200, _example('home')),
        '/api/v1/student/lessons' => jsonReply(200, _example('lessons')),
        '/api/v1/student/lessons/history' => jsonReply(
          200,
          _example('history'),
        ),
        _lessonPath => jsonReply(200, lesson ?? _lesson()),
        '$_lessonPath/cancel' => jsonReply(200, _example('cancel')),
        '$_lessonPath/move' => jsonReply(200, _example('move')),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  double height = 1800,
}) => testWidgets(name, (t) async {
  t.view.physicalSize = Size(390, height);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

Future<TestApp> _openLesson(WidgetTester t, TestApp app) async {
  await app.pump(t);
  // Over Home, as when its card is tapped: Back returns there.
  app.container.read(routerProvider).push(Routes.studentLesson(_id));
  await t.pumpAndSettle();
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Iterable<RequestOptions> _posts(TestApp app, String path) =>
    app.requestsTo('POST', '$_lessonPath/$path');

Finder _button<T extends Widget>(String label) => find.widgetWithText(T, label);

/// The spinner beside the words of the button that was pressed.
Finder _sending([String? label]) => find.byWidgetPredicate(
  (w) => w is StudentSending && (label == null || w.label == label),
);

void main() {
  group("A lesson's page offers", () {
    testPhone('Move and Cancel when the API does', (t) async {
      await _openLesson(t, _app());
      expect(find.text('Move lesson'), findsOneWidget);
      expect(find.text('Cancel lesson'), findsOneWidget);
      expect(find.text('Take back request'), findsNothing);
    });

    testPhone('only what the API offers, with its words', (t) async {
      await _openLesson(
        t,
        _app(
          lesson: _lesson({
            'buttons': {
              ..._noButtons,
              'cancel': 'Cancel lesson',
              'no_moves_line':
                  "Daniel doesn't take requests to move a lesson. Message "
                  'Daniel, or cancel the lesson.',
            },
          }),
        ),
      );
      expect(find.text('Move lesson'), findsNothing);
      expect(find.text('Cancel lesson'), findsOneWidget);
      expect(
        find.textContaining("Daniel doesn't take requests"),
        findsOneWidget,
      );
    });

    testPhone('nothing to change on a lesson the API offers none', (t) async {
      await _openLesson(t, _app(lesson: _lesson({'buttons': _noButtons})));
      for (final word in [
        'Move lesson',
        'Cancel lesson',
        'Take back request',
      ]) {
        expect(find.text(word), findsNothing);
      }
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
    });

    testPhone("the coach's request, with a button for each free time", (
      t,
    ) async {
      await _openLesson(t, _app(lesson: _lesson({'coach_request': _request})));
      expect(find.text('Daniel asks to move this lesson'), findsOneWidget);
      expect(find.text('Moving a lesson is free.'), findsOneWidget);
      expect(_button<FilledButton>('Accept Sun 13 Dec, 9:00 am'), findsOne);
      expect(_button<FilledButton>('Accept Mon 14 Dec, 5:00 pm'), findsOne);
      // A time gone since is said, not offered.
      expect(find.words('Tue 15 Dec, 7:00 am: No longer free'), findsOneWidget);
      expect(
        _button<FilledButton>('Tue 15 Dec, 7:00 am: No longer free'),
        findsNothing,
      );
      expect(_button<OutlinedButton>('Decline'), findsOneWidget);
    });
  });

  group("Answering the coach's request", () {
    testPhone('accepts the time picked, and shows the notice', (t) async {
      final app = await _openLesson(
        t,
        _app(
          lesson: _lesson({'coach_request': _request}),
          reply: (o) => o.path == '$_lessonPath/requests/r1/accept'
              ? jsonReply(
                  200,
                  _changed(
                    'The lesson is now Mon 14 Dec, 5:00 pm. Daniel has been '
                    'told.',
                    _lesson({'when': 'Mon 14 Dec, 5:00 pm'}),
                  ),
                )
              : null,
        ),
      );
      final homeReads = app.requestsTo('GET', _homePath).length;
      await _tap(t, find.words('Accept Mon 14 Dec, 5:00 pm'));
      expect(_posts(app, 'requests/r1/accept').single.data, {
        'starts_at': '2026-12-14T17:00:00.000+08:00',
        'shown': 'free',
      });
      expect(
        find.words(
          'The lesson is now Mon 14 Dec, 5:00 pm. Daniel has been told.',
        ),
        findsOneWidget,
      );
      expect(find.words('Mon 14 Dec, 5:00 pm'), findsOneWidget);
      expect(find.text('Daniel asks to move this lesson'), findsNothing);
      // Home is read again, so it shows the lesson's new time.
      await _tap(t, find.byTooltip('Back'));
      expect(app.requestsTo('GET', _homePath).length, greaterThan(homeReads));
    });

    testPhone('declines', (t) async {
      final app = await _openLesson(
        t,
        _app(
          lesson: _lesson({'coach_request': _request}),
          reply: (o) => o.path == '$_lessonPath/requests/r1/decline'
              ? jsonReply(
                  200,
                  _changed(
                    'The lesson stays on Sat 12 Dec, 11:00 am. Daniel has '
                    'been told.',
                  ),
                )
              : null,
        ),
      );
      await _tap(t, find.text('Decline'));
      expect(_posts(app, 'requests/r1/decline'), hasLength(1));
      expect(find.textContaining('The lesson stays on'), findsOneWidget);
    });

    testPhone('what the card said has changed: it shows the new words, and '
        'the next press sends them back', (t) async {
      const late =
          'The new time is less than 24 hours away: once you accept, you pay '
          'for the lesson even if you cancel.';
      const changed = 'test message for shown_changed';
      Map<String, dynamic> asked(List<String> lines, String shown) => _lesson({
        'coach_request': {
          ..._request,
          'lines': lines,
          'choices': [
            {
              'starts_at': '2026-12-13T09:00:00.000+08:00',
              'shown': shown,
              'free': true,
              'label': 'Accept',
            },
          ],
        },
      });
      var pressed = false;
      final app = await _openLesson(
        t,
        _app(
          lesson: asked(['Moving a lesson is free.'], 'free'),
          reply: (o) {
            if (o.path == '$_lessonPath/requests/r1/accept') {
              pressed = true;
              return errorReply(409, 'shown_changed');
            }
            return pressed && o.path == _lessonPath
                ? jsonReply(200, asked([late], 'late'))
                : null;
          },
        ),
      );
      await _tap(t, find.words('Accept'));
      expect(find.text(changed), findsOneWidget);
      expect(find.text(late), findsOneWidget);
      await _tap(t, find.words('Accept'));
      expect(
        [for (final o in _posts(app, 'requests/r1/accept')) o.data['shown']],
        ['free', 'late'],
      );
    });

    testPhone('says a refusal there, and can be tried again', (t) async {
      final app = await _openLesson(
        t,
        _app(
          lesson: _lesson({'coach_request': _request}),
          reply: (o) => o.path == '$_lessonPath/requests/r1/accept'
              ? errorReply(409, 'time_not_free')
              : null,
        ),
      );
      await _tap(t, find.words('Accept Sun 13 Dec, 9:00 am'));
      final message = find.text('test message for time_not_free');
      expect(message, findsOneWidget);
      // Said inside the request, under its buttons.
      expect(
        t.getTopLeft(message).dy,
        greaterThan(t.getTopLeft(find.text('Decline')).dy),
      );
      // It goes while the next press is on its way.
      final answer = slow(app);
      await t.tap(find.words('Accept Mon 14 Dec, 5:00 pm'));
      await t.pump();
      expect(message, findsNothing);
      answer();
      await t.pumpAndSettle();
      expect(message, findsOneWidget);
      expect(_posts(app, 'requests/r1/accept'), hasLength(2));
    });

    for (final (what, leave) in [
      (
        'opening Cancel lesson',
        (WidgetTester t) async {
          await _tap(t, find.text('Cancel lesson'));
          await _tap(t, find.text('Keep the lesson'));
        },
      ),
      (
        'pulling the page down',
        (WidgetTester t) async {
          await t.fling(find.text('Decline'), const Offset(0, 900), 1500);
          await t.pumpAndSettle();
        },
      ),
    ]) {
      testPhone('a refusal is gone after $what', (t) async {
        await _openLesson(
          t,
          _app(
            lesson: _lesson({'coach_request': _request}),
            reply: (o) =>
                o.method == 'POST' ? errorReply(409, 'time_not_free') : null,
          ),
        );
        await _tap(t, find.text('Decline'));
        expect(find.text('test message for time_not_free'), findsOneWidget);
        await leave(t);
        expect(find.text('Daniel asks to move this lesson'), findsOneWidget);
        expect(find.text('test message for time_not_free'), findsNothing);
      });
    }

    testPhone('Decline shows the wait when it was the one pressed', (t) async {
      final app = await _openLesson(
        t,
        _app(
          lesson: _lesson({'coach_request': _request}),
          reply: (o) => o.method == 'POST'
              ? jsonReply(200, _changed('The lesson stays.'))
              : null,
        ),
      );
      final answer = slow(app);
      await t.tap(find.text('Decline'));
      await t.pump();
      expect(_sending(), findsOneWidget);
      expect(_sending('Decline'), findsOneWidget);
      answer();
      await t.pumpAndSettle();
      expect(find.text('The lesson stays.'), findsOneWidget);
    });

    testPhone('sends once however often it is tapped', (t) async {
      final gate = Completer<void>();
      final app = await _openLesson(
        t,
        _app(
          lesson: _lesson({'coach_request': _request}),
          reply: (o) => o.path == '$_lessonPath/requests/r1/accept'
              ? jsonReply(200, _changed('The lesson is now Sun 13 Dec.'))
              : null,
        ),
      );
      app.adapter.hold = gate.future;
      final accept = find.words('Accept Sun 13 Dec, 9:00 am');
      await t.tap(accept);
      await t.pump();
      await t.tap(accept, warnIfMissed: false);
      await t.pump();
      final button = t.widget<FilledButton>(
        _button<FilledButton>('Accept Sun 13 Dec, 9:00 am'),
      );
      expect(button.onPressed, isNull);
      expect(
        t.widget<OutlinedButton>(_button<OutlinedButton>('Decline')).onPressed,
        isNull,
      );
      // The wait shows on the button that was pressed, and only there.
      expect(_sending(), findsOneWidget);
      expect(_sending('Accept Sun 13 Dec, 9:00 am'), findsOneWidget);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(_posts(app, 'requests/r1/accept'), hasLength(1));
    });
  });

  testPhone('a double tap on Accept accepts once', (t) async {
    final app = await _openLesson(
      t,
      _app(
        lesson: _lesson({'coach_request': _request}),
        reply: (o) => o.path == '$_lessonPath/requests/r1/accept'
            ? jsonReply(200, _changed('The lesson is now Sun 13 Dec.'))
            : null,
      ),
    );
    final accept = find.words('Accept Sun 13 Dec, 9:00 am');
    await t.tap(accept);
    await t.tap(accept);
    await t.pumpAndSettle();
    expect(_posts(app, 'requests/r1/accept'), hasLength(1));
  });

  for (final (list, lessons) in [
    (Routes.studentLessons, '/api/v1/student/lessons'),
    (Routes.studentHistory, '/api/v1/student/lessons/history'),
  ]) {
    testPhone('cancelled from a lesson opened on $list, that is read '
        'again', (t) async {
      final app = _app(
        reply: (o) => o.method == 'POST'
            ? jsonReply(200, _changed('The lesson is cancelled.', _cancelled))
            : null,
      );
      await app.pump(t);
      final router = app.container.read(routerProvider)..go(list);
      await t.pumpAndSettle();
      unawaited(router.push(Routes.studentLesson(_id)));
      await t.pumpAndSettle();
      final read = app.requestsTo('GET', lessons).length;
      await _tap(t, find.text('Cancel lesson'));
      await _tap(t, _button<OutlinedButton>('Cancel lesson'));
      expect(_posts(app, 'cancel'), hasLength(1));
      router.pop();
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', lessons).length, greaterThan(read));
    });
  }

  group('Taking a request back', () {
    testPhone('one whose answer was lost is gone once it is read again', (
      t,
    ) async {
      final own = _example('lesson_change')['lesson']['own_request'];
      var taken = false;
      await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.method == 'POST') {
              taken = true;
              return offline(o);
            }
            return !taken && o.path == _lessonPath
                ? jsonReply(200, _lesson({'own_request': own}))
                : null;
          },
        ),
      );
      await _tap(t, find.text('Take back request'));
      expect(find.text('You asked to move this lesson'), findsNothing);
      expect(find.textContaining('Could not reach HiCoach'), findsNothing);
    });

    for (final (what, lesson, path) in [
      (
        'a request to move',
        _lesson({
          'own_request': _example('lesson_change')['lesson']['own_request'],
        }),
        'requests/${_example('lesson_change')['lesson']['own_request']['id']}'
            '/take_back',
      ),
      (
        'a booking',
        _lesson({
          'buttons': {..._noButtons, 'take_back': 'Take back request'},
        }),
        'take_back',
      ),
    ]) {
      testPhone('$what with no signal says so by its button, and can be '
          'pressed again', (t) async {
        var cut = false;
        final app = await _openLesson(
          t,
          _app(lesson: lesson, reply: (o) => cut ? offline(o) : null),
        );
        cut = true;
        final button = find.text('Take back request');
        for (var press = 1; press <= 2; press++) {
          final answer = slow(app);
          await t.tap(button);
          await t.pump();
          expect(_sending('Take back request'), findsOneWidget);
          answer();
          await t.pumpAndSettle();
          expect(_posts(app, path), hasLength(press));
          final said = find.textContaining('Could not reach HiCoach');
          expect(said, findsOneWidget);
          expect(t.getTopLeft(said).dy, greaterThan(t.getTopLeft(button).dy));
        }
      });
    }

    testPhone('takes back the request to move it', (t) async {
      final own = _example('lesson_change')['lesson']['own_request'];
      final app = await _openLesson(
        t,
        _app(
          lesson: _lesson({'own_request': own, 'buttons': _noButtons}),
          reply: (o) => o.path == '$_lessonPath/requests/${own['id']}/take_back'
              ? jsonReply(
                  200,
                  _changed(
                    'Your request is taken back. The lesson stays on Sat 19 '
                    'Dec, 11:00 am.',
                  ),
                )
              : null,
        ),
      );
      expect(find.text('You asked to move this lesson'), findsOneWidget);
      await _tap(t, find.text('Take back request'));
      expect(_posts(app, 'requests/${own['id']}/take_back'), hasLength(1));
      expect(find.textContaining('Your request is taken back.'), findsOne);
      expect(find.text('You asked to move this lesson'), findsNothing);
    });

    testPhone('takes back a booking the coach has not answered', (t) async {
      final app = await _openLesson(
        t,
        _app(
          lesson: _lesson({
            'status': 'Waiting for Daniel',
            'buttons': {..._noButtons, 'take_back': 'Take back request'},
            'take_back_shown': '8000',
          }),
          reply: (o) => o.path == '$_lessonPath/take_back'
              ? jsonReply(
                  200,
                  _changed(
                    'Your request is taken back.',
                    _lesson({
                      'status': 'Cancelled',
                      'tone': 'cancelled',
                      'booked': false,
                      'buttons': _noButtons,
                    }),
                  ),
                )
              : null,
        ),
      );
      expect(find.text('Move lesson'), findsNothing);
      await _tap(t, find.text('Take back request'));
      expect(_posts(app, 'take_back').single.data, {'shown': '8000'});
      expect(find.text('Your request is taken back.'), findsOneWidget);
      expect(find.text('Take back request'), findsNothing);
    });

    testPhone('a lesson gone meanwhile says so and goes back', (t) async {
      final app = await _openLesson(
        t,
        _app(
          lesson: _lesson({
            'buttons': {..._noButtons, 'take_back': 'Take back request'},
          }),
          reply: (o) => o.path == '$_lessonPath/take_back'
              ? errorReply(404, 'not_found')
              : null,
        ),
      );
      await _tap(t, find.text('Take back request'));
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.studentLessons,
      );
    });
  });

  group('Cancelling', () {
    testPhone('a lesson says what it costs first, then cancels', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_lessonPath/cancel'
              ? jsonReply(
                  200,
                  _changed(
                    'The lesson is cancelled. Daniel has been told.',
                    _lesson({
                      'status': 'Cancelled',
                      'tone': 'cancelled',
                      'booked': false,
                      'buttons': _noButtons,
                    }),
                  ),
                )
              : null,
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      expect(
        app.requestsTo('GET', '$_lessonPath/cancel').single.queryParameters,
        isEmpty,
      );
      final question = find.words('Cancel Sat 19 Dec, 11:00 am?');
      final cost = find.words(
        'Nothing is charged. Your 1 h of credit comes back.',
      );
      expect(question, findsOneWidget);
      expect(cost, findsOneWidget);
      expect(
        t.getTopLeft(cost).dy,
        lessThan(t.getTopLeft(find.text('Tell Daniel why (optional)')).dy),
      );
      await t.enterText(find.byType(TextField), '  Chloe is unwell.  ');
      await _tap(t, _button<OutlinedButton>('Cancel lesson'));
      expect(_posts(app, 'cancel').single.data, {
        'scope': 'this_lesson',
        'shown_cost': '0-0-0-60-1797649200',
        'note': 'Chloe is unwell.',
      });
      expect(question, findsNothing);
      expect(
        find.text('The lesson is cancelled. Daniel has been told.'),
        findsOneWidget,
      );
      expect(find.text('Cancelled'), findsOneWidget);
    });

    testPhone('when it costs something else by now, says the new cost', (
      t,
    ) async {
      final late = {
        ..._example('cancel'),
        'intro_lines': [
          "It's less than 24 hours before the lesson, so the lesson is "
              'charged: S\$80.',
        ],
        'shown_cost': '1-0-8000',
      };
      var closed = false;
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.path != '$_lessonPath/cancel') return null;
            if (o.method == 'GET') return closed ? jsonReply(200, late) : null;
            if (closed) return jsonReply(200, _changed('Cancelled.'));
            closed = true;
            return errorReply(409, 'cancel_cost_changed');
          },
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      expect(
        find.words('Nothing is charged. Your 1 h of credit comes back.'),
        findsOneWidget,
      );
      await t.enterText(find.byType(TextField), 'Unwell');
      await _tap(t, _button<OutlinedButton>('Cancel lesson'));
      expect(find.text('test message for cancel_cost_changed'), findsOneWidget);
      expect(find.textContaining('Nothing is charged.'), findsNothing);
      expect(find.textContaining('less than 24 hours'), findsOneWidget);
      expect(find.text('Unwell'), findsOneWidget);
      await _tap(t, _button<OutlinedButton>('Cancel lesson'));
      expect(_posts(app, 'cancel').last.data, {
        'scope': 'this_lesson',
        'shown_cost': '1-0-8000',
        'note': 'Unwell',
      });
    });

    testPhone('a refusal is said on the lesson once its sheet is closed', (
      t,
    ) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_lessonPath/cancel'
              ? errorReply(409, 'cancel_cost_changed')
              : null,
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      await closeSheetBeforeAnswer(
        t,
        app,
        _button<OutlinedButton>('Cancel lesson'),
      );
      expect(find.text('test message for cancel_cost_changed'), findsOneWidget);
      // Still the lesson's page, still booked.
      expect(find.text('Cancel lesson'), findsOneWidget);
    });

    testPhone('a slow yes leaves the lesson open once its sheet is closed', (
      t,
    ) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_lessonPath/cancel'
              ? jsonReply(
                  200,
                  _changed(
                    'The lesson is cancelled. Daniel has been told.',
                    _lesson({
                      'status': 'Cancelled',
                      'tone': 'cancelled',
                      'booked': false,
                      'buttons': _noButtons,
                    }),
                  ),
                )
              : null,
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      await closeSheetBeforeAnswer(
        t,
        app,
        _button<OutlinedButton>('Cancel lesson'),
      );
      expect(
        find.text('The lesson is cancelled. Daniel has been told.'),
        findsOneWidget,
      );
      expect(find.text('Cancel lesson'), findsNothing);
    });

    testPhone('a weekly lesson asks what to cancel first', (t) async {
      await t.runAsync(loadAppFonts);
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.path != '$_lessonPath/cancel') return null;
            if (o.method == 'POST') {
              return jsonReply(
                200,
                _changed(
                  '3 lessons are cancelled, and the weekly lesson has '
                  'stopped. Daniel has been told.',
                ),
              );
            }
            return switch (o.queryParameters['scope']) {
              null => jsonReply(200, {
                ..._example('cancel'),
                'scope': null,
                'scope_question':
                    'Do you want to cancel just this lesson, or this and all '
                    'future lessons?',
                'scope_choices': [
                  {'scope': 'this_lesson', 'label': 'Just this lesson'},
                  {
                    'scope': 'all_later',
                    'label': 'This and all future lessons',
                  },
                ],
                'question': null,
                'intro_lines': [],
                'note_label': null,
                'button': null,
              }),
              _ => jsonReply(200, {
                ..._example('cancel'),
                'scope': 'all_later',
                'keep_label': 'Keep the lessons',
                'question': 'Cancel every lesson from Sat 19 Dec?',
                'intro_lines': ['Each lesson is listed with what it costs.'],
                'lines': [
                  {
                    'when': 'Sat 19 Dec, 11:00 am',
                    'cost':
                        "It's less than 24 hours before the lesson, so "
                        'you pay S\$80 and get no credit.',
                    'charged': true,
                  },
                  {
                    'when': 'Sat 26 Dec, 11:00 am',
                    'cost': 'Nothing is charged.',
                    'charged': false,
                  },
                ],
                'button': 'Cancel lessons',
              }),
            };
          },
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      expect(find.textContaining('Do you want to cancel just'), findsOneWidget);
      expect(find.text('Tell Daniel why (optional)'), findsNothing);
      // Taller than the phone, the question scrolls; the way out stays.
      await smallPhoneLargeText(t);
      expect(find.text('Keep the lesson').hitTestable(), findsOneWidget);
      await _tap(t, find.text('This and all future lessons'));
      expect(
        app.requestsTo('GET', '$_lessonPath/cancel').last.queryParameters,
        {'scope': 'all_later'},
      );
      expect(find.text('Cancel every lesson from Sat 19 Dec?'), findsOne);
      expect(find.words('Sat 26 Dec, 11:00 am'), findsOneWidget);
      expect(find.textContaining('you pay S\$80'), findsOneWidget);
      await _tap(t, find.text('Cancel lessons'));
      expect(_posts(app, 'cancel').single.data, {
        'scope': 'all_later',
        'shown_cost': '0-0-0-60-1797649200',
      });
      expect(find.textContaining('3 lessons are cancelled'), findsOneWidget);
    });

    testPhone('every later lesson costs something else by now: the new cost is '
        'read before it can be sent', (t) async {
      Map<String, dynamic> later(String cost, String shown) => {
        ..._example('cancel'),
        'scope': 'all_later',
        'question': 'Cancel every lesson from Sat 19 Dec?',
        'intro_lines': [cost],
        'button': 'Cancel lessons',
        'shown_cost': shown,
      };
      var changed = false;
      final slowly = Completer<void>();
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.path != '$_lessonPath/cancel') return null;
            if (o.method == 'POST') {
              if (changed) return jsonReply(200, _changed('Cancelled.'));
              changed = true;
              return errorReply(409, 'cancel_cost_changed');
            }
            if (o.queryParameters['scope'] == null) {
              return jsonReply(200, {
                ..._example('cancel'),
                'scope': null,
                'scope_choices': [
                  {'scope': 'this_lesson', 'label': 'Just this lesson'},
                  {'scope': 'all_later', 'label': 'All future lessons'},
                ],
                'question': null,
                'intro_lines': <String>[],
                'note_label': null,
                'button': null,
              });
            }
            return changed
                ? slowly.future.then(
                    (_) => jsonReply(200, later(r'You pay S$80.', 'dear')),
                  )
                : jsonReply(200, later('Nothing is charged.', 'free'));
          },
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      await _tap(t, find.text('All future lessons'));
      expect(find.text('Nothing is charged.'), findsOneWidget);
      await t.tap(find.text('Cancel lessons'));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100));
      // The old cost is no longer there to agree to.
      expect(find.text('Cancel lessons'), findsNothing);
      slowly.complete();
      await t.pumpAndSettle();
      expect(find.text('test message for cancel_cost_changed'), findsOneWidget);
      expect(find.text(r'You pay S$80.'), findsOneWidget);
      await _tap(t, find.text('Cancel lessons'));
      expect(
        [for (final o in _posts(app, 'cancel')) o.data],
        [
          {'scope': 'all_later', 'shown_cost': 'free'},
          {'scope': 'all_later', 'shown_cost': 'dear'},
        ],
      );
    });

    testPhone('a cancel whose answer was lost, and the second tap, show the '
        'lesson as it stands', (t) async {
      // 0: up; 1: cancelled, no signal; 2: signal again.
      var step = 0;
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (step == 1) return offline(o);
            if (o.method == 'POST' && o.path == '$_lessonPath/cancel') {
              if (step == 2) return errorReply(409, 'not_cancellable');
              step = 1;
              return offline(o);
            }
            return step == 2 && o.path == _lessonPath
                ? jsonReply(
                    200,
                    _lesson({
                      'status': 'Cancelled',
                      'tone': 'cancelled',
                      'booked': false,
                      'buttons': _noButtons,
                    }),
                  )
                : null;
          },
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      final send = _button<OutlinedButton>('Cancel lesson');
      await _tap(t, send);
      expect(find.textContaining('Could not reach HiCoach'), findsOneWidget);
      step = 2;
      final lists = app.requestsTo('GET', _homePath).length;
      await _tap(t, send);
      expect(find.words('Cancel Sat 19 Dec, 11:00 am?'), findsNothing);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('test message for not_cancellable'), findsNothing);
      await _tap(t, find.byTooltip('Back'));
      expect(app.requestsTo('GET', _homePath).length, greaterThan(lists));
    });

    testPhone('kept after a lost answer, the lesson is read again', (t) async {
      var step = 0;
      await _openLesson(
        t,
        _app(
          reply: (o) {
            if (step == 1) return offline(o);
            if (o.method == 'POST') {
              step = 1;
              return offline(o);
            }
            return step == 2 && o.path == _lessonPath
                ? jsonReply(
                    200,
                    _lesson({
                      'status': 'Cancelled',
                      'tone': 'cancelled',
                      'booked': false,
                      'buttons': _noButtons,
                    }),
                  )
                : null;
          },
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      await _tap(t, _button<OutlinedButton>('Cancel lesson'));
      step = 2;
      await _tap(t, find.text('Keep the lesson'));
      expect(find.text('Cancelled'), findsOneWidget);
    });

    testPhone('a lesson that has started meanwhile says so over its page', (
      t,
    ) async {
      var late = false;
      await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.method == 'POST' && o.path == '$_lessonPath/cancel') {
              late = true;
              return errorReply(409, 'not_cancellable');
            }
            return late && o.path == _lessonPath
                ? jsonReply(200, _lesson({'buttons': _noButtons}))
                : null;
          },
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      await _tap(t, _button<OutlinedButton>('Cancel lesson'));
      expect(find.words('Cancel Sat 19 Dec, 11:00 am?'), findsNothing);
      expect(find.text('test message for not_cancellable'), findsOneWidget);
    });

    testPhone('says a refusal in the sheet, which stays usable', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_lessonPath/cancel'
              ? errorReply(409, 'not_cancellable')
              : null,
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      await _tap(t, _button<OutlinedButton>('Cancel lesson'));
      expect(find.text('test message for not_cancellable'), findsOneWidget);
      expect(find.words('Cancel Sat 19 Dec, 11:00 am?'), findsOneWidget);
      final button = _button<OutlinedButton>('Cancel lesson');
      expect(t.widget<OutlinedButton>(button).onPressed, isNotNull);
      // It goes while the next press is on its way.
      final answer = slow(app);
      await t.tap(button);
      await t.pump();
      expect(find.text('test message for not_cancellable'), findsNothing);
      answer();
      await t.pumpAndSettle();
      expect(find.text('test message for not_cancellable'), findsOneWidget);
      await _tap(t, find.text('Keep the lesson'));
      expect(find.words('Cancel Sat 19 Dec, 11:00 am?'), findsNothing);
      expect(_posts(app, 'cancel'), hasLength(2));
    });

    testPhone('with a fault on the server the note stays, and is sent with the '
        'next press', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) =>
              o.method == 'POST' ? errorReply(500, 'server_error') : null,
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      await t.enterText(find.byType(TextField), 'Unwell');
      final send = _button<OutlinedButton>('Cancel lesson');
      await _tap(t, send);
      expect(find.text('test message for server_error'), findsOneWidget);
      expect(find.text('Unwell'), findsOneWidget);
      await _tap(t, send);
      expect(
        [for (final o in _posts(app, 'cancel')) (o.data as Map)['note']],
        ['Unwell', 'Unwell'],
      );
    });

    testPhone('a yes whose answer was lost closes the sheet over the '
        'cancelled lesson, and says no refusal', (t) async {
      var cancelled = false;
      await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.method == 'POST') {
              cancelled = true;
              return noAnswer(o);
            }
            return cancelled && o.path == _lessonPath
                ? jsonReply(200, {..._cancelled, 'booked': false})
                : null;
          },
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      await _tap(t, _button<OutlinedButton>('Cancel lesson'));
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    for (final (moment, method) in [
      ('when its sheet opens', 'GET'),
      ('on the last press', 'POST'),
    ]) {
      testPhone('a lesson found gone $moment says so on Lessons', (t) async {
        final app = await _openLesson(
          t,
          _app(
            reply: (o) => o.method == method && o.path == '$_lessonPath/cancel'
                ? errorReply(404, 'not_found')
                : null,
          ),
        );
        await _tap(t, find.text('Cancel lesson'));
        if (method == 'POST') {
          await _tap(t, _button<OutlinedButton>('Cancel lesson'));
        }
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('test message for not_found'), findsOneWidget);
        expect(
          app.container.read(routerProvider).state.uri.path,
          Routes.studentLessons,
        );
      });
    }

    testPhone('a double tap sends once, with the way out and the note off '
        'meanwhile', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) =>
              o.method == 'POST' ? errorReply(409, 'not_cancellable') : null,
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      final answer = slow(app);
      // Twice before the first shows on the screen.
      await t.tap(_button<OutlinedButton>('Cancel lesson'));
      await t.tap(_button<OutlinedButton>('Cancel lesson'));
      await t.pump();
      final keep = _button<TextButton>('Keep the lesson');
      expect(t.widget<TextButton>(keep).onPressed, isNull);
      expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      answer();
      await t.pumpAndSettle();
      expect(_posts(app, 'cancel'), hasLength(1));
      expect(t.widget<TextButton>(keep).onPressed, isNotNull);
      expect(t.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    });

    testPhone('a note takes no more than the server does, and keeping the '
        'lesson asks before it is lost', (t) async {
      await _openLesson(t, _app());
      await _tap(t, find.text('Cancel lesson'));
      await t.enterText(find.byType(TextField), 'a' * 301);
      await t.pumpAndSettle();
      expect(find.text('a' * 300), findsOneWidget);
      await _tap(t, find.text('Keep the lesson'));
      expect(find.text('Leave without saving?'), findsOneWidget);
      await _tap(t, find.text('Keep writing'));
      expect(find.text('a' * 300), findsOneWidget);
    });

    testPhone('sends once however often it is tapped', (t) async {
      final gate = Completer<void>();
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_lessonPath/cancel'
              ? jsonReply(200, _changed('The lesson is cancelled.'))
              : null,
        ),
      );
      await _tap(t, find.text('Cancel lesson'));
      app.adapter.hold = gate.future;
      final send = _button<OutlinedButton>('Cancel lesson');
      await t.tap(send);
      await t.pump();
      await t.tap(send, warnIfMissed: false);
      await t.pump();
      expect(t.widget<OutlinedButton>(send).onPressed, isNull);
      expect(_sending('Cancel lesson'), findsOneWidget);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(_posts(app, 'cancel'), hasLength(1));
    });

    testPhone('waits, then says when it could not load, with a retry', (
      t,
    ) async {
      var up = false;
      final gate = Completer<void>();
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.path == '$_lessonPath/cancel'
              ? (up ? jsonReply(200, _example('cancel')) : offline(o))
              : null,
        ),
      );
      app.adapter.hold = gate.future;
      await t.tap(find.text('Cancel lesson'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      up = true;
      await _tap(t, find.text('Try again'));
      expect(find.words('Cancel Sat 19 Dec, 11:00 am?'), findsOneWidget);
    });
  });

  group('Moving', () {
    testPhone('picks times, sends them, and shows the request', (t) async {
      final after = _example('lesson_change');
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_lessonPath/move'
              ? jsonReply(200, after)
              : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      expect(find.words('Move Sat 19 Dec, 11:00 am'), findsOneWidget);
      expect(find.text('Sun 13 Dec'), findsOneWidget);
      final send = _button<FilledButton>('Ask Daniel');
      // Nothing to send until a time is picked.
      expect(t.widget<FilledButton>(send).onPressed, isNull);
      await _tap(t, find.words('9:00 am'));
      await _tap(t, find.words('8:00 am'));
      // Each is picked on its day and under "Suggested".
      expect(find.text('Chosen'), findsNWidgets(4));
      expect(find.bySemanticsLabel('Sun 13 Dec, 9:00 am, chosen'), findsOne);
      // Tapped again, a time is no longer picked.
      await _tap(t, find.words('9:00 am'));
      await _tap(t, find.words('9:00 am'));
      await t.enterText(find.byType(TextField), 'After school is best.');
      final told = browserHistory(t);
      await _tap(t, send);
      expect(_posts(app, 'move').single.data, {
        'times': ['2026-12-16T08:00:00+08:00', '2026-12-13T09:00:00+08:00'],
        'scope': 'this_lesson',
        'shown': '1797649200',
        'note': 'After school is best.',
      });
      expect(told.single.$2, isTrue, reason: "takes the form's place");
      // Back on the lesson's page, with the notice and the request.
      expect(find.text(after['notice'] as String), findsOneWidget);
      expect(find.text('You asked to move this lesson'), findsOneWidget);
      expect(find.text('Take back request'), findsOneWidget);
    });

    testPhone('a weekly lesson asks what to move and until when', (t) async {
      final move = _example('move');
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.path != '$_lessonPath/move') return null;
            if (o.method == 'POST') {
              return jsonReply(200, _example('lesson_change'));
            }
            final q = o.queryParameters;
            return jsonReply(200, switch ((q['scope'], q['until_on'])) {
              (null, _) => {
                ...move,
                'scope': null,
                'title': 'What do you want to move?',
                'scope_choices': [
                  {
                    'scope': 'this_lesson',
                    'label': 'This lesson only',
                    'hint': 'The weekly lesson stays on Saturdays at 11:00 am.',
                  },
                  {
                    'scope': 'until',
                    'label': 'Until a date',
                    'hint': 'The lessons up to a date you pick move.',
                  },
                ],
                'intro_lines': [],
                'suggested': null,
                'days': [],
                'note_label': null,
                'button': null,
              },
              ('until', null) => {
                ...move,
                'scope': 'until',
                'title': 'Until when?',
                'until_hint': 'After it they go back to Saturdays.',
                'until_label': 'Last lesson to move',
                'until_choices': [
                  {'value': '2026-12-26', 'label': 'Sat 26 Dec'},
                  {'value': '2027-01-02', 'label': 'Sat 2 Jan'},
                ],
                'continue_label': 'Continue',
                'intro_lines': [],
                'suggested': null,
                'days': [],
                'note_label': null,
                'button': null,
              },
              _ => {
                ...move,
                'scope': 'until',
                'until_on': '2027-01-02',
                'title': 'Move the lessons from Sat 19 Dec to Sat 2 Jan',
                'one_time': true,
                'suggested': null,
                'days': [
                  {
                    'label': 'Sun 20 Dec',
                    'slots': [
                      {
                        'label': '9:00 am',
                        'value': '2026-12-20T09:00:00+08:00',
                        'note':
                            'No lesson on Sun 27 Dec: Daniel isn\'t free '
                            'then.',
                      },
                      {
                        'label': '10:00 am',
                        'value': '2026-12-20T10:00:00+08:00',
                        'note': null,
                      },
                    ],
                  },
                ],
              },
            });
          },
        ),
      );
      await _tap(t, find.text('Move lesson'));
      expect(find.text('What do you want to move?'), findsOneWidget);
      expect(find.textContaining('stays on Saturdays'), findsOneWidget);
      await _tap(t, find.text('Until a date'));
      expect(find.text('Until when?'), findsOneWidget);
      expect(find.text('Last lesson to move'), findsOneWidget);
      expect(find.text('After it they go back to Saturdays.'), findsOneWidget);
      // Back, on the screen or the phone's own, goes one step at a time.
      await _tap(t, find.text('Sat 2 Jan'));
      await _tap(t, find.words('9:00 am'));
      await _tap(t, find.byTooltip('Back'));
      expect(find.text('Until when?'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('What do you want to move?'), findsOneWidget);
      await _tap(t, find.text('Until a date'));
      await _tap(t, find.text('Sat 2 Jan'));
      expect(find.text('Chosen'), findsNothing);
      expect(app.requestsTo('GET', '$_lessonPath/move').last.queryParameters, {
        'scope': 'until',
        'until_on': '2027-01-02',
      });
      // One time only: picking another replaces it.
      await _tap(t, find.words('9:00 am'));
      expect(find.textContaining('No lesson on Sun 27 Dec'), findsOneWidget);
      await _tap(t, find.words('10:00 am'));
      expect(find.text('Chosen'), findsOneWidget);
      expect(find.textContaining('No lesson on Sun 27 Dec'), findsNothing);
      await _tap(t, find.text('Ask Daniel'));
      expect(_posts(app, 'move').single.data, {
        'times': ['2026-12-20T10:00:00+08:00'],
        'scope': 'until',
        'until_on': '2027-01-02',
        'shown': '1797649200',
      });
    });

    for (final (what, button) in [
      ('move', 'Move lesson'),
      ('cancel', 'Cancel lesson'),
    ]) {
      testPhone('$button of a lesson the other parent has just cancelled: says '
          'so, and goes back to it as cancelled', (t) async {
        const said = 'This lesson is already cancelled.';
        var cancelled = false;
        final app = await _openLesson(
          t,
          _app(
            reply: (o) => switch (o.path) {
              _lessonPath when cancelled => jsonReply(200, _cancelled),
              _ when o.path == '$_lessonPath/$what' => jsonReply(409, {
                'error': {'code': 'already_cancelled', 'message': said},
              }),
              _ => null,
            },
          ),
        );
        cancelled = true;
        await _tap(t, find.text(button));
        expect(find.text(said), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
        await _tap(t, find.text('Back to the lesson'));
        expect(
          app.container.read(routerProvider).state.uri.path,
          Routes.studentLesson(_id),
        );
        expect(find.text(said), findsNothing);
        expect(find.text('Cancelled'), findsOneWidget);
        expect(find.text(button), findsNothing);
      });
    }

    testPhone('a weekly lesson: a step back drops the refusal and keeps the '
        'note, and Back while it is sent leaves the page', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.path != '$_lessonPath/move') return null;
            if (o.method == 'POST') return errorReply(422, 'too_many_times');
            return o.queryParameters['scope'] != null
                ? null
                : jsonReply(200, {
                    ..._example('move'),
                    'scope': null,
                    'title': 'What do you want to move?',
                    'scope_choices': [
                      {
                        'scope': 'this_lesson',
                        'label': 'This lesson only',
                        'hint': null,
                      },
                    ],
                    'intro_lines': <String>[],
                    'suggested': null,
                    'days': <Object>[],
                    'note_label': null,
                    'button': null,
                  });
          },
        ),
      );
      final refusal = find.text('test message for too_many_times');
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.text('This lesson only'));
      await _tap(t, find.words('9:00 am'));
      await t.enterText(find.byType(TextField), 'After school');
      await _tap(t, find.text('Ask Daniel'));
      expect(refusal, findsOneWidget);
      await _tap(t, find.byTooltip('Back'));
      expect(find.text('What do you want to move?'), findsOneWidget);
      await _tap(t, find.text('This lesson only'));
      expect(refusal, findsNothing);
      expect(find.text('After school'), findsOneWidget);

      await _tap(t, find.words('9:00 am'));
      final answer = slow(app);
      await t.tap(find.text('Ask Daniel'));
      await t.pump();
      await t.tap(find.byTooltip('Back'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.studentLesson(_id),
      );
      answer();
      await t.pumpAndSettle();
      expect(refusal, findsOneWidget);
    });

    testPhone("with a note typed, the page's Back and the phone's ask before "
        'it is lost', (t) async {
      final app = await _openLesson(t, _app());
      await _tap(t, find.text('Move lesson'));
      await t.enterText(find.byType(TextField), 'After school');
      await t.pumpAndSettle();
      for (final back in [
        () => t.tap(find.byTooltip('Back')),
        () => t.binding.handlePopRoute(),
      ]) {
        await back();
        await t.pumpAndSettle();
        expect(find.text('Leave without saving?'), findsOneWidget);
        await _tap(t, find.text('Keep writing'));
        expect(find.text('After school'), findsOneWidget);
      }
      await _tap(t, find.byTooltip('Back'));
      await _tap(t, find.text('Leave'));
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.studentLesson(_id),
      );
    });

    testPhone("opened by its address, the phone's Back goes to the lesson", (
      t,
    ) async {
      final app = _app();
      await app.pump(t);
      final router = app.container.read(routerProvider)
        ..go(Routes.studentMove(_id));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(router.state.uri.path, Routes.studentLesson(_id));
      expect(find.text('Move lesson'), findsOneWidget);
    });

    testPhone('a double tap asks once, and nothing can be changed while it is '
        'sent', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) =>
              o.method == 'POST' ? errorReply(422, 'too_many_times') : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.words('9:00 am'));
      final send = find.text('Ask Daniel');
      final answer = slow(app);
      // Twice before the first shows on the screen.
      await t.tap(send);
      await t.tap(send);
      await t.pump();
      expect(_sending('Ask Daniel'), findsOneWidget);
      expect(
        t
            .widget<TextButton>(_button<TextButton>('Keep the lesson as it is'))
            .onPressed,
        isNull,
      );
      expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      for (final time in ['Sun 13 Dec, 9:00 am', 'Sun 13 Dec, 7:00 am']) {
        await t.tap(
          find.bySemanticsLabel(RegExp(time)).first,
          warnIfMissed: false,
        );
      }
      await t.pump();
      expect(find.text('Chosen'), findsNWidgets(2));
      answer();
      await t.pumpAndSettle();
      expect(_posts(app, 'move'), hasLength(1));
      // Another time picked, the refusal is gone.
      final refusal = find.text('test message for too_many_times');
      expect(refusal, findsOneWidget);
      await _tap(t, find.words('8:00 am'));
      expect(refusal, findsNothing);
    });

    for (final (moment, method) in [
      ('when it opens', 'GET'),
      ('on Ask Daniel', 'POST'),
    ]) {
      testPhone('a lesson found gone $moment says so on Lessons', (t) async {
        final app = await _openLesson(
          t,
          _app(
            reply: (o) => o.method == method && o.path == '$_lessonPath/move'
                ? errorReply(404, 'not_found')
                : null,
          ),
        );
        await _tap(t, find.text('Move lesson'));
        if (method == 'POST') {
          await _tap(t, find.words('9:00 am'));
          await _tap(t, find.text('Ask Daniel'));
        }
        expect(find.text('test message for not_found'), findsOneWidget);
        expect(
          app.container.read(routerProvider).state.uri.path,
          Routes.studentLessons,
        );
      });
    }

    testPhone('a lesson that has started meanwhile says so over its page', (
      t,
    ) async {
      var late = false;
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.method == 'POST') {
              late = true;
              return errorReply(409, 'not_movable');
            }
            return late && o.path == _lessonPath
                ? jsonReply(200, _lesson({'buttons': _noButtons}))
                : null;
          },
        ),
      );
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.words('9:00 am'));
      await _tap(t, find.text('Ask Daniel'));
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.studentLesson(_id),
      );
      expect(find.text('test message for not_movable'), findsOneWidget);
    });

    testPhone('refused with the lesson still to move, the times and the note '
        'stay to ask again', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) =>
              o.method == 'POST' ? errorReply(409, 'coach_off') : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.words('9:00 am'));
      await t.enterText(find.byType(TextField), 'After school');
      for (var press = 1; press <= 2; press++) {
        await _tap(t, find.text('Ask Daniel'));
        expect(find.text('test message for coach_off'), findsOneWidget);
        expect(_posts(app, 'move'), hasLength(press));
      }
      expect(_posts(app, 'move').last.data, _posts(app, 'move').first.data);
    });

    testPhone('times that can\'t be read again after one went are not shown '
        'as free, and come back with what was picked', (t) async {
      // 0: up; 1: a time went, no signal; 2: signal again.
      var step = 0;
      await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.path != '$_lessonPath/move') return null;
            if (o.method == 'POST') {
              step = 1;
              return errorReply(422, 'slot_not_offered');
            }
            return step == 1 ? offline(o) : null;
          },
        ),
      );
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.words('9:00 am'));
      await t.enterText(find.byType(TextField), 'After school');
      await _tap(t, find.text('Ask Daniel'));
      expect(find.words('9:00 am'), findsNothing);
      expect(find.text('Ask Daniel'), findsNothing);
      step = 2;
      await _tap(t, find.text('Try again'));
      expect(find.text('Chosen'), findsNWidgets(2));
      expect(find.text('After school'), findsOneWidget);
    });

    testPhone('a note takes no more than the server does', (t) async {
      await _openLesson(t, _app());
      await _tap(t, find.text('Move lesson'));
      await t.enterText(find.byType(TextField), 'a' * 301);
      await t.pumpAndSettle();
      expect(find.text('a' * 300), findsOneWidget);
    });

    testPhone('no free time, from a server that names no coach: no button that '
        'opens nothing', (t) async {
      await _openLesson(
        t,
        _app(
          reply: (o) => o.path == '$_lessonPath/move'
              ? jsonReply(200, {
                  ..._example('move')..remove('coach_slug'),
                  'suggested': null,
                  'days': <Object>[],
                  'none_line': 'Daniel has no free times. Message Daniel.',
                  'message_label': 'Message Daniel',
                  'note_label': null,
                  'button': null,
                })
              : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      expect(find.textContaining('Daniel has no free times'), findsOneWidget);
      expect(find.text('Message Daniel'), findsNothing);
      expect(find.text('Keep the lesson as it is'), findsOneWidget);
    });

    testPhone('says when the coach has no free time', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.path == '$_lessonPath/move'
              ? jsonReply(200, {
                  ..._example('move'),
                  'intro_lines': [],
                  'suggested': null,
                  'days': [],
                  'none_line':
                      'Daniel has no free times before Sun 17 Jan. Message '
                      'Daniel to find a time.',
                  'message_label': 'Message Daniel',
                  'note_label': null,
                  'button': null,
                })
              : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      expect(find.textContaining('Daniel has no free times'), findsOneWidget);
      // The words tell her to message him: the button opens the chat.
      await _tap(t, _button<FilledButton>('Message Daniel'));
      final router = app.container.read(routerProvider);
      expect(router.state.uri.path, Routes.studentChat('daniel-reyes'));
      router.pop();
      await t.pumpAndSettle();
      await _tap(t, find.text('Keep the lesson as it is'));
      expect(find.text('Move lesson'), findsOneWidget);
    });

    testPhone('a long list of days opens from its first 3, and the times '
        'picked are said by the button', (t) async {
      await _openLesson(
        t,
        _app(
          reply: (o) => o.path == '$_lessonPath/move'
              ? jsonReply(200, {
                  ..._example('move'),
                  'days': [
                    for (var d = 13; d < 18; d++)
                      {
                        'label': 'Day $d',
                        'slots': [
                          {
                            'label': '$d:00',
                            'value': '2026-12-${d}T09:00:00+08:00',
                            'note': null,
                          },
                        ],
                      },
                  ],
                  'fold': {
                    'first_days': 3,
                    'more_label': 'Show 2 more days',
                    'fewer_label': 'Show fewer days',
                  },
                })
              : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      expect(find.text('Day 15'), findsOneWidget);
      expect(find.text('Day 16'), findsNothing);
      // A screen reader hears on the button itself that it opens something.
      final heard = t.ensureSemantics();
      expect(
        t.getSemantics(find.text('Show 2 more days')),
        isSemantics(isButton: true, hasExpandedState: true, isExpanded: false),
      );
      await _tap(t, find.text('Show 2 more days'));
      expect(
        t.getSemantics(find.text('Show fewer days')),
        isSemantics(isButton: true, isExpanded: true),
      );
      heard.dispose();
      expect(find.text('Day 17'), findsOneWidget);
      await _tap(t, find.text('17:00'));
      await _tap(t, find.text('13:00'));
      await _tap(t, find.text('Show fewer days'));
      expect(find.text('Day 17'), findsNothing);
      expect(find.text('Day 13, 13:00; Day 17, 17:00'), findsOneWidget);
    });

    testPhone('a long list of days opens around the lesson, with the earlier '
        'days behind a button of their own', (t) async {
      await _openLesson(
        t,
        _app(
          reply: (o) => o.path == '$_lessonPath/move'
              ? jsonReply(200, {
                  ..._example('move'),
                  'days': [
                    for (var d = 13; d < 20; d++)
                      {
                        'label': 'Day $d',
                        'slots': [
                          {
                            'label': '$d:00',
                            'value': '2026-12-${d}T09:00:00+08:00',
                            'note': null,
                          },
                        ],
                      },
                  ],
                  'fold': {
                    'first_shown': 2,
                    'first_days': 3,
                    'earlier_label': 'Show 2 earlier days',
                    'later_label': 'Show 2 more days',
                    'more_label': 'Show 4 more days',
                    'fewer_label': 'Show fewer days',
                  },
                })
              : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      List<String> shown() => [
        for (var d = 13; d < 20; d++)
          if (find.text('Day $d').evaluate().isNotEmpty) '$d',
      ];
      expect(shown(), ['15', '16', '17']);
      await _tap(t, find.text('Show 2 earlier days'));
      expect(shown(), ['13', '14', '15', '16', '17']);
      await _tap(t, find.text('Show 2 more days'));
      expect(shown(), hasLength(7));
      await _tap(t, find.text('Show fewer days').first);
      expect(shown(), ['15', '16', '17', '18', '19']);
      expect(find.text('Show 2 earlier days'), findsOneWidget);
    });

    testPhone('a request whose answer was lost shows on the lesson, not as '
        'one more refusal', (t) async {
      var asked = false;
      await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.method == 'POST' && o.path == '$_lessonPath/move') {
              asked = true;
              return offline(o);
            }
            return asked && o.path == _lessonPath
                ? jsonReply(200, _example('lesson_change')['lesson'])
                : null;
          },
        ),
      );
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.words('9:00 am'));
      await _tap(t, find.text('Ask Daniel'));
      expect(find.text('You asked to move this lesson'), findsOneWidget);
      expect(find.textContaining('Could not reach HiCoach'), findsNothing);
    });

    testPhone('a lesson moved since is asked about again, on its new day', (
      t,
    ) async {
      const moved =
          'This lesson was moved to Sun 20 Dec, 9:00 am, so your request '
          "isn't sent yet. Check it and press again.";
      var asked = 0;
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.path != '$_lessonPath/move') return null;
            if (o.method == 'POST') {
              return asked++ == 0
                  ? jsonReply(409, {
                      'error': {'code': 'shown_changed', 'message': moved},
                    })
                  : jsonReply(200, _example('lesson_change'));
            }
            return jsonReply(200, {
              ..._example('move'),
              if (asked > 0) 'shown': '1797728400',
            });
          },
        ),
      );
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.words('Sun 13 Dec, 9:00 am'));
      await _tap(t, _button<FilledButton>('Ask Daniel'));
      expect(find.words(moved), findsOneWidget);

      await _tap(t, _button<FilledButton>('Ask Daniel'));
      expect(
        [for (final p in _posts(app, 'move')) (p.data as Map)['shown']],
        ['1797649200', '1797728400'],
      );
    });

    testPhone('the suggested times come first, and are picked once', (t) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_lessonPath/move'
              ? jsonReply(200, _example('lesson_change'))
              : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      expect(
        t.getTopLeft(find.text('Suggested')).dy,
        lessThan(t.getTopLeft(find.text('Sun 13 Dec')).dy),
      );
      await _tap(t, find.words('Sun 13 Dec, 9:00 am'));
      // It is picked on its own day as well.
      expect(find.text('Chosen'), findsNWidgets(2));
      await _tap(t, _button<FilledButton>('Ask Daniel'));
      expect((_posts(app, 'move').single.data as Map)['times'], [
        '2026-12-13T09:00:00+08:00',
      ]);
    });

    testWidgets('a suggested time keeps "9:00 am" whole on the smallest '
        'phone', (t) async {
      await t.runAsync(loadAppFonts);
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await _openLesson(t, _app());
      await _tap(t, find.text('Move lesson'));
      final time = t.renderObject<RenderParagraph>(
        find.descendant(
          of: find.words('Sun 13 Dec, 9:00 am'),
          matching: find.byType(RichText),
        ),
      );
      expect(time.size.height, lessThan(30), reason: 'one line');
    });

    testPhone('a time the login is busy at says so, and can be picked', (
      t,
    ) async {
      const line =
          'Busy for you: your Google Calendar has something then. '
          'You can still book it.';
      final busy = _example('move')..['busy_line'] = line;
      (((busy['days'] as List).first as Map)['slots'] as List)
              .first['busy_label'] =
          'Busy for you';
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', '$_lessonPath/move') => jsonReply(200, busy),
            ('POST', '$_lessonPath/move') => jsonReply(
              200,
              _example('lesson_change'),
            ),
            _ => null,
          },
        ),
      );
      await _tap(t, find.text('Move lesson'));
      expect(find.text(line), findsOneWidget);
      expect(find.text('Busy for you'), findsOneWidget);
      await _tap(t, find.bySemanticsLabel('Sun 13 Dec, 7:00 am, Busy for you'));
      await _tap(t, _button<FilledButton>('Ask Daniel'));
      expect((_posts(app, 'move').single.data as Map)['times'], [
        '2026-12-13T07:00:00+08:00',
      ]);
    });

    testPhone('"Keep the lesson as it is" asks before a typed note is lost', (
      t,
    ) async {
      final app = await _openLesson(t, _app());
      String path() => app.container.read(routerProvider).state.uri.path;
      await _tap(t, find.text('Move lesson'));
      await t.enterText(find.byType(TextField), 'After school');
      await t.pumpAndSettle();
      await _tap(t, find.text('Keep the lesson as it is'));
      expect(find.text('Leave without saving?'), findsOneWidget);
      await _tap(t, find.text('Keep writing'));
      expect(find.text('After school'), findsOneWidget);
      await _tap(t, find.text('Keep the lesson as it is'));
      await _tap(t, find.text('Leave'));
      expect(path(), Routes.studentLesson(_id));
    });

    testPhone('when one of the times has gone, the others and the note stay', (
      t,
    ) async {
      var gone = false;
      final left = _example('move');
      (left['suggested'] as Map)['slots'] = <Object>[];
      ((left['days'] as List).first as Map)['slots'] = [
        {
          'label': '7:00 am',
          'value': '2026-12-13T07:00:00+08:00',
          'note': null,
        },
      ];
      final app = await _openLesson(
        t,
        _app(
          reply: (o) {
            if (o.path != '$_lessonPath/move') return null;
            if (o.method == 'POST') {
              if (gone) return jsonReply(200, _example('lesson_change'));
              gone = true;
              return errorReply(422, 'slot_not_offered');
            }
            return gone ? jsonReply(200, left) : null;
          },
        ),
      );
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.words('9:00 am'));
      await _tap(t, find.words('8:00 am'));
      await t.enterText(find.byType(TextField), 'After school is best.');
      await _tap(t, _button<FilledButton>('Ask Daniel'));
      expect(find.text('test message for slot_not_offered'), findsOneWidget);
      expect(find.words('9:00 am'), findsNothing);
      expect(find.text('Chosen'), findsOneWidget);
      await _tap(t, _button<FilledButton>('Ask Daniel'));
      expect(_posts(app, 'move').last.data, {
        'times': ['2026-12-16T08:00:00+08:00'],
        'scope': 'this_lesson',
        'shown': '1797649200',
        'note': 'After school is best.',
      });
    });

    testPhone('a time gone meanwhile is said, and the times read again', (
      t,
    ) async {
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_lessonPath/move'
              ? errorReply(422, 'slot_not_offered')
              : null,
        ),
      );
      await _tap(t, find.text('Move lesson'));
      await _tap(t, find.words('9:00 am'));
      await _tap(t, find.text('Ask Daniel'));
      expect(find.text('test message for slot_not_offered'), findsOneWidget);
      expect(app.requestsTo('GET', '$_lessonPath/move'), hasLength(2));
      expect(find.words('Move Sat 19 Dec, 11:00 am'), findsOneWidget);
    });

    testPhone(
      'on a slow re-read after "no longer free", the times stay and the '
      'refusal is in view',
      (t) async {
        var gone = false;
        await _openLesson(
          t,
          _app(
            reply: (o) {
              if (o.path != '$_lessonPath/move') return null;
              if (o.method == 'POST') {
                gone = true;
                return errorReply(422, 'slot_not_offered');
              }
              if (!gone) return null;
              return Future.delayed(
                const Duration(seconds: 1),
                () => jsonReply(200, _example('move')),
              );
            },
          ),
        );
        await _tap(t, find.text('Move lesson'));
        await _tap(t, find.words('9:00 am'));
        await _tap(t, find.text('Ask Daniel'));
        final said = find.text('test message for slot_not_offered');
        expect(said.hitTestable(), findsOneWidget);
        // The times are still there while they are read again.
        expect(find.words('9:00 am'), findsOneWidget);
        expect(find.bySemanticsLabel('Loading'), findsNothing);
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(said.hitTestable(), findsOneWidget);
      },
      height: 844,
    );

    testPhone('waits, then says when it could not load, with a retry', (
      t,
    ) async {
      var up = false;
      final app = await _openLesson(
        t,
        _app(
          reply: (o) => o.path == '$_lessonPath/move' && !up
              ? errorReply(503, 'server_error')
              : null,
        ),
      );
      final gate = Completer<void>();
      app.adapter.hold = gate.future;
      await t.tap(find.text('Move lesson'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('test message for server_error'), findsOneWidget);
      up = true;
      await _tap(t, find.text('Try again'));
      expect(find.text('Sun 13 Dec'), findsOneWidget);
    });
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('the cancel sheet and move screen fit at ${scale}x text', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _openLesson(
        t,
        _app(lesson: _lesson({'coach_request': _request})),
      );
      expect(t.takeException(), isNull);
      await _tap(t, find.text('Cancel lesson'));
      expect(t.takeException(), isNull);
      await _tap(t, find.text('Keep the lesson'));
      app.container.read(routerProvider).push(Routes.studentMove(_id));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      // With large text the band fills the screen; the times are below.
      await t.scrollUntilVisible(
        find.words('9:00 am'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _tap(t, find.words('9:00 am'));
      expect(t.takeException(), isNull);
    });
  }
}
