import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/page_foot.dart';
import 'package:hi_coach/features/student_side/student_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/find_words.dart';

// "My coach didn't show up" (piece A10, 2): the lesson's tile opens the
// report screen, and the lesson's take-back button takes a report back, on
// the API's example answers (docs/api/examples/student_no_show*.json). The
// app says only the API's words.

const _id = '00000000-0000-4000-8000-000000000001';
const _lessonPath = '/api/v1/student/lessons/$_id';
const _noShow = '$_lessonPath/no_show';
const _takeBack = '$_noShow/take_back';
const _lessons = '/api/v1/student/lessons';
const _tile = "My coach didn't show up";
const _notice = "Daniel has your report. You'll be told when Daniel answers.";
const _takenBack = 'Your report is taken back. The lesson goes on as booked.';
const _waitingLine =
    "You reported that Daniel didn't show up. Daniel can answer until "
    "midnight. If Daniel doesn't, the lesson is cancelled and nothing is "
    'charged.';
const _hereNow = 'Daniel is here now';
const _notReportable =
    "You can report that your coach didn't show up once, from 10 minutes into "
    'the lesson until it ends.';
const _notWaiting =
    'That report has already been answered, or it was taken back.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The example lesson, offering "My coach didn't show up" unless [offered]
/// is false.
Map<String, dynamic> _lesson({bool offered = true}) => {
  ..._example('lesson'),
  'report_no_show': offered ? {'label': _tile, 'api_path': _noShow} : null,
};

/// The lesson once reported: the line that says it waits, and the take-back
/// button with [label].
Map<String, dynamic> _reported({String label = _hereNow}) => {
  ..._example('no_show_sent')['lesson'] as Map<String, dynamic>,
  'take_back_no_show': {'label': label, 'api_path': _takeBack},
};

/// Daniel said the lesson went ahead: nothing waits any more.
Map<String, dynamic> get _answered => {
  ..._reported(),
  'lines': ['Daniel says the lesson went ahead, so it is charged in full.'],
  'take_back_no_show': null,
};

ResponseBody _refusal(String code, String message) => jsonReply(409, {
  'error': {'code': code, 'message': message},
});

/// Lisa's phone, signed in. The lesson reads as the last answer left it:
/// reported after a report, back as booked after a take-back. [reply]
/// answers first; the examples the rest.
TestApp _app({
  FutureOr<ResponseBody>? Function(RequestOptions)? reply,
  Map<String, dynamic>? lesson,
}) {
  var current = lesson ?? _lesson();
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
        ('GET', _lessonPath) => jsonReply(200, current),
        ('GET', _noShow) => jsonReply(200, _example('no_show')),
        ('POST', _noShow) => () {
          final answer = _example('no_show_sent');
          current = answer['lesson'] as Map<String, dynamic>;
          return jsonReply(200, answer);
        }(),
        ('POST', _takeBack) => () {
          final answer = _example('no_show_taken_back');
          current = answer['lesson'] as Map<String, dynamic>;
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

/// The lesson's page, then its "My coach didn't show up", as Lisa taps it.
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await _onLesson(t, app);
  await _tap(t, find.text(_tile));
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder get _report => find.widgetWithText(FilledButton, 'Yes, report it');

Finder _takeBackButton(String label) =>
    find.widgetWithText(OutlinedButton, label);

Iterable<RequestOptions> _posts(TestApp app) => app.requestsTo('POST', _noShow);

void _reduceMotion(WidgetTester t) {
  t.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void main() {
  test('the examples parse', () {
    final screen = LessonReportScreen.fromJson(_example('no_show'));
    expect(screen.introLines, hasLength(3));
    final lesson = StudentLesson.fromJson(_example('lesson'));
    expect((lesson.reportNoShow, lesson.takeBackNoShow), (null, null));
    final sent = StudentLesson.changed(_example('no_show_sent'));
    expect((sent.reportNoShow, sent.takeBackNoShow), (null, _hereNow));
    final back = StudentLesson.changed(_example('no_show_taken_back'));
    expect((back.reportNoShow, back.takeBackNoShow), (_tile, null));
  });

  group("The lesson's page", () {
    testPhone('offers nothing about a no-show when the API offers none', (
      t,
    ) async {
      await _onLesson(t, _app(lesson: _lesson(offered: false)));
      expect(find.text('Move lesson'), findsOneWidget);
      expect(find.text(_tile), findsNothing);
      expect(find.text(_hereNow), findsNothing);
    });

    testPhone("offers My coach didn't show up with the lesson's other actions, "
        'opening its screen', (t) async {
      final app = await _onLesson(t, _app());
      expect(
        find.descendant(
          of: find.bySemanticsLabel('Lesson actions'),
          matching: find.text(_tile),
        ),
        findsOneWidget,
      );
      await _tap(t, find.text(_tile));
      expect(_path(app), Routes.studentNoShow(_id));
      expect(app.requestsTo('GET', _noShow), hasLength(1));
    });
  });

  testPhone("shows the server's words, and goes back with its back label", (
    t,
  ) async {
    final app = await _open(t, _app());
    final screen = _example('no_show');
    for (final words in [
      "Daniel didn't show up?",
      'Today, 11:00 am',
      'Daniel Reyes',
      "Chloe's backhand with Daniel",
      'Chloe, 1 h',
      ...(screen['intro_lines'] as List).cast<String>(),
      'Yes, report it',
      'Back to the lesson',
    ]) {
      expect(find.words(words), findsOneWidget, reason: words);
    }
    await _tap(t, find.text('Back to the lesson'));
    expect(_path(app), Routes.studentLesson(_id));
    expect(_posts(app), isEmpty);
  });

  testPhone(
    'reports it, and the lesson shows the notice, how it stands and the '
    'take-back button',
    (t) async {
      final app = await _open(t, _app());
      final told = browserHistory(t);
      await _tap(t, _report);
      expect(told.single.$2, isTrue, reason: "takes the form's place");
      expect(_posts(app).single.data, <String, dynamic>{});
      expect(_path(app), Routes.studentLesson(_id));
      expect(find.text(_notice), findsOneWidget);
      expect(find.text(_waitingLine), findsOneWidget);
      expect(_takeBackButton(_hereNow), findsOneWidget);
      // Reported once: the lesson no longer offers it.
      expect(find.text(_tile), findsNothing);
    },
  );

  testPhone('a double tap reports once', (t) async {
    final app = await _open(t, _app());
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

  group('Taking the report back on the lesson', () {
    for (final label in [_hereNow, 'Daniel did come']) {
      testPhone('"$label" takes it back at once, and the lesson says so', (
        t,
      ) async {
        final app = await _onLesson(t, _app(lesson: _reported(label: label)));
        expect(find.text(_waitingLine), findsOneWidget);
        await _tap(t, _takeBackButton(label));
        expect(app.requestsTo('POST', _takeBack), hasLength(1));
        expect(_path(app), Routes.studentLesson(_id));
        expect(find.text(_takenBack), findsOneWidget);
        expect(find.text(_waitingLine), findsNothing);
        expect(find.text(label), findsNothing);
        // The server offers the report again.
        expect(find.text(_tile), findsOneWidget);
      });
    }

    testPhone('a double tap takes it back once', (t) async {
      final app = await _onLesson(t, _app(lesson: _reported()));
      final gate = Completer<void>();
      app.adapter.hold = gate.future;
      await t.tap(_takeBackButton(_hereNow));
      await t.pump();
      await t.tap(_takeBackButton(_hereNow), warnIfMissed: false);
      await t.pump();
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', _takeBack), hasLength(1));
      expect(find.text(_takenBack), findsOneWidget);
    });

    testPhone(
      'already answered: the sentence is said and the lesson is read again',
      (t) async {
        var refused = false;
        final app = await _onLesson(
          t,
          _app(
            lesson: _reported(),
            reply: (o) {
              if (o.method == 'POST' && o.path == _takeBack) {
                refused = true;
                return _refusal('not_waiting', _notWaiting);
              }
              // Daniel answered meanwhile.
              return refused && o.path == _lessonPath
                  ? jsonReply(200, _answered)
                  : null;
            },
          ),
        );
        await _tap(t, _takeBackButton(_hereNow));
        expect(find.text(_notWaiting), findsOneWidget);
        expect(app.requestsTo('GET', _lessonPath), hasLength(2));
        expect(
          find.text(
            'Daniel says the lesson went ahead, so it is charged in full.',
          ),
          findsOneWidget,
        );
        expect(find.text(_hereNow), findsNothing);
      },
    );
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
            if (o.method == 'POST' && o.path == _noShow) {
              refused = true;
              return _refusal('not_reportable', _notReportable);
            }
            // The first report went through: the lesson says so.
            return refused && o.path == _lessonPath
                ? jsonReply(200, _reported())
                : null;
          },
        ),
      );
      await _tap(t, _report);
      expect(_path(app), Routes.studentLesson(_id));
      expect(find.text(_notReportable), findsOneWidget);
      expect(find.text("Daniel didn't show up?"), findsNothing);
      expect(find.text(_waitingLine), findsOneWidget);
      expect(_takeBackButton(_hereNow), findsOneWidget);
      expect(find.text(_tile), findsNothing);
    },
  );

  testPhone(
    'opening it when a no-show can no longer be reported says so, with the '
    'way back',
    (t) async {
      var refused = false;
      final app = await _onLesson(
        t,
        _app(
          reply: (o) {
            if (o.path == _noShow) {
              refused = true;
              return _refusal('not_reportable', _notReportable);
            }
            // Already reported from the other parent's phone.
            return refused && o.path == _lessonPath
                ? jsonReply(200, _reported())
                : null;
          },
        ),
      );
      int homeReads() => app.requestsTo('GET', '/api/v1/student/home').length;
      final before = homeReads();
      await _tap(t, find.text(_tile));
      expect(find.text(_notReportable), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(_report, findsNothing);
      await _tap(t, find.text('Back to the lesson'));
      expect(_path(app), Routes.studentLesson(_id));
      expect(find.text(_waitingLine), findsOneWidget);
      expect(find.text(_tile), findsNothing);
      // Home, under it, no longer has the lesson as it was either.
      await _tap(t, find.byTooltip('Back'));
      expect(homeReads(), greaterThan(before));
    },
  );

  testPhone('any other failure is said above the button, which sends again', (
    t,
  ) async {
    var down = true;
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == _noShow && down
            ? errorReply(500, 'oops')
            : null,
      ),
    );
    await _tap(t, _report);
    expect(find.text('test message for oops'), findsOneWidget);
    expect(_path(app), Routes.studentNoShow(_id));
    down = false;
    await _tap(t, _report);
    expect(_posts(app), hasLength(2));
    expect(find.text(_notice), findsOneWidget);
  });

  testPhone('waits, then says when it could not load, with a retry', (t) async {
    var up = false;
    final app = _app(
      reply: (o) => o.method == 'GET' && o.path == _noShow && !up
          ? errorReply(500, 'oops')
          : null,
    );
    await _onLesson(t, app);
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(find.text(_tile));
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
    expect(find.text("Daniel didn't show up?"), findsOneWidget);
  });

  for (final method in ['GET', 'POST']) {
    testPhone('a lesson gone ($method) says so and goes to Lessons', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == method && o.path == _noShow
              ? errorReply(404, 'not_found')
              : null,
        ),
      );
      if (method == 'POST') await _tap(t, _report);
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(_path(app), Routes.studentLessons);
    });
  }

  testPhone('signed out meanwhile, it goes to Sign in without a failure', (
    t,
  ) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'GET' && o.path == _noShow
            ? errorReply(401, 'unauthorized')
            : null,
      ),
    );
    expect(find.text('test message for unauthorized'), findsNothing);
    expect(_path(app), Routes.signIn);
  });

  testPhone('a screen reader hears the tile, the question, the buttons and '
      'the take-back', (t) async {
    final semantics = t.ensureSemantics();
    SemanticsNode node(String label) =>
        find.semantics.byLabel(label).evaluate().single;
    await _onLesson(t, _app());
    expect(node(_tile).flagsCollection.isButton, isTrue);
    await _tap(t, find.text(_tile));
    // The band is read as one heading, the question first, as on the other
    // student screens.
    expect(
      t
          .getSemantics(find.text("Daniel didn't show up?"))
          .flagsCollection
          .isHeader,
      isTrue,
    );
    expect(node('Yes, report it').flagsCollection.isButton, isTrue);
    expect(node('Yes, report it').flagsCollection.isEnabled, Tristate.isTrue);
    expect(node('Back to the lesson').flagsCollection.isButton, isTrue);
    await _tap(t, _report);
    // The notice is read out as it appears.
    expect(
      t.getSemantics(find.text(_notice)).flagsCollection.isLiveRegion,
      isTrue,
    );
    expect(node(_hereNow).flagsCollection.isButton, isTrue);
    expect(node(_hereNow).flagsCollection.isEnabled, Tristate.isTrue);
    semantics.dispose();
  });

  group('With reduce motion', () {
    testPhone(
      'a refusal shows above the button at once, with nothing to scroll',
      size: const Size(390, 844),
      (t) async {
        _reduceMotion(t);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await _open(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == _noShow
                ? errorReply(500, 'oops')
                : null,
          ),
        );
        await t.tap(_report);
        final said = find.text('test message for oops');
        // The frame the answer lands in, and no later.
        for (var i = 0; i < 20 && said.evaluate().isEmpty; i++) {
          await t.pump(const Duration(milliseconds: 1));
        }
        expect(said.hitTestable(), findsOne);
        expect(_report.hitTestable(), findsOne);
        expect(t.takeException(), isNull);
      },
    );

    testPhone('reporting lands back on the lesson with its notice', (t) async {
      _reduceMotion(t);
      await _open(t, _app());
      await _tap(t, _report);
      expect(find.text(_notice).hitTestable(), findsOne);
      expect(_takeBackButton(_hereNow).hitTestable(), findsOne);
    });
  });

  group('At 200% text on a phone, nothing is cut off', () {
    void bigText(WidgetTester t) {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }

    testPhone('the screen', size: const Size(390, 844), (t) async {
      bigText(t);
      final app = await _open(t, _app());
      expect(t.takeException(), isNull);
      final last = find.text(
        (_example('no_show')['intro_lines'] as List).last as String,
      );
      await t.scrollUntilVisible(
        last,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(last.hitTestable(), findsOne);
      expect(_report.hitTestable(), findsOne);
      expect(find.text('Back to the lesson').hitTestable(), findsOne);
      await _tap(t, _report);
      expect(t.takeException(), isNull);
      expect(_posts(app), hasLength(1));
      expect(find.text(_notice), findsOneWidget);
    });

    for (final size in const [Size(390, 844), Size(320, 640)]) {
      testPhone(
        'a long refusal above the button leaves room to read the screen, '
        '${size.width.toInt()}x${size.height.toInt()}',
        size: size,
        (t) async {
          bigText(t);
          const long =
              "Daniel can't take lessons right now, so nothing was reported. "
              'Message Daniel, or try again in a few minutes from the lesson. '
              "Daniel can't take lessons right now, so nothing was reported. "
              'Message Daniel, or try again in a few minutes from the lesson.';
          await _open(
            t,
            _app(
              reply: (o) => o.method == 'POST' && o.path == _noShow
                  ? _refusal('coach_off', long)
                  : null,
            ),
          );
          await _tap(t, _report);
          expect(t.takeException(), isNull);
          // Brought into view as it comes, and whole.
          final refusal = find.text(long);
          expect(refusal, findsOneWidget);
          expect(t.getRect(refusal).top, lessThan(size.height));
          expect(t.getRect(refusal).bottom, greaterThan(0));
          // The screen keeps at least half of the room to scroll in: the bar
          // is at its end instead when it would take more.
          expect(
            t.getSize(find.byType(Scrollable).first).height,
            greaterThanOrEqualTo(t.getSize(find.byType(HcPageFoot)).height / 2),
          );
          await t.ensureVisible(_report);
          await t.pumpAndSettle();
          expect(_report.hitTestable(), findsOne);
          final last = find.text(
            (_example('no_show')['intro_lines'] as List).last as String,
          );
          // Scrolled to, the last line ends in view (at 320 wide it is taller
          // than the space, so it is read by scrolling).
          await Scrollable.ensureVisible(t.element(last), alignment: 1);
          await t.pumpAndSettle();
          final body = t.getRect(find.byType(Scrollable).first);
          expect(t.getRect(last).bottom, lessThanOrEqualTo(body.bottom));
          expect(t.getRect(last).bottom, greaterThan(body.top));
        },
      );
    }

    testPhone("the lesson's tile and take-back", size: const Size(390, 844), (
      t,
    ) async {
      bigText(t);
      final app = await _onLesson(t, _app());
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.text(_tile),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // Built a little before it is on the screen; scrolled to, it can be
      // pressed.
      await t.ensureVisible(find.text(_tile));
      await t.pumpAndSettle();
      expect(find.text(_tile).hitTestable(), findsOne);
      await _tap(t, find.text(_tile));
      await _tap(t, _report);
      expect(t.takeException(), isNull);
      await _tap(t, _takeBackButton(_hereNow));
      expect(t.takeException(), isNull);
      expect(app.requestsTo('POST', _takeBack), hasLength(1));
      expect(find.text(_takenBack), findsOneWidget);
    });
  });
}
