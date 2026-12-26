import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/calendar/phone_calendar.dart';
import 'package:hi_coach/features/settings/close_account_models.dart';
import 'package:hi_coach/core/widgets/page_band.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, Text, TextField, ValueKey;

import '../../support/fake_api.dart';
import '../../support/fake_phone_calendar.dart';
import '../../support/parse_example.dart';
import '../home/large_text_test.dart' show testAt;
import 'settings_screen_test.dart'
    show openSettings, scrollTo, settingsApp, testPhone;

// "Close your account" (docs/requirements.md, "A coach who leaves"): the row
// at the bottom of Settings and the screen behind it, against the API's own
// answers (docs/api/examples/coach_account_closure*.json). The app shows the
// API's sentences and sends the typed word; the API decides.

const _path = '/api/v1/coach/account_closure';
const _notice = 'Your HiCoach account is closed.';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

/// Something is outstanding: the list, and nothing to type.
Map<String, dynamic> _outstanding() => _example('coach_account_closure');

/// Nothing is outstanding: the word to type and the button.
Map<String, dynamic> _ready() => _example('coach_account_closure_ready');

ResponseBody _refused(int status, String code, String message) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message},
    });

/// A signed-in coach whose closing screen answers [screen] and whose POST
/// answers [post].
TestApp _app({
  required ResponseBody Function() screen,
  FutureOr<ResponseBody> Function(RequestOptions)? post,
  FakePhoneCalendar? phone,
}) {
  final base = settingsApp();
  return TestApp(
    token: 'tok',
    now: DateTime.utc(2026, 12, 12, 0, 45),
    overrides: [
      if (phone != null) phoneCalendarProvider.overrideWithValue(phone),
    ],
    reply: (o) => switch ((o.method, o.path)) {
      ('GET', _path) => screen(),
      ('POST', _path) => post == null ? errorReply(500, 'unused') : post(o),
      _ => base.adapter.reply(o),
    },
  );
}

/// Settings, then the row at its bottom.
Future<void> _open(WidgetTester t, TestApp app) async {
  await openSettings(t, app);
  await scrollTo(t, find.byKey(const ValueKey('settings-close-account')));
  await t.tap(find.byKey(const ValueKey('settings-close-account')));
  await t.pumpAndSettle();
}

Finder get _word => find.descendant(
  of: find.byKey(const ValueKey('close-account-word')),
  matching: find.byType(TextField),
);

const _button = ValueKey('close-account-button');

Future<void> _typeAndClose(WidgetTester t, String word) async {
  await scrollTo(t, _word);
  await t.enterText(_word, word);
  await t.tap(find.byKey(_button));
  await t.pumpAndSettle();
}

Map<String, dynamic>? _sent(TestApp app) =>
    app.requestsTo('POST', _path).lastOrNull?.data as Map<String, dynamic>?;

void main() {
  test('the examples parse', () {
    final waiting = AccountClosure.fromJson(_outstanding());
    expect(waiting.title, 'Close your account');
    expect(waiting.does.title, 'What closing does');
    expect(waiting.does.lines, hasLength(6));
    expect(waiting.kept.lines, hasLength(2));
    expect(waiting.confirm, isNull);
    expect(waiting.outstanding!.title, 'Finish these first');
    expect(waiting.outstanding!.items.map((i) => i.code), [
      'credit',
      'lessons',
      'deciding',
    ]);
    expect(
      waiting.outstanding!.items[1].where,
      'Schedule. Teach or cancel each one first.',
    );
    expect(waiting.outstanding!.items.map((i) => i.address), [
      Routes.students,
      Routes.schedule,
      null,
    ]);

    final ready = AccountClosure.fromJson(_ready());
    expect(ready.outstanding, isNull);
    expect(ready.confirm!.label, 'Type CLOSE to confirm');
    expect(ready.confirm!.button, 'Close my account');
    expect(ready.confirm!.line, "Closing can't be undone.");

    expect(_example('coach_account_closure_closed'), {'notice': _notice});
  });

  test('a screen with a field missing is refused', () {
    for (final key in _ready().keys) {
      expect(
        () => AccountClosure.fromJson(_ready()..remove(key)),
        throwsFormatException,
        reason: key,
      );
    }
  });

  testPhone('the row at the bottom of Settings opens the screen; with things '
      'outstanding it lists them and offers nothing to type', (t) async {
    final app = _app(screen: () => jsonReply(200, _outstanding()));
    await openSettings(t, app);
    await scrollTo(t, find.byKey(const ValueKey('settings-close-account')));
    // Under everything else in the Account list, above Sign out.
    final row = t.getTopLeft(
      find.byKey(const ValueKey('settings-close-account')),
    );
    expect(
      row.dy,
      greaterThan(
        t.getTopLeft(find.byKey(const ValueKey('settings-notifications'))).dy,
      ),
    );
    await t.tap(find.byKey(const ValueKey('settings-close-account')));
    await t.pumpAndSettle();

    expect(
      app.container.read(routerProvider).state.uri.path,
      Routes.settingsCloseAccount,
    );
    expect(find.text('Close your account'), findsOneWidget);
    expect(find.text('Finish these first'), findsOneWidget);
    expect(
      find.text('You can close your account once nothing is outstanding.'),
      findsOneWidget,
    );
    expect(
      find.text(
        '2 students still have unused credit with you: Lisa Moh and James Wu.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Students. To leave before the credit is used, write to hello@hicoach.app.',
      ),
      findsOneWidget,
    );
    expect(find.text('You have 3 lessons still to come.'), findsOneWidget);
    expect(find.text('What closing does'), findsOneWidget);
    expect(find.text('What HiCoach keeps'), findsOneWidget);
    expect(
      find.text('Chat messages are deleted 2 years after they were sent.'),
      findsOneWidget,
    );
    // Nothing to type and no button: the coach can't close yet.
    expect(find.byKey(_button), findsNothing);
    expect(_word, findsNothing);
    expect(find.text("Closing can't be undone."), findsNothing);
    expect(app.requestsTo('POST', _path), isEmpty);
  });

  testPhone('a row opens the screen where it is finished, and Back reads the '
      'list again', (t) async {
    var done = false;
    final app = _app(
      screen: () => jsonReply(200, done ? _ready() : _outstanding()),
    );
    await _open(t, app);
    String at() => '${app.container.read(routerProvider).state.uri}';

    await t.tap(find.byKey(const ValueKey('close-account-credit')));
    await t.pumpAndSettle();
    expect(at(), Routes.students);
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(at(), Routes.settingsCloseAccount);

    await t.tap(find.byKey(const ValueKey('close-account-lessons')));
    await t.pumpAndSettle();
    expect(at(), Routes.schedule);
    done = true;
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(at(), Routes.settingsCloseAccount);
    expect(find.text('Finish these first'), findsNothing);
    expect(find.text('Type CLOSE to confirm'), findsOneWidget);
  });

  testPhone('a row with nowhere to go is plain text; one that opens a screen '
      'is a button', (t) async {
    final h = t.ensureSemantics();
    await _open(t, _app(screen: () => jsonReply(200, _outstanding())));
    final wait = find.byKey(const ValueKey('close-account-deciding'));
    final lessons = find.byKey(const ValueKey('close-account-lessons'));
    final chevron = find.byIcon(Symbols.chevron_right_rounded);
    expect(find.descendant(of: wait, matching: chevron), findsNothing);
    expect(find.descendant(of: lessons, matching: chevron), findsOneWidget);
    expect(
      t.getSemantics(find.text('HiCoach is still deciding about 1 lesson.')),
      isSemantics(isButton: false, hasTapAction: false),
    );
    expect(
      t.getSemantics(find.text('You have 3 lessons still to come.')),
      isSemantics(isButton: true, hasTapAction: true),
    );

    await t.tap(wait);
    await t.pumpAndSettle();
    expect(find.text('Finish these first'), findsOneWidget);
    h.dispose();
  });

  testPhone('with nothing outstanding the coach types the word and closes: '
      'the app is signed out to Sign in, which says so', (t) async {
    final answer = Completer<ResponseBody>();
    final app = _app(
      screen: () => jsonReply(200, _ready()),
      post: (_) => answer.future,
    );
    await _open(t, app);
    expect(find.text('Finish these first'), findsNothing);
    expect(
      find.text('Your wallet is empty, so nothing is paid out.'),
      findsOneWidget,
    );
    expect(find.text("Closing can't be undone."), findsOneWidget);
    expect(find.text('Type CLOSE to confirm'), findsOneWidget);
    expect(find.text('Close my account'), findsOneWidget);

    await scrollTo(t, _word);
    await t.enterText(_word, 'CLOSE');
    await t.tap(find.byKey(_button));
    // The request leaves a moment after the tap.
    await t.pump(const Duration(milliseconds: 100));
    // While the API answers the button can't be pressed twice.
    expect(t.widget<FilledButton>(find.byKey(_button)).onPressed, isNull);
    expect(_sent(app), {'confirm': 'CLOSE'});
    // Nor can the word be changed.
    expect(t.widget<TextField>(_word).enabled, isFalse);

    answer.complete(jsonReply(200, {'notice': _notice}));
    await t.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
    // Closing worked, so it isn't said in the red of something that failed.
    expect(
      t.widget<Text>(find.text(_notice)).style!.color,
      HiCoachColors.brand.ink,
    );
    expect(await app.tokens.read(), isNull);
    final session = app.container.read(sessionControllerProvider);
    expect(session, isA<SignedOut>());
    expect(app.requestsTo('POST', _path), hasLength(1));
  });

  const ownEvents =
      'Any events you added to the HiCoach calendar yourself are deleted too.';
  for (final (here, own, says) in [
    (true, true, true),
    (true, null, true),
    (true, false, false),
    // Another iPhone's calendar, which this one can't look into.
    (false, false, true),
  ]) {
    testPhone('Apple Calendar on ${here ? 'this' : 'another'} iPhone, which '
        'answers $own: the screen ${says ? 'says' : "doesn't say"} the '
        "person's own events go", (t) async {
      final phone = FakePhoneCalendar()..ownEvents = own;
      await _open(
        t,
        _app(
          phone: phone,
          screen: () => jsonReply(200, {
            ..._ready(),
            'own_events': {'line': ownEvents, 'on_this_iphone': here},
          }),
        ),
      );
      expect(find.text(ownEvents), says ? findsOneWidget : findsNothing);
      expect(find.text('Close my account'), findsOneWidget);
    });
  }

  testPhone('without Apple Calendar the screen says nothing of it', (t) async {
    await _open(t, _app(screen: () => jsonReply(200, _ready())));
    expect(find.text(ownEvents), findsNothing);
  });

  testPhone('a word the API refuses is said under the field, and nothing is '
      'closed', (t) async {
    final app = _app(
      screen: () => jsonReply(200, _ready()),
      post: (_) =>
          _refused(422, 'close_word', 'Type CLOSE to close your account.'),
    );
    await _open(t, app);
    await _typeAndClose(t, 'yes');

    expect(_sent(app), {'confirm': 'yes'});
    expect(find.text('Type CLOSE to close your account.'), findsOneWidget);
    expect(find.byKey(_button), findsOneWidget);
    expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
    expect(await app.tokens.read(), 'tok');
    // The button works again, and the refusal goes once the word is changed.
    expect(t.widget<FilledButton>(find.byKey(_button)).onPressed, isNotNull);
    await t.enterText(_word, 'CLOSE');
    await t.pump();
    expect(find.text('Type CLOSE to close your account.'), findsNothing);
  });

  testPhone('pressed with no word typed, the box and what is wrong come into '
      'view', (t) async {
    t.view.physicalSize = const Size(390, 640);
    final app = _app(
      screen: () => jsonReply(200, _ready()),
      post: (_) =>
          _refused(422, 'close_word', 'Type CLOSE to close your account.'),
    );
    await _open(t, app);
    await t.tap(find.byKey(_button));
    await t.pumpAndSettle();
    final said = find.text('Type CLOSE to close your account.');
    expect(
      t.getBottomLeft(said).dy,
      lessThan(t.getTopLeft(find.byKey(_button)).dy),
    );
  });

  testPhone('a booking that arrived meanwhile: the API refuses, the screen '
      'says so and now lists what is outstanding', (t) async {
    var booked = false;
    const refusal =
        "Something is still outstanding, so your account can't be closed yet.";
    final app = _app(
      screen: () => jsonReply(200, booked ? _outstanding() : _ready()),
      post: (_) {
        booked = true;
        return _refused(409, 'close_outstanding', refusal);
      },
    );
    await _open(t, app);
    await _typeAndClose(t, 'CLOSE');

    expect(find.text(refusal), findsOneWidget);
    expect(find.text('Finish these first'), findsOneWidget);
    expect(find.text('You have 3 lessons still to come.'), findsOneWidget);
    expect(find.byKey(_button), findsNothing);
    expect(_word, findsNothing);
    expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
  });

  testPhone('no connection while closing: the message shows and the coach '
      'can try again', (t) async {
    var tries = 0;
    final app = _app(
      screen: () => jsonReply(200, _ready()),
      post: (_) => ++tries == 1
          ? _refused(503, 'unavailable', 'HiCoach is busy. Try again.')
          : jsonReply(200, {'notice': _notice}),
    );
    await _open(t, app);
    await _typeAndClose(t, 'close');
    expect(find.text('HiCoach is busy. Try again.'), findsOneWidget);
    expect(app.container.read(sessionControllerProvider), isA<SignedIn>());

    await t.tap(find.byKey(_button));
    await t.pumpAndSettle();
    expect(find.text(_notice), findsOneWidget);
  });

  testPhone('Done on the keyboard closes too, and an old reason goes when '
      'the next one comes', (t) async {
    var tries = 0;
    final app = _app(
      screen: () => jsonReply(200, _ready()),
      post: (_) => ++tries == 1
          ? _refused(503, 'unavailable', 'HiCoach is busy. Try again.')
          : _refused(422, 'close_word', 'Type CLOSE to close your account.'),
    );
    await _open(t, app);
    await scrollTo(t, _word);
    await t.enterText(_word, 'clos');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(_sent(app), {'confirm': 'clos'});
    expect(find.text('HiCoach is busy. Try again.'), findsOneWidget);
    expect(t.widget<TextField>(_word).controller!.text, 'clos');

    await t.tap(find.byKey(_button));
    await t.pumpAndSettle();
    expect(find.text('Type CLOSE to close your account.'), findsOneWidget);
    expect(find.text('HiCoach is busy. Try again.'), findsNothing);
    expect(app.requestsTo('POST', _path), hasLength(2));
  });

  testPhone('a screen that fails to load says nothing was closed, and Try '
      'again loads it', (t) async {
    var fail = true;
    final app = _app(
      screen: () =>
          fail ? errorReply(500, 'server_error') : jsonReply(200, _ready()),
    );
    await _open(t, app);
    expect(find.text('Close your account'), findsOneWidget);
    expect(
      find.text("Couldn't load this. Nothing has been closed."),
      findsOneWidget,
    );
    expect(find.byKey(_button), findsNothing);

    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('What closing does'), findsOneWidget);
    expect(find.byKey(_button), findsOneWidget);
  });

  for (final (name, screen) in [
    ('things outstanding', _outstanding),
    ('ready to close', _ready),
  ]) {
    testAt(
      'the screen fits and can be tapped, $name',
      const Size(320, 640),
      2,
      (t) async {
        final app = _app(screen: () => jsonReply(200, screen()));
        await app.pump(t);
        app.container.read(routerProvider).push(Routes.settingsCloseAccount);
        await t.pumpAndSettle();
        // At this size the list is longer than the screen: every part of it
        // is reached by scrolling, down to the last sentence.
        expect(find.text('Close your account'), findsOneWidget);
        await scrollTo(
          t,
          find.text('Chat messages are deleted 2 years after they were sent.'),
        );

        final h = t.ensureSemantics();
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        h.dispose();
      },
    );
  }

  // The same screen for a student or parent (docs/requirements.md, "A
  // student or parent who leaves"), reached from the Account tab without
  // leaving the app, against docs/api/examples/student_account_closure*.json.
  group("from the student's Account", () {
    testPhone('the last row opens the screen at the student address; with '
        'things outstanding it lists them and offers nothing to type', (
      t,
    ) async {
      final app = _studentApp(
        screen: () => jsonReply(200, _example('student_account_closure')),
      );
      await _openAsStudent(t, app);

      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.studentCloseAccount,
      );
      expect(app.requestsTo('GET', _studentPath), hasLength(1));
      expect(app.requestsTo('GET', _path), isEmpty);
      // The Ink band of every Account page.
      expect(find.byType(HcPageBand), findsOneWidget);
      expect(find.text('Finish these first'), findsOneWidget);
      expect(
        find.text('You still have 3 h of credit with Daniel Reyes.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Use it first, or write to hello@hicoach.app. Closing '
          'gives nothing up and pays nothing back.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Reviews you wrote stay, without your name.'),
        findsOneWidget,
      );
      expect(find.byKey(_button), findsNothing);
      expect(_word, findsNothing);

      // Back leaves for Account, where the row still is.
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.studentAccount,
      );
    });

    testPhone('a row opens the screen where it is finished, and Back returns '
        'to the list', (t) async {
      final app = _studentApp(
        screen: () => jsonReply(200, _example('student_account_closure')),
      );
      await _openAsStudent(t, app);
      for (final (code, screen) in [
        ('my_credit', Routes.studentHome),
        ('my_lessons', Routes.studentLessons),
        ('my_weekly', Routes.studentLessons),
      ]) {
        await t.tap(find.byKey(ValueKey('close-account-$code')));
        await t.pumpAndSettle();
        expect(
          app.container.read(routerProvider).state.uri.path,
          screen,
          reason: code,
        );
        app.container.read(routerProvider).pop();
        await t.pumpAndSettle();
        expect(
          app.container.read(routerProvider).state.uri.path,
          Routes.studentCloseAccount,
        );
      }
      // Read when it opened, and again after each Back.
      expect(app.requestsTo('GET', _studentPath), hasLength(4));
    });

    testPhone("a coach's row, for someone who is both, opens on the coach "
        'screens', (t) async {
      final app = _studentApp(
        sides: ['coach', 'student'],
        screen: () => jsonReply(200, _outstanding()),
      );
      await app.pump(t);
      app.container
          .read(sessionControllerProvider.notifier)
          .useSide(Side.student);
      await t.pumpAndSettle();
      app.container.read(routerProvider).go(Routes.studentCloseAccount);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('close-account-lessons')));
      await t.pumpAndSettle();
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.schedule,
      );
      final session = app.container.read(sessionControllerProvider);
      expect((session as SignedIn).side, Side.coach);
    });

    testPhone('with nothing outstanding the student types the word and '
        'closes: the app is signed out to Sign in, which says so', (t) async {
      final app = _studentApp(
        screen: () => jsonReply(200, _example('student_account_closure_ready')),
        post: (_) => jsonReply(200, {'notice': _notice}),
      );
      await _openAsStudent(t, app);
      await _typeAndClose(t, 'CLOSE');

      expect(app.requestsTo('POST', _studentPath).single.data, {
        'confirm': 'CLOSE',
      });
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text(_notice), findsOneWidget);
      expect(await app.tokens.read(), isNull);
      expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
    });

    testPhone('unused credit: the screen says what becomes of it, and closing '
        'says which credit was read', (t) async {
      final app = _studentApp(
        screen: () =>
            jsonReply(200, _example('student_account_closure_credit')),
        post: (_) => jsonReply(200, {'notice': _notice}),
      );
      await _openAsStudent(t, app);
      expect(app.requestsTo('GET', _studentPath).single.queryParameters, {
        'ends_credit': '1',
      });
      expect(find.text('Finish these first'), findsNothing);
      expect(
        find.text(
          'You lose 3 h of tennis credit with Daniel Reyes. '
          'Nothing is paid back.',
        ),
        findsOneWidget,
      );
      expect(
        find.text("Closing can't be undone, and you lose 4 h of credit."),
        findsOneWidget,
      );
      await _typeAndClose(t, 'CLOSE');

      expect(app.requestsTo('POST', _studentPath).single.data, {
        'confirm': 'CLOSE',
        'credit': '3f2a9c0d1b7e4a65',
      });
      expect(find.text(_notice), findsOneWidget);
    });

    testPhone('credit that changed meanwhile: the refusal is said and the '
        'screen is read again', (t) async {
      const changed = 'Your unused credit has changed.';
      final app = _studentApp(
        screen: () =>
            jsonReply(200, _example('student_account_closure_credit')),
        post: (_) => _refused(409, 'close_credit_changed', changed),
      );
      await _openAsStudent(t, app);
      await _typeAndClose(t, 'CLOSE');

      expect(find.text(changed), findsOneWidget);
      expect(t.widget<TextField>(_word).controller!.text, isEmpty);
      expect(app.requestsTo('GET', _studentPath), hasLength(2));
      expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
    });

    testPhone('the row is there while the account failed to load, and the '
        'screen opened by its address goes back to Account', (t) async {
      final app = _studentApp(
        screen: () => jsonReply(200, _example('student_account_closure_ready')),
        account: () => errorReply(500, 'server_error'),
      );
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentAccount);
      await t.pumpAndSettle();
      expect(find.byKey(_studentRow), findsOneWidget);

      app.container.read(routerProvider).go(Routes.studentCloseAccount);
      await t.pumpAndSettle();
      expect(find.text('Type CLOSE to confirm'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.studentAccount,
      );
    });

    testAt(
      'the Account row and the screen fit and can be tapped',
      const Size(320, 640),
      2,
      (t) async {
        final app = _studentApp(
          screen: () => jsonReply(200, _example('student_account_closure')),
        );
        await app.pump(t);
        app.container.read(routerProvider).go(Routes.studentAccount);
        await t.pumpAndSettle();
        await scrollTo(t, find.byKey(_studentRow));
        final h = t.ensureSemantics();
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

        await t.tap(find.byKey(_studentRow));
        await t.pumpAndSettle();
        await scrollTo(
          t,
          find.text('Chat messages are deleted 2 years after they were sent.'),
        );
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        h.dispose();
      },
    );
  });
}

const _studentPath = '/api/v1/student/account_closure';
const _studentRow = ValueKey('account-close');

/// A signed-in student whose closing screen answers [screen] and whose POST
/// answers [post].
TestApp _studentApp({
  required ResponseBody Function() screen,
  FutureOr<ResponseBody> Function(RequestOptions)? post,
  ResponseBody Function()? account,
  List<String> sides = const ['student'],
}) => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 12, 0, 45),
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson(sides: sides)}),
    ('GET', '/api/v1/student/home') => jsonReply(
      200,
      readExample('student_home'),
    ),
    ('GET', '/api/v1/student/account') =>
      account?.call() ?? jsonReply(200, readExample('student_account')),
    ('GET', _studentPath) => screen(),
    ('POST', _studentPath) =>
      post == null ? errorReply(500, 'unused') : post(o),
    _ => errorReply(404, 'not_found'),
  },
);

/// The Account tab, then the row at its bottom.
Future<void> _openAsStudent(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).go(Routes.studentAccount);
  await t.pumpAndSettle();
  await scrollTo(t, find.byKey(_studentRow));
  await t.tap(find.byKey(_studentRow));
  await t.pumpAndSettle();
}
