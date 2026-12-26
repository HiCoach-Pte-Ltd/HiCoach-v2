import 'dart:async';
import 'dart:ui' show CheckedState, Tristate;

import 'package:dio/dio.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/format/sg_format.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/student_side/student_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/find_words.dart';

// Reporting weather on a lesson (piece A10, 1), opened from the lesson's
// "Report weather", on the API's example answers (docs/api/examples/
// student_weather*.json). The app says only the API's words.

const _id = '00000000-0000-4000-8000-000000000001';
const _lessonPath = '/api/v1/student/lessons/$_id';
const _weather = '$_lessonPath/weather';
const _lessons = '/api/v1/student/lessons';
const _notice =
    "Daniel has your weather report. You'll be told when Daniel answers.";
const _reportedLine =
    'You reported that weather stopped play at 11:20 am. Daniel can agree or '
    "say no until 1:00 pm. If Daniel doesn't answer by then, the report is "
    'accepted.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The example lesson, offering "Report weather" unless [offered] is false.
Map<String, dynamic> _lesson({bool offered = true}) => {
  ..._example('lesson'),
  'report_weather': offered
      ? {'label': 'Report weather', 'api_path': _weather}
      : null,
};

/// The example screen (during the lesson) with [changes].
Map<String, dynamic> _screen([Map<String, dynamic> changes = const {}]) => {
  ..._example('weather'),
  ...changes,
};

/// Before the lesson starts: a cancellation is asked for, with no times.
final _beforeStart = _screen({
  'title': 'Ask Daniel to cancel for the weather?',
  'before_start': true,
  'intro_lines': [
    'The lesson is still charged, and the whole 1 h comes back as credit to '
        'book with Daniel again.',
    "Daniel can agree or say no until 12:00 pm. If Daniel doesn't answer by "
        'then, your report is accepted.',
  ],
  'choices': <Object?>[],
  'button': 'Ask to cancel',
});

/// A lesson far enough in for its times to fill more than a phone's screen.
final _longScreen = _screen({
  'choices': [
    for (var i = 0; i < 24; i++)
      {
        'value': 'stop-$i',
        'label': '${11 + i ~/ 12}:${(i % 12 * 5).toString().padLeft(2, '0')}',
      },
  ],
});

/// Lisa's phone, signed in. Once reported, the lesson reads as the answer's.
/// [reply] answers first; the examples the rest.
TestApp _app({
  FutureOr<ResponseBody>? Function(RequestOptions)? reply,
  Map<String, dynamic>? lesson,
  Map<String, dynamic>? screen,
  Map<String, dynamic>? sent,
}) {
  final answer = sent ?? _example('weather_sent');
  var reported = false;
  return TestApp(
    token: 'tok',
    reply: (o) {
      final first = reply?.call(o);
      if (first != null) return first;
      return switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
        ('GET', _lessons) => jsonReply(200, _example('lessons')),
        ('GET', _lessonPath) => jsonReply(
          200,
          reported ? answer['lesson'] : lesson ?? _lesson(),
        ),
        ('GET', _weather) => jsonReply(200, screen ?? _screen()),
        ('POST', _weather) => () {
          reported = true;
          return jsonReply(200, answer);
        }(),
        _ => errorReply(404, 'not_found'),
      };
    },
  );
}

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

/// The lesson's page over Home, as when its card is tapped.
Future<TestApp> _onLesson(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.studentLesson(_id));
  await t.pumpAndSettle();
  return app;
}

/// The lesson's page, then its "Report weather", as Lisa taps it.
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await _onLesson(t, app);
  await _tap(t, find.text('Report weather'));
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder _button(String label) => find.widgetWithText(FilledButton, label);

Finder get _report => _button('Report weather');

Iterable<RequestOptions> _posts(TestApp app) =>
    app.requestsTo('POST', _weather);

/// Pumps frame by frame until [f] shows, at most 20 frames.
Future<void> _pumpUntil(WidgetTester t, Finder f) async {
  for (var i = 0; i < 20 && f.evaluate().isEmpty; i++) {
    await t.pump(const Duration(milliseconds: 1));
  }
}

void main() {
  test('the examples parse', () {
    final screen = WeatherScreen.fromJson(_example('weather'));
    expect(screen.choices, hasLength(6));
    expect(screen.beforeStart, isFalse);
    expect(StudentLesson.fromJson(_example('lesson')).reportWeather, isNull);
    final sent = StudentLesson.changed(_example('weather_sent'));
    expect(sent.notice, _notice);
    expect(sent.reportWeather, isNull);
  });

  group("The lesson's page", () {
    testPhone('offers nothing about weather when the API offers none', (
      t,
    ) async {
      await _onLesson(t, _app(lesson: _lesson(offered: false)));
      expect(find.text('Move lesson'), findsOneWidget);
      expect(find.text('Report weather'), findsNothing);
    });

    testPhone(
      "offers Report weather with the lesson's other actions, opening its "
      'screen',
      (t) async {
        final app = await _onLesson(t, _app());
        expect(
          find.descendant(
            of: find.bySemanticsLabel('Lesson actions'),
            matching: find.text('Report weather'),
          ),
          findsOneWidget,
        );
        await _tap(t, find.text('Report weather'));
        expect(_path(app), Routes.studentWeather(_id));
        expect(app.requestsTo('GET', _weather), hasLength(1));
      },
    );
  });

  testPhone("shows the server's words, and goes back with its back label", (
    t,
  ) async {
    final app = await _open(t, _app());
    final screen = _example('weather');
    for (final words in [
      'When did weather stop play?',
      'Today, 11:00 am',
      'Daniel Reyes',
      "Chloe's backhand with Daniel",
      'Chloe, 1 h',
      ...(screen['intro_lines'] as List).cast<String>(),
      for (final c in screen['choices'] as List) c['label'] as String,
      'Report weather',
      'Back to the lesson',
    ]) {
      expect(find.words(words), findsOneWidget, reason: words);
    }
    await _tap(t, find.text('Back to the lesson'));
    expect(_path(app), Routes.studentLesson(_id));
    expect(_posts(app), isEmpty);
  });

  testPhone(
    'during the lesson: picks a time, reports it, and the lesson shows how it '
    'stands',
    (t) async {
      final app = await _open(t, _app());
      // Nothing picked at first, so nothing to send.
      expect(t.widget<FilledButton>(_report).onPressed, isNull);
      await _tap(t, find.words('11:00 am · 1 h back'));
      // Picking another replaces it.
      await _tap(t, find.words('11:20 am · 30 min back'));
      final told = browserHistory(t);
      await _tap(t, _report);
      expect(_posts(app).single.data, {
        'stopped_at': '2026-12-12T11:20:00+08:00',
      });
      expect(told.single.$2, isTrue, reason: "takes the form's place");
      expect(_path(app), Routes.studentLesson(_id));
      expect(find.text(_notice), findsOneWidget);
      expect(find.words(_reportedLine), findsOneWidget);
      // Reported once: the lesson no longer offers it.
      expect(find.text('Report weather'), findsNothing);
    },
  );

  testPhone('before the start: no times, and the report sends nothing more', (
    t,
  ) async {
    const asked =
        'You asked Daniel to cancel for the weather. Daniel can agree or say '
        "no until 12:00 pm. If Daniel doesn't answer by then, the lesson is "
        'cancelled for the weather.';
    final sent = _example('weather_sent');
    final app = await _open(
      t,
      _app(
        screen: _beforeStart,
        sent: {
          ...sent,
          'lesson': {
            ...sent['lesson'] as Map<String, dynamic>,
            'lines': [asked],
          },
        },
      ),
    );
    expect(find.text('Ask Daniel to cancel for the weather?'), findsOneWidget);
    for (final line in (_beforeStart['intro_lines'] as List).cast<String>()) {
      expect(find.words(line), findsOneWidget);
    }
    final ask = _button('Ask to cancel');
    expect(t.widget<FilledButton>(ask).onPressed, isNotNull);
    await _tap(t, ask);
    expect(_posts(app).single.data, <String, dynamic>{});
    expect(_path(app), Routes.studentLesson(_id));
    expect(find.text(_notice), findsOneWidget);
    expect(find.words(asked), findsOneWidget);
  });

  testPhone('a double tap reports once', (t) async {
    final app = await _open(t, _app());
    await _tap(t, find.words('11:20 am · 30 min back'));
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(_report);
    await t.pump();
    await t.tap(_report, warnIfMissed: false);
    await t.pump();
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(_posts(app), hasLength(1));
    expect(find.text(_notice), findsOneWidget);
  });

  testPhone('a time not offered is said, and the times are read again', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == _weather
            ? errorReply(422, 'invalid_time')
            : null,
      ),
    );
    await _tap(t, find.words('11:20 am · 30 min back'));
    await _tap(t, _report);
    expect(find.text('test message for invalid_time'), findsOneWidget);
    expect(_path(app), Routes.studentWeather(_id));
    expect(app.requestsTo('GET', _weather), hasLength(2));
    // The times stay, with the one picked, and it can be sent again.
    expect(
      find.semantics
          .byLabel(SgFormat.wholeTimes('11:20 am · 30 min back'))
          .evaluate()
          .single
          .flagsCollection
          .isChecked,
      CheckedState.isTrue,
    );
    expect(t.widget<FilledButton>(_report).onPressed, isNotNull);
    await _tap(t, _report);
    expect(_posts(app), hasLength(2));
    semantics.dispose();
  });

  testPhone('a picked time that is no longer offered is not sent again', (
    t,
  ) async {
    var refused = false;
    final app = await _open(
      t,
      _app(
        reply: (o) {
          if (o.path != _weather) return null;
          if (o.method == 'POST') {
            refused = true;
            return errorReply(422, 'invalid_time');
          }
          return refused ? jsonReply(200, _longScreen) : null;
        },
      ),
    );
    await _tap(t, find.words('11:20 am · 30 min back'));
    await _tap(t, _report);
    expect(find.words('11:20 am · 30 min back'), findsNothing);
    await _tap(t, _report);
    expect(_posts(app), hasLength(1));
  });

  testPhone(
    'a report refused as no longer possible (a retry after a lost answer) '
    'simply shows the lesson as it now stands, with the sentence to read',
    (t) async {
      var refused = false;
      final app = await _open(
        t,
        _app(
          reply: (o) {
            if (o.method == 'POST' && o.path == _weather) {
              refused = true;
              return errorReply(409, 'not_reportable');
            }
            // The first report went through: the lesson says so.
            return refused && o.path == _lessonPath
                ? jsonReply(200, _example('weather_sent')['lesson'])
                : null;
          },
        ),
      );
      await _tap(t, find.words('11:20 am · 30 min back'));
      await _tap(t, _report);
      expect(_path(app), Routes.studentLesson(_id));
      expect(find.text('test message for not_reportable'), findsOneWidget);
      expect(find.words('11:20 am · 30 min back'), findsNothing);
      expect(find.words(_reportedLine), findsOneWidget);
      expect(find.text('Report weather'), findsNothing);
    },
  );

  testPhone(
    'opening it when weather can no longer be reported says so, with the way '
    'back',
    (t) async {
      var refused = false;
      final app = await _open(
        t,
        _app(
          reply: (o) {
            if (o.path == _weather) {
              refused = true;
              return errorReply(409, 'not_reportable');
            }
            // Already reported from the other parent's phone.
            return refused && o.path == _lessonPath
                ? jsonReply(200, _example('weather_sent')['lesson'])
                : null;
          },
        ),
      );
      expect(find.text('test message for not_reportable'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await _tap(t, find.text('Back to the lesson'));
      expect(_path(app), Routes.studentLesson(_id));
      expect(find.words(_reportedLine), findsOneWidget);
      expect(find.text('Report weather'), findsNothing);
    },
  );

  testPhone('waits, then says when it could not load, with a retry', (t) async {
    var up = false;
    final app = _app(
      reply: (o) => o.method == 'GET' && o.path == _weather && !up
          ? errorReply(500, 'oops')
          : null,
    );
    await _onLesson(t, app);
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(find.text('Report weather'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('test message for oops'), findsOneWidget);
    expect(_report, findsNothing);
    up = true;
    await _tap(t, find.text('Try again'));
    expect(find.text('When did weather stop play?'), findsOneWidget);
  });

  for (final method in ['GET', 'POST']) {
    testPhone('a lesson gone ($method) says so and goes to Lessons', (t) async {
      final told = browserHistory(t);
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == method && o.path == _weather
              ? errorReply(404, 'not_found')
              : null,
        ),
      );
      if (method == 'POST') {
        await _tap(t, find.words('11:20 am · 30 min back'));
        await _tap(t, _report);
      }
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(_path(app), Routes.studentLessons);
      expect(told.last, (Routes.studentLessons, true));
    });
  }

  testPhone('signed out meanwhile, it goes to Sign in without a failure', (
    t,
  ) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'GET' && o.path == _weather
            ? errorReply(401, 'unauthorized')
            : null,
      ),
    );
    expect(find.text('test message for unauthorized'), findsNothing);
    expect(_path(app), Routes.signIn);
  });

  testPhone('a screen reader hears each time, whether it is picked, and the '
      'button', (t) async {
    final semantics = t.ensureSemantics();
    await _open(t, _app());
    SemanticsNode node(String label) =>
        find.semantics.byLabel(SgFormat.wholeTimes(label)).evaluate().single;
    const time = '11:20 am · 30 min back';
    expect(node(time).flagsCollection.isButton, isTrue);
    expect(node(time).flagsCollection.isInMutuallyExclusiveGroup, isTrue);
    expect(node(time).flagsCollection.isChecked, CheckedState.isFalse);
    expect(node('Report weather').flagsCollection.isButton, isTrue);
    expect(node('Report weather').flagsCollection.isEnabled, Tristate.isFalse);
    await _tap(t, find.words(time));
    expect(node(time).flagsCollection.isChecked, CheckedState.isTrue);
    expect(
      node('11:00 am · 1 h back').flagsCollection.isChecked,
      CheckedState.isFalse,
    );
    expect(node('Report weather').flagsCollection.isEnabled, Tristate.isTrue);
    semantics.dispose();
  });

  group('A refusal under a long list of times is brought into view', () {
    for (final still in [true, false]) {
      testPhone(
        still ? 'at once with reduce motion' : 'with a short scroll otherwise',
        size: const Size(390, 844),
        (t) async {
          if (still) {
            t.platformDispatcher.accessibilityFeaturesTestValue =
                const FakeAccessibilityFeatures(disableAnimations: true);
            addTearDown(
              t.platformDispatcher.clearAccessibilityFeaturesTestValue,
            );
          }
          await _open(
            t,
            _app(
              screen: _longScreen,
              reply: (o) => o.method == 'POST' && o.path == _weather
                  ? errorReply(422, 'invalid_time')
                  : null,
            ),
          );
          await _tap(t, find.text('11:00'));
          await t.tap(_report);
          final said = find.text('test message for invalid_time');
          await _pumpUntil(t, said);
          await t.pump(const Duration(milliseconds: 1));
          await t.pump(const Duration(milliseconds: 1));
          expect(said.hitTestable(), still ? findsOneWidget : findsNothing);
          await t.pumpAndSettle();
          expect(said.hitTestable(), findsOneWidget);
        },
      );
    }
  });

  testPhone('fits a phone at 200% text', size: const Size(390, 844), (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _open(t, _app());
    expect(t.takeException(), isNull);
    final last = find.words('11:25 am · 30 min back');
    await t.scrollUntilVisible(
      last,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _tap(t, last);
    expect(t.takeException(), isNull);
    expect(_report.hitTestable(), findsOneWidget);
    await _tap(t, _report);
    expect(_posts(app), hasLength(1));
    expect(find.text(_notice), findsOneWidget);
  });
}
