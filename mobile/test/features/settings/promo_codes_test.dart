import 'dart:async';
import 'dart:ui' show CheckedState, Tristate;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/api/api_error.dart' show unreadableAnswer;
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:hi_coach/features/packages/package_form_screen.dart'
    show packageLiveDelay;
import 'package:hi_coach/features/settings/promo_codes.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../lesson/lesson_support.dart' show deepCopy;
import 'settings_screen_test.dart' show settingsWith;

// The coach's Promo codes screen and its "New code" form (slice 11, piece
// 12), on the API's example answer (docs/api/examples/coach_promo_codes.json).
// Every word is the API's; the app sends what was typed and works out nothing.

const _path = '/api/v1/coach/promo_codes';
const _summer = '0b9d6f0e-6d0a-4f0c-9d3e-2f6a1c5b7e10';
const _receive =
    r'With this code a 1-hour lesson at S$80 costs your student S$40. '
    r"You receive S$37.56 after HiCoach's S$2.44 fee (3.6% + S$1).";
const _stopLine =
    'Nobody can type it from then on. It stays on lessons and packages '
    'already booked with it.';
const _taken = 'That word is already a code. Pick another.';

Map<String, dynamic> _example() =>
    deepCopy(readExample('coach_promo_codes')) as Map<String, dynamic>;

Map<String, dynamic> get _code =>
    (_example()['codes'] as List).single as Map<String, dynamic>;

/// The example with [codes] in place of its one code.
Map<String, dynamic> _with(List<Map<String, dynamic>> codes) => {
  ..._example(),
  'codes': codes,
};

/// The example's code once it is stopped, as the API says it.
Map<String, dynamic> get _stopped => {
  ..._code,
  'state': 'stopped',
  'state_line': 'Stopped on Tue 22 Dec',
  'can_stop': false,
};

ResponseBody _refused(int status, String code, String message) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message},
    });

/// A signed-in coach on Tue 22 Dec 2026, 10:00 am Singapore time: the example
/// answers, and any of [replies] (by method and path) answers instead.
TestApp _app({
  Map<(String, String), FutureOr<ResponseBody> Function(RequestOptions)>
      replies =
      const {},
}) => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 22, 2),
  reply: (o) {
    final own = replies[(o.method, o.path)];
    if (own != null) return own(o);
    return switch ((o.method, o.path)) {
      ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson()}),
      ('GET', '/api/v1/coach/home') => jsonReply(
        200,
        readExample('coach_home'),
      ),
      ('GET', '/api/v1/coach/requests') => jsonReply(200, {
        'requests': <Object?>[],
      }),
      ('GET', '/api/v1/coach/settings') => jsonReply(200, settingsWith()),
      ('GET', _path) => jsonReply(200, _example()),
      ('GET', '$_path/preview') => jsonReply(200, {
        'discount_line': '50% off',
        'receive_line': _receive,
      }),
      ('POST', _path) => jsonReply(201, _example()),
      ('DELETE', '$_path/$_summer') => jsonReply(200, _with([_stopped])),
      _ => errorReply(404, 'not_found'),
    };
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

String _at(TestApp app) =>
    app.container.read(routerProvider).state.uri.toString();

Future<void> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.settingsPromoCodes);
  await t.pumpAndSettle();
}

/// Opens the "New code" form from the list's button.
Future<void> _openForm(WidgetTester t, TestApp app) async {
  await _open(t, app);
  await t.tap(find.byKey(const ValueKey('promo-add')));
  await t.pumpAndSettle();
}

Finder _box(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

Future<void> _tapKey(WidgetTester t, String key) async {
  final target = find.byKey(ValueKey(key));
  await t.ensureVisible(target);
  await t.tap(target);
  await t.pumpAndSettle();
}

/// Scrolls the page's list down until [target] is built and in view.
Future<void> _scrollTo(WidgetTester t, Finder target) async {
  await t.scrollUntilVisible(
    target,
    200,
    // The page's own list, not a text box's.
    scrollable: find
        .descendant(
          of: find.byType(CustomScrollView).last,
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await t.pumpAndSettle();
}

Finder get _stop => find.byKey(const ValueKey('promo-stop-$_summer'));
Finder get _save => find.byKey(const ValueKey('promo-save'));
Finder _inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

Iterable<RequestOptions> _previews(TestApp app) =>
    app.requestsTo('GET', '$_path/preview');

void main() {
  test('the example parses, and a form with nothing to choose does not', () {
    final all = PromoCodes.fromJson(_example());
    final code = all.codes.single;
    expect([code.code, code.running, code.canStop], ['SUMMER10', true, true]);
    expect(code.receiveLine, _receive);
    expect(all.form.kinds.map((k) => k.value), ['percent', 'amount']);
    expect(all.form.covers.map((c) => c.packages), [false, true]);
    expect(all.form.weekly.map((w) => w.value), ['first', 'every', 'weeks']);
    expect(all.form.mostWeeks, 52);

    final stopped = PromoCodes.fromJson(
      _with([
        {..._stopped, 'receive_line': null},
      ]),
    ).codes.single;
    expect([stopped.running, stopped.canStop], [false, false]);
    expect(stopped.receiveLine, isNull);

    expect(
      () => PromoCodes.fromJson({
        ..._example(),
        'form': {
          ..._example()['form'] as Map<String, dynamic>,
          'kinds': <Object?>[],
        },
      }),
      throwsFormatException,
    );
    expect(
      () => PromoCodes.fromJson(_example()..remove('stop')),
      throwsFormatException,
    );
  });

  group('the Promo codes screen', () {
    testPhone('shows each code in the server\'s words, with Stop code and '
        'the button for a new one', (t) async {
      await _open(t, _app());
      expect(find.text('Promo codes'), findsOneWidget);
      expect(
        find.textContaining('The discount comes out of what you earn'),
        findsOneWidget,
      );
      for (final line in [
        'SUMMER10',
        '50% off',
        'Can be typed until Sun 31 Jan',
        'Lessons and packages',
        'On a weekly lesson: the first lesson only',
        'New students only',
        'Used 0 of 10 times',
        _receive,
      ]) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
      expect(find.widgetWithText(OutlinedButton, 'Stop code'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'New code'), findsOneWidget);
    });

    testPhone('shows loading, then the list', (t) async {
      final answer = Completer<ResponseBody>();
      final app = _app(replies: {('GET', _path): (_) => answer.future});
      await app.pump(t);
      app.container.read(routerProvider).push(Routes.settingsPromoCodes);
      await t.pump();
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      answer.complete(jsonReply(200, _example()));
      await t.pumpAndSettle();
      expect(find.text('SUMMER10'), findsOneWidget);
    });

    testPhone('with none, the server\'s empty line and the button for a new '
        'one', (t) async {
      await _open(
        t,
        _app(replies: {('GET', _path): (_) => jsonReply(200, _with([]))}),
      );
      expect(
        find.widgetWithText(HcEmptyStateCard, 'No codes yet'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'New code'), findsOneWidget);
      expect(find.text('Stop code'), findsNothing);
    });

    testPhone('a failed load says so, and Try again reads it again, with the '
        'spinner back while it does', (t) async {
      final again = Completer<ResponseBody>();
      var reads = 0;
      final app = _app(
        replies: {
          ('GET', _path): (_) =>
              ++reads == 1 ? errorReply(500, 'server_error') : again.future,
        },
      );
      await _open(t, app);
      expect(find.text('SUMMER10'), findsNothing);
      // Nothing to add to a list that didn't load.
      expect(find.byKey(const ValueKey('promo-add')), findsNothing);
      await t.tap(find.text('Try again'));
      await t.pump();
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      again.complete(jsonReply(200, _example()));
      await t.pumpAndSettle();
      expect(find.text('SUMMER10'), findsOneWidget);
      expect(app.requestsTo('GET', _path), hasLength(2));
    });

    testPhone('Stop code asks first in the server\'s words; "Keep it" stops '
        'nothing', (t) async {
      final app = _app();
      await _open(t, app);
      await t.tap(_stop);
      await t.pumpAndSettle();
      expect(_inDialog('SUMMER10'), findsOneWidget);
      expect(_inDialog(_stopLine), findsOneWidget);
      await t.tap(_inDialog('Keep it'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(app.requestsTo('DELETE', '$_path/$_summer'), isEmpty);
      expect(find.text('Can be typed until Sun 31 Jan'), findsOneWidget);
    });

    testPhone('after the question the code is stopped, and reads as stopped '
        'with no Stop code', (t) async {
      final app = _app();
      await _open(t, app);
      await t.tap(_stop);
      await t.pumpAndSettle();
      await t.tap(_inDialog('Stop code'));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', '$_path/$_summer'), hasLength(1));
      expect(find.text('Stopped on Tue 22 Dec'), findsOneWidget);
      expect(find.text('Can be typed until Sun 31 Jan'), findsNothing);
      expect(find.text('SUMMER10'), findsOneWidget);
      expect(_stop, findsNothing);
      // The list came with the answer: it was not read a second time.
      expect(app.requestsTo('GET', _path), hasLength(1));
    });

    testPhone('a stop the server refuses says its sentence, and the code '
        'stays', (t) async {
      final app = _app(
        replies: {
          ('DELETE', '$_path/$_summer'): (_) =>
              _refused(404, 'not_found', "That isn't one of your codes."),
        },
      );
      await _open(t, app);
      await t.tap(_stop);
      await t.pumpAndSettle();
      await t.tap(_inDialog('Stop code'));
      await t.pumpAndSettle();
      expect(find.text("That isn't one of your codes."), findsOneWidget);
      expect(find.text('Can be typed until Sun 31 Jan'), findsOneWidget);
      expect(t.widget<OutlinedButton>(_stop).onPressed, isNotNull);
      // It may have ended or been stopped on another phone.
      expect(app.requestsTo('GET', _path), hasLength(2));
    });

    testPhone('a stopped code and an ended one have no Stop code beside a '
        'running one that has', (t) async {
      await _open(
        t,
        _app(
          replies: {
            ('GET', _path): (_) => jsonReply(
              200,
              _with([
                {
                  ..._code,
                  'id': 'c1',
                  'code': 'SPRING',
                  'state_line': 'Running',
                },
                {..._stopped, 'id': 'c2', 'code': 'WINTER'},
                {
                  ..._stopped,
                  'id': 'c3',
                  'code': 'AUTUMN',
                  'state': 'ended',
                  'state_line': 'Ended on Mon 21 Dec',
                },
              ]),
            ),
          },
        ),
      );
      expect(find.text('Running'), findsOneWidget);
      expect(find.text('Stopped on Tue 22 Dec'), findsOneWidget);
      expect(find.text('Ended on Mon 21 Dec'), findsOneWidget);
      expect(find.byKey(const ValueKey('promo-stop-c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('promo-stop-c2')), findsNothing);
      expect(find.byKey(const ValueKey('promo-stop-c3')), findsNothing);
    });
  });

  group('the New code form', () {
    testPhone('has the server\'s labels and choices', (t) async {
      final app = _app();
      await _openForm(t, app);
      expect(_at(app), Routes.settingsPromoCodeNew);
      for (final words in [
        'Code',
        '4 to 20 letters and digits. Students can type it in any case.',
        'Discount',
        'A percentage off',
        'An amount off',
        'Percentage',
        'Works on',
        'Lessons only',
        'Lessons and packages',
        'On a weekly lesson',
        'The first lesson only',
        'Every lesson',
        'A set number of weeks',
        'New students only',
        "For people who aren't on your Students list yet.",
        'Most uses in total (optional)',
        'Last day it can be typed (optional)',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(find.widgetWithText(FilledButton, 'Save code'), findsOneWidget);
      // The weeks box waits for "A set number of weeks".
      expect(find.byKey(const ValueKey('promo-weeks')), findsNothing);
    });

    testPhone('a percentage code is sent as typed, and the list shows what '
        'the server answers', (t) async {
      final app = _app(
        replies: {('GET', _path): (_) => jsonReply(200, _with([]))},
      );
      await _openForm(t, app);
      await t.enterText(_box('promo-code'), 'summer 10');
      // Capitals as typed.
      expect(find.text('SUMMER 10'), findsOneWidget);
      await t.enterText(_box('promo-value'), '50');
      await _tapKey(t, 'promo-packages-true');
      await _tapKey(t, 'promo-new-students');
      await t.enterText(_box('promo-max-uses'), '10');
      await t.pumpAndSettle(packageLiveDelay);
      await t.tap(_save);
      await t.pumpAndSettle();

      expect(app.requestsTo('POST', _path).single.data, {
        'code': 'SUMMER 10',
        'percent_off': 50,
        'packages': true,
        'weekly': 'first',
        'new_students_only': true,
        'max_uses': 10,
      });
      // Back on the list, which shows the answer without reading again.
      expect(_at(app), Routes.settingsPromoCodes);
      expect(find.text('SUMMER10'), findsOneWidget);
      expect(find.text('No codes yet'), findsNothing);
      expect(app.requestsTo('GET', _path), hasLength(1));
    });

    testPhone('opened by its own address, it goes to the list once saved', (
      t,
    ) async {
      final app = _app();
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.settingsPromoCodeNew);
      await t.pumpAndSettle();
      await t.enterText(_box('promo-code'), 'SUMMER10');
      await t.enterText(_box('promo-value'), '10');
      await t.pumpAndSettle(packageLiveDelay);
      await t.tap(_save);
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', _path), hasLength(1));
      expect(_at(app), Routes.settingsPromoCodes);
    });

    testPhone('an amount code for a set number of weeks sends cents and the '
        'weeks, which stop at the most the server allows', (t) async {
      final app = _app();
      await _openForm(t, app);
      await t.enterText(_box('promo-code'), 'TENOFF');
      await _tapKey(t, 'promo-kind-amount');
      expect(find.text(r'Amount in S$'), findsOneWidget);
      expect(find.text('Percentage'), findsNothing);
      await t.enterText(_box('promo-value'), '10.50');
      await _tapKey(t, 'promo-weekly-weeks');
      expect(find.text('Number of weeks, 1 to 52'), findsOneWidget);
      await t.enterText(_box('promo-weeks'), '53');
      expect(t.widget<TextField>(_box('promo-weeks')).controller!.text, '');
      await t.enterText(_box('promo-weeks'), '4');
      await t.pumpAndSettle(packageLiveDelay);
      await t.tap(_save);
      await t.pumpAndSettle();

      expect(app.requestsTo('POST', _path).single.data, {
        'code': 'TENOFF',
        'amount_off_cents': 1050,
        'packages': false,
        'weekly': 'weeks',
        'weeks': 4,
        'new_students_only': false,
      });
      expect(_at(app), Routes.settingsPromoCodes);
    });

    testPhone('a last day is picked from a calendar that starts today, sent '
        'as a date, and can be removed', (t) async {
      final app = _app();
      await _openForm(t, app);
      await t.enterText(_box('promo-code'), 'SUMMER10');
      await t.enterText(_box('promo-value'), '50');
      expect(find.text('No last day'), findsOneWidget);
      await _tapKey(t, 'promo-ends-on');
      await t.tap(find.text('24'));
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Thu 24 Dec 2026'), findsOneWidget);

      final clear = find.text('Remove the last day');
      await t.ensureVisible(clear);
      await t.tap(clear);
      await t.pumpAndSettle();
      expect(clear, findsNothing);
      expect(find.text('No last day'), findsOneWidget);
      await _tapKey(t, 'promo-ends-on');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      // Today, in Singapore, is where the calendar opens.
      expect(find.text('Tue 22 Dec 2026'), findsOneWidget);
      await t.pumpAndSettle(packageLiveDelay);
      await t.tap(_save);
      await t.pumpAndSettle();
      expect(
        (app.requestsTo('POST', _path).single.data as Map)['ends_on'],
        '2026-12-22',
      );
    });

    testPhone('a date typed into the calendar is read day first', (t) async {
      final app = _app();
      await _openForm(t, app);
      await _tapKey(t, 'promo-ends-on');
      expect(find.text('Tue 22 Dec'), findsOneWidget);
      await t.tap(find.byTooltip('Switch to input'));
      await t.pumpAndSettle();
      await t.enterText(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.byType(TextField),
        ),
        '05/01/2027',
      );
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Tue 5 Jan 2027'), findsOneWidget);
    });

    testPhone('under the discount the server says what a lesson then '
        'brings, once typing pauses', (t) async {
      final answer = Completer<ResponseBody>();
      final app = _app(
        replies: {('GET', '$_path/preview'): (_) => answer.future},
      );
      await _openForm(t, app);
      expect(find.byKey(const ValueKey('promo-preview')), findsNothing);
      await t.enterText(_box('promo-value'), '50');
      await t.pump();
      // Nothing is asked while the coach is still typing.
      expect(_previews(app), isEmpty);
      await t.pump(packageLiveDelay);
      expect(_previews(app).single.queryParameters, {'percent_off': '50'});
      expect(find.text('Working out what you receive…'), findsOneWidget);

      answer.complete(
        jsonReply(200, {'discount_line': '50% off', 'receive_line': _receive}),
      );
      await t.pumpAndSettle();
      expect(find.text('Working out what you receive…'), findsNothing);
      expect(find.text('50% off'), findsOneWidget);
      expect(find.text(_receive), findsOneWidget);
    });

    testPhone('the discount rubbed out again: nothing is being worked out', (
      t,
    ) async {
      final answer = Completer<ResponseBody>();
      final app = _app(
        replies: {('GET', '$_path/preview'): (_) => answer.future},
      );
      await _openForm(t, app);
      await t.enterText(_box('promo-value'), '50');
      await t.pump(packageLiveDelay);
      expect(find.text('Working out what you receive…'), findsOneWidget);
      await t.enterText(_box('promo-value'), '');
      await t.pump(packageLiveDelay);
      await t.pump();
      expect(find.text('Working out what you receive…'), findsNothing);
      answer.complete(
        jsonReply(200, {'discount_line': '50% off', 'receive_line': _receive}),
      );
      await t.pumpAndSettle();
      expect(find.text(_receive), findsNothing);
    });

    testPhone('what a lesson brings is never that of the discount typed '
        'before', (t) async {
      final slowFirst = Completer<ResponseBody>();
      ResponseBody off(String percent) => jsonReply(200, {
        'discount_line': '$percent% off',
        'receive_line': 'You receive it at $percent%.',
      });
      final app = _app(
        replies: {
          ('GET', '$_path/preview'): (o) =>
              switch (o.queryParameters['percent_off'] as String) {
                '5' => slowFirst.future,
                final percent => off(percent),
              },
        },
      );
      await _openForm(t, app);
      await t.enterText(_box('promo-value'), '5');
      await t.pump(packageLiveDelay);
      await t.enterText(_box('promo-value'), '50');
      await t.pumpAndSettle(packageLiveDelay);
      expect(find.text('You receive it at 50%.'), findsOneWidget);
      slowFirst.complete(off('5'));
      await t.pumpAndSettle();
      expect(find.text('You receive it at 50%.'), findsOneWidget);
      expect(find.text('You receive it at 5%.'), findsNothing);

      // Another number: the old words go at once.
      await t.enterText(_box('promo-value'), '20');
      await t.pump();
      expect(find.text('You receive it at 50%.'), findsNothing);
      await t.pumpAndSettle(packageLiveDelay);
      expect(find.text('You receive it at 20%.'), findsOneWidget);
    });

    testPhone('an amount is asked about in cents, and a coach with no rate '
        'reads the discount alone', (t) async {
      final app = _app(
        replies: {
          ('GET', '$_path/preview'): (_) => jsonReply(200, {
            'discount_line': r'S$10.50 off',
            'receive_line': null,
          }),
        },
      );
      await _openForm(t, app);
      await _tapKey(t, 'promo-kind-amount');
      await t.enterText(_box('promo-value'), '10.50');
      await t.pumpAndSettle(packageLiveDelay);
      expect(_previews(app).single.queryParameters, {
        'amount_off_cents': '1050',
      });
      expect(find.text(r'S$10.50 off'), findsOneWidget);
      expect(find.textContaining('With this code'), findsNothing);
    });

    testPhone('nothing is asked or shown for what isn\'t a number, and a '
        'number the server refuses shows its sentence', (t) async {
      const range =
          r'Pick a whole percentage from 1 to 100, or an amount off from S$1 to '
          r'S$1,000.';
      final app = _app(
        replies: {
          ('GET', '$_path/preview'): (_) =>
              _refused(422, 'promo_discount', range),
        },
      );
      await _openForm(t, app);
      await t.enterText(_box('promo-value'), 'half');
      await t.pumpAndSettle(packageLiveDelay);
      expect(_previews(app), isEmpty);
      expect(find.byKey(const ValueKey('promo-preview')), findsNothing);

      await t.enterText(_box('promo-value'), '101');
      await t.pumpAndSettle(packageLiveDelay);
      expect(_previews(app).single.queryParameters, {'percent_off': '101'});
      expect(find.text(range), findsOneWidget);
    });

    testPhone('what the server refuses shows in its words, and the form '
        'stays as typed to try again', (t) async {
      var posts = 0;
      final app = _app(
        replies: {
          ('POST', _path): (_) => ++posts == 1
              ? _refused(422, 'promo_taken', _taken)
              : jsonReply(201, _example()),
        },
      );
      await _openForm(t, app);
      await t.enterText(_box('promo-code'), 'SUMMER10');
      await t.enterText(_box('promo-value'), '50');
      await t.pumpAndSettle(packageLiveDelay);
      await t.tap(_save);
      await t.pumpAndSettle();
      expect(find.text(_taken), findsOneWidget);
      expect(_at(app), Routes.settingsPromoCodeNew);
      expect(find.text('SUMMER10'), findsOneWidget);

      // A change clears the sentence; saving again goes through.
      await t.enterText(_box('promo-code'), 'SUMMER11');
      await t.pump();
      expect(find.text(_taken), findsNothing);
      await t.tap(_save);
      await t.pumpAndSettle();
      expect(_at(app), Routes.settingsPromoCodes);
    });

    testPhone('what was typed goes to the server to refuse, with nothing '
        'worked out here', (t) async {
      final app = _app(
        replies: {
          ('POST', _path): (_) => _refused(
            422,
            'promo_discount',
            r'Pick a whole percentage from 1 to 100, or an amount off from S$1 to '
                r'S$1,000.',
          ),
        },
      );
      await _openForm(t, app);
      await t.enterText(_box('promo-max-uses'), 'lots');
      await t.tap(_save);
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', _path).single.data, {
        'code': '',
        'percent_off': '',
        'packages': false,
        'weekly': 'first',
        'new_students_only': false,
        'max_uses': 'lots',
      });
      expect(
        find.textContaining('Pick a whole percentage from 1 to 100'),
        findsOne,
      );
    });

    testPhone('Save is off while the code is on its way, and an answer the '
        'app can\'t read says so', (t) async {
      final answer = Completer<ResponseBody>();
      final app = _app(replies: {('POST', _path): (_) => answer.future});
      await _openForm(t, app);
      await t.enterText(_box('promo-code'), 'SUMMER10');
      await t.enterText(_box('promo-value'), '50');
      await t.pumpAndSettle(packageLiveDelay);
      await t.tap(_save);
      await t.pump();
      expect(t.widget<FilledButton>(_save).onPressed, isNull);

      answer.complete(jsonReply(201, {'codes': 'none'}));
      await t.pumpAndSettle();
      expect(find.text(unreadableAnswer), findsOneWidget);
      expect(t.widget<FilledButton>(_save).onPressed, isNotNull);
      expect(app.requestsTo('POST', _path), hasLength(1));
    });
  });

  testPhone('Settings has a Promo codes row, which opens the screen', (
    t,
  ) async {
    final app = _app();
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.settings);
    await t.pumpAndSettle();
    final row = find.byKey(const ValueKey('settings-promo-codes'));
    await t.scrollUntilVisible(row, 300);
    expect(
      find.descendant(of: row, matching: find.text('Promo codes')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: row,
        matching: find.text('A discount for students who type your code'),
      ),
      findsOneWidget,
    );
    await t.tap(row);
    await t.pumpAndSettle();
    expect(_at(app), Routes.settingsPromoCodes);
    expect(find.text('SUMMER10'), findsOneWidget);
  });

  testPhone('at twice the text size the list and the form fit, and their '
      'buttons, choices and switch are heard', (t) async {
    final semantics = t.ensureSemantics();
    t.view.physicalSize = const Size(390, 844);
    final app = _app();
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.settingsPromoCodes);
    await t.pumpAndSettle();
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // The title is heard as a heading.
    final title = t.getSemantics(find.text('Promo codes')).getSemanticsData();
    expect(title.flagsCollection.isHeader, isTrue);

    await _scrollTo(t, _stop);
    final stop = t.getSemantics(_stop).getSemanticsData();
    expect(stop.label, 'Stop code SUMMER10');
    expect(stop.flagsCollection.isButton, isTrue);
    expect(t.getSize(_stop).height, greaterThanOrEqualTo(48));

    await t.tap(find.byKey(const ValueKey('promo-add')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final percent = t
        .getSemantics(find.text('A percentage off'))
        .getSemanticsData();
    expect(percent.label, 'A percentage off');
    expect(percent.flagsCollection.isChecked, CheckedState.isTrue);
    expect(percent.flagsCollection.isInMutuallyExclusiveGroup, isTrue);

    // Every part of the form can be reached at that size.
    for (final key in [
      'promo-weekly-weeks',
      'promo-new-students',
      'promo-max-uses',
      'promo-ends-on',
    ]) {
      await _scrollTo(t, find.byKey(ValueKey(key)));
      expect(t.takeException(), isNull, reason: key);
    }
    final toggle = t
        .getSemantics(find.byKey(const ValueKey('promo-new-students')))
        .getSemanticsData();
    expect(toggle.label, contains('New students only'));
    expect(toggle.flagsCollection.isToggled, Tristate.isFalse);
    expect(
      t.getSize(find.byKey(const ValueKey('promo-new-students'))).height,
      greaterThanOrEqualTo(48),
    );
    semantics.dispose();
  });

  group('leaving before the answer', () {
    testPhone('a code refused is told', (t) async {
      final app = _app(
        replies: {('POST', _path): (_) => errorReply(422, 'code_taken')},
      );
      await _openForm(t, app);
      await t.enterText(_box('promo-code'), 'SUMMER10');
      await t.enterText(_box('promo-value'), '50');
      await t.pumpAndSettle();
      await answeredAfter(t, app, _save, () => goTo(t, app, Routes.home));
      expect(find.text('test message for code_taken'), findsOneWidget);
    });

    testPhone('a code saved as Back is tapped: only the form closes', (
      t,
    ) async {
      final app = _app();
      await _openForm(t, app);
      await t.enterText(_box('promo-code'), 'SUMMER10');
      await t.enterText(_box('promo-value'), '50');
      await t.pumpAndSettle();
      await answeredAfter(t, app, _save, () async {
        app.container.read(routerProvider).pop();
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
      });
      expect(_at(app), Routes.settingsPromoCodes);
    });
  });
}
