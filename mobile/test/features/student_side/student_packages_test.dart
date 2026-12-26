import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/student_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../../support/student_screens.dart';
import '../../support/word_split.dart';
import '../home/large_text_test.dart' show testAt;
import '../links/links_test.dart' show FakeSharing;
import '../students/students_screen_test.dart' show loadAppFonts;

// "Your packages" in the app, on the API's example answer
// (docs/api/examples/student_packages.json). Sat 12 Dec 2026: Lisa bought
// Daniel's 10 hours of tennis for S$955, and it renews automatically. The app
// shows the server's words and posts the package's api_path.

const _path = '/api/v1/student/packages';
const _id = '00000000-0000-4000-8000-000000000501';
const _off = '$_path/$_id/auto_renew_off';
const _on = '$_path/$_id/auto_renew_on';
const _cardPage = 'https://hicoach.app/account/card?return_to=%2Fhome';
const _pay = 'Turn on and pay S\$955';
const _buysNow =
    'Turning this on buys the next package now: S\$955 from your card.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

Map<String, dynamic> get _screen => _example('packages');

Map<String, dynamic> get _package =>
    ((((_screen['coaches'] as List).first as Map)['packages'] as List).first
        as Map<String, dynamic>);

/// The screen with Daniel's one package as [package].
Map<String, dynamic> _with(Map<String, dynamic> package) => {
  ..._screen,
  'coaches': [
    {
      ...((_screen['coaches'] as List).first as Map<String, dynamic>),
      'packages': [package],
    },
  ],
};

Map<String, dynamic> get _offPackage => {
  ..._package,
  'line': "Your 10 hours of tennis doesn't renew automatically.",
  'button': 'Turn on',
  'auto_renew': false,
  'api_path': _on,
};

Map<String, dynamic> get _isOff => _with(_offPackage);

Map<String, dynamic> get _usedUp => _with({
  ..._offPackage,
  'button': 'Turn on and pay S\$955',
  'renew_now_line': _buysNow,
  'shown_cents': 95500,
  'shown': 'soon95500',
});

/// Daniel's 10 hours of tennis, and 5 hours of golf that renew too.
Map<String, dynamic> get _two {
  final screen = _screen;
  final coach = (screen['coaches'] as List).first as Map<String, dynamic>;
  (coach['packages'] as List).add({
    ..._package,
    'id': 'golf',
    'line': 'Your 5 hours of golf renews automatically.',
    'api_path': '$_path/golf/auto_renew_off',
  });
  return screen;
}

Map<String, dynamic> get _noCard => _with({
  ..._offPackage,
  'button': 'Add a card to turn it on',
  'api_path': null,
  'web_url': _cardPage,
});

Map<String, dynamic> get _homeWithLink {
  final home = _example('home');
  final coach = (home['coaches'] as List).first as Map<String, dynamic>;
  return {
    ...home,
    'coaches': [
      {
        ...coach,
        'packages': {'label': 'Your packages', 'api_path': _path},
      },
    ],
  };
}

TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  Map<String, dynamic> Function()? screen,
  Sharing? sharing,
}) => TestApp(
  token: 'tok',
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  reply: (o) =>
      reply?.call(o) ??
      switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _homeWithLink),
        ('GET', _path) => jsonReply(200, screen?.call() ?? _screen),
        ('POST', _off) => jsonReply(200, {
          'notice': "Your 10 hours of tennis won't renew automatically.",
          'screen': _isOff,
        }),
        ('POST', _on) => jsonReply(200, {
          'notice': 'Your 10 hours of tennis renews automatically.',
          'screen': _screen,
        }),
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

GoRouter _router(TestApp app) => app.container.read(routerProvider);

/// Your packages, opened from Daniel's card on Home.
Future<TestApp> _onPackages(WidgetTester t, TestApp app) async {
  await app.pump(t);
  _router(app).go(Routes.studentHome);
  await t.pumpAndSettle();
  await _tap(t, find.text('Your packages'));
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  // Large text pushes it past what the list has built yet.
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder get _sheet => find.byType(BottomSheet);

Finder _inSheet(Finder f) => find.descendant(of: _sheet, matching: f);

/// The button that says [label] (filled, outlined or text).
Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

void main() {
  testPhone('Home\'s coach card opens it; it shows the credit and the package '
      'in the server\'s words', (t) async {
    final app = await _onPackages(t, _app());
    expect(_router(app).state.uri.path, Routes.studentPackages);
    for (final text in [
      'Your packages',
      'Daniel Reyes',
      '10 h of tennis credit, expires 11 Dec 2027',
      'Your 10 hours of tennis renews automatically.',
      'Turn off',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(t.takeException(), isNull);
  });

  testPhone('Home has no link for a coach without one', (t) async {
    final app = _app(
      reply: (o) => o.path == '/api/v1/student/home'
          ? jsonReply(200, _example('home'))
          : null,
    );
    await app.pump(t);
    _router(app).go(Routes.studentHome);
    await t.pumpAndSettle();
    expect(find.text('Daniel Reyes'), findsWidgets);
    expect(find.text('Your packages'), findsNothing);
  });

  testPhone('with none, says so in the server\'s words', (t) async {
    await _onPackages(
      t,
      _app(
        screen: () => {
          ..._screen,
          'coaches': <Object>[],
          'none_line': 'No packages or credit yet',
        },
      ),
    );
    expect(find.text('No packages or credit yet'), findsOneWidget);
    expect(find.text('Turn off'), findsNothing);
  });

  testPhone('with none to book with, the coach\'s card still says why, under '
      'the way on', (t) async {
    const why =
        "Your 10 h of unused credit can't be booked: your bank took back the "
        'payment for the package.';
    final coach = (_screen['coaches'] as List).first as Map<String, dynamic>;
    await _onPackages(
      t,
      _app(
        screen: () => {
          ..._screen,
          'coaches': [
            {
              ...coach,
              'credit_lines': [why],
              'packages': <Object>[],
            },
          ],
          'none_line': 'No credit left to book with',
          'next': [
            {
              'label': 'Packages with Daniel Reyes',
              'address': '/my/coaches/daniel-reyes/packages',
            },
          ],
        },
      ),
    );
    expect(find.text('No credit left to book with'), findsOneWidget);
    expect(find.text(why), findsOneWidget);
    expect(
      t.getTopLeft(find.text(why)).dy,
      greaterThan(t.getBottomLeft(_button('Packages with Daniel Reyes')).dy),
    );
  });

  for (final (name, route) in [
    ('packages', Routes.studentPackages),
    ('home', Routes.studentHome),
  ]) {
    testAt(
      "$name: what a coach's card says keeps its words whole",
      const Size(320, 6000),
      2,
      (t) async {
        await t.runAsync(loadAppFonts);
        const line =
            "Your 10 hours of tennis won't renew automatically: automatic "
            'renewal is off for everyone.';
        final json = _example(name);
        ((json['coaches'] as List).first as Map)['credit_lines'] = [line];
        final app = studentAppWith(
          (o) =>
              o.path == '/api/v1/student/$name' ? jsonReply(200, json) : null,
        );
        await openStudent(t, app, route);
        expect(find.text(line), findsOneWidget);
        expect(brokenWords(t), isEmpty);
      },
    );
  }

  testPhone('with none, the way on opens its screen, one button for each '
      'coach', (t) async {
    var next = [
      {
        'label': 'Packages with Daniel Reyes',
        'address': '/my/coaches/daniel-reyes/packages',
      },
      {
        'label': 'Packages with Mei Tan',
        'address': '/my/coaches/mei-tan/packages',
      },
    ];
    Map<String, dynamic> none() => {
      ..._screen,
      'coaches': <Object>[],
      'none_line': 'No packages or credit yet',
      'next': next,
    };
    final app = await _onPackages(t, _app(screen: none));
    expect(_button('Packages with Daniel Reyes'), findsOneWidget);
    await _tap(t, _button('Packages with Mei Tan'));
    expect(_router(app).state.uri.path, Routes.studentCoachPackages('mei-tan'));
    _router(app).pop();
    await t.pumpAndSettle();

    next = [
      {'label': 'Find a coach', 'address': '/my/find'},
    ];
    app.container.invalidate(studentPackagesProvider);
    await t.pumpAndSettle();
    await _tap(t, _button('Find a coach'));
    expect(_router(app).state.uri.path, Routes.studentFind);
  });

  testPhone('shows the wait, then the screen', (t) async {
    final answer = Completer<void>();
    final app = _app();
    await app.pump(t);
    _router(app).go(Routes.studentHome);
    await t.pumpAndSettle();
    app.adapter.hold = answer.future;
    _router(app).push(Routes.studentPackages);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(find.text('Turn off'), findsOneWidget);
  });

  testPhone('says when it could not load, and tries again', (t) async {
    var fail = true;
    final app = await _onPackages(
      t,
      _app(
        reply: (o) => o.method == 'GET' && o.path == _path && fail
            ? errorReply(500, 'server_error')
            : null,
      ),
    );
    expect(find.text("Couldn't load your packages."), findsOneWidget);
    fail = false;
    await _tap(t, find.text('Try again'));
    expect(find.text('Turn off'), findsOneWidget);
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  testPhone('Turn off, tapped twice while on its way, sends once and the '
      'package says it, with no bar', (t) async {
    final answer = Completer<void>();
    final app = await _onPackages(t, _app());
    app.adapter.hold = answer.future;
    await t.tap(_button('Turn off'));
    await t.pump();
    await t.tap(_button('Turn off'), warnIfMissed: false);
    await t.pump();
    expect(find.bySemanticsLabel(RegExp('^Sending')), findsOneWidget);
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _off), hasLength(1));
    expect(find.byType(SnackBar), findsNothing);
    expect(
      find.text("Your 10 hours of tennis doesn't renew automatically."),
      findsOneWidget,
    );
    expect(_button('Turn on'), findsOneWidget);
  });

  testPhone('Turn off on a screen read before it renewed: the bar says what '
      'was charged', (t) async {
    const said =
        "Your 10 hours of tennis won't renew again. It had already renewed on "
        'Wed 30 Dec: S\$750 was charged to your card.';
    await _onPackages(
      t,
      _app(
        reply: (o) => o.path == _off
            ? jsonReply(200, {
                'notice': said,
                'renewed': true,
                'screen': _isOff,
              })
            : null,
      ),
    );
    await _tap(t, _button('Turn off'));
    expect(find.widgetWithText(SnackBar, said), findsOneWidget);
    expect(_button('Turn on'), findsOneWidget);
  });

  testPhone('Turn on with credit left sends at once, asking nothing', (
    t,
  ) async {
    final app = await _onPackages(t, _app(screen: () => _isOff));
    // Turning it on is the main button; turning it off a quieter one.
    expect(find.widgetWithText(FilledButton, 'Turn on'), findsOneWidget);
    await _tap(t, _button('Turn on'));
    expect(_sheet, findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Turn off'), findsOneWidget);
    expect(app.requestsTo('POST', _on), hasLength(1));
    expect(
      find.text('Your 10 hours of tennis renews automatically.'),
      findsOneWidget,
    );
  });

  testPhone('a package used up names the price on its button, asks first, and '
      'sends that price; Not now sends nothing', (t) async {
    final app = await _onPackages(t, _app(screen: () => _usedUp));
    expect(find.text(_buysNow), findsOneWidget);

    await _tap(t, _button(_pay));
    expect(_inSheet(find.text('$_pay?')), findsOneWidget);
    expect(_inSheet(find.text(_buysNow)), findsOneWidget);
    expect(find.text('Keep it'), findsNothing);
    await _tap(t, _inSheet(find.text('Not now')));
    expect(_sheet, findsNothing);
    expect(app.requestsTo('POST', _on), isEmpty);

    await _tap(t, _button(_pay));
    final sure = _inSheet(_button(_pay));
    await t.tap(sure);
    await t.tap(sure, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _on).single.data, {
      'shown_cents': 95500,
      'shown': 'soon95500',
    });
    // Money was taken, so the bar says it too.
    expect(
      find.widgetWithText(
        SnackBar,
        'Your 10 hours of tennis renews automatically.',
      ),
      findsOneWidget,
    );
  });

  testPhone('credit used up since the screen was read buys nothing: the price '
      'is said, then asked', (t) async {
    var usedUp = false;
    final app = await _onPackages(
      t,
      _app(
        screen: () => usedUp ? _usedUp : _isOff,
        reply: (o) {
          if (o.method != 'POST') return null;
          usedUp = true;
          return errorReply(409, 'renew_price_not_shown');
        },
      ),
    );
    await _tap(t, _button('Turn on'));
    expect(app.requestsTo('POST', _on).single.data, isEmpty);
    expect(find.text('test message for renew_price_not_shown'), findsOneWidget);
    expect(find.text(_buysNow), findsOneWidget);
    expect(_button(_pay), findsOneWidget);
  });

  for (final lost in [false, true]) {
    testPhone('the package bought by turning it on is read a little later'
        '${lost ? ', also when the answer was lost' : ''}', (t) async {
      var bought = false;
      var on = false;
      final coach = (_screen['coaches'] as List).first as Map<String, dynamic>;
      await _onPackages(
        t,
        _app(
          screen: () => bought
              ? {
                  ..._screen,
                  'coaches': [
                    {
                      ...coach,
                      'credit_lines': ['20 h of tennis credit'],
                    },
                  ],
                }
              : on
              ? _screen
              : _usedUp,
          reply: (o) {
            if (o.method != 'POST') return null;
            on = true;
            return lost ? errorReply(500, 'server_error') : null;
          },
        ),
      );
      await _tap(t, _button(_pay));
      await _tap(t, _inSheet(_button(_pay)));
      expect(_button('Turn off'), findsOneWidget);
      bought = true;
      expect(find.text('20 h of tennis credit'), findsNothing);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.text('20 h of tennis credit'), findsOneWidget);
    });
  }

  testPhone('a lost answer to Turn off is read again: it is off, and nothing '
      'is refused', (t) async {
    var off = false;
    await _onPackages(
      t,
      _app(
        screen: () => off ? _isOff : _screen,
        reply: (o) {
          if (o.method != 'POST') return null;
          off = true;
          return offline(o);
        },
      ),
    );
    await _tap(t, _button('Turn off'));
    expect(_button('Turn on'), findsOneWidget);
    expect(find.textContaining('Could not reach HiCoach'), findsNothing);
  });

  testPhone('with no connection at all, Turn off says so and stays', (t) async {
    var down = false;
    await _onPackages(t, _app(reply: (o) => down ? offline(o) : null));
    down = true;
    await _tap(t, _button('Turn off'));
    expect(find.textContaining('Could not reach HiCoach'), findsOneWidget);
    expect(_button('Turn off'), findsOneWidget);
    // Pressed again with a connection, it is off and nothing says otherwise.
    down = false;
    await _tap(t, _button('Turn off'));
    expect(_button('Turn on'), findsOneWidget);
    expect(find.textContaining('Could not reach HiCoach'), findsNothing);
  });

  testPhone('a refusal goes when the page is pulled down', (t) async {
    await _onPackages(
      t,
      _app(
        reply: (o) => o.method == 'POST' ? errorReply(429, 'slow_down') : null,
      ),
    );
    await _tap(t, _button('Turn off'));
    expect(find.text('test message for slow_down'), findsOneWidget);
    await t.drag(find.byType(Scrollable).first, const Offset(0, 400));
    await t.pumpAndSettle();
    expect(find.text('test message for slow_down'), findsNothing);
  });

  testPhone('of two packages, the one pressed shows the wait and has the '
      'refusal; the other waits', (t) async {
    final app = await _onPackages(
      t,
      _app(
        screen: () => _two,
        reply: (o) => o.method == 'POST' ? errorReply(429, 'slow_down') : null,
      ),
    );
    Finder of(String id, Finder f) =>
        find.descendant(of: find.byKey(ValueKey('package-$id')), matching: f);
    final answer = slow(app);
    await t.tap(of('golf', find.text('Turn off')));
    await t.pump();
    final spinner = find.byType(CircularProgressIndicator);
    expect(of('golf', spinner), findsOneWidget);
    expect(of(_id, spinner), findsNothing);
    final other = of(_id, find.byType(OutlinedButton));
    expect(t.widget<OutlinedButton>(other).onPressed, isNull);
    await t.tap(other, warnIfMissed: false);
    await t.pump();
    answer();
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _off), isEmpty);
    final said = find.text('test message for slow_down');
    expect(said, findsOneWidget);
    expect(of('golf', said), findsOneWidget);
  });

  testPhone('a screen reader hears which package a button is for, and the '
      "package's line when it changes", (t) async {
    final semantics = t.ensureSemantics();
    await _onPackages(t, _app(screen: () => _two));
    for (final line in [
      'Your 10 hours of tennis renews automatically.',
      'Your 5 hours of golf renews automatically.',
    ]) {
      expect(find.bySemanticsLabel('Turn off: $line'), findsOneWidget);
      expect(
        t.getSemantics(find.text(line)),
        isSemantics(label: line, isLiveRegion: true),
      );
    }
    semantics.dispose();
  });

  testPhone('with no card and payments off, the button does nothing', (
    t,
  ) async {
    await _onPackages(
      t,
      _app(
        screen: () => _with({
          ..._offPackage,
          'button': 'Add a card to turn it on',
          'api_path': null,
          'web_url': null,
        }),
      ),
    );
    final button = _button('Add a card to turn it on');
    expect(t.widget<ButtonStyleButton>(button).onPressed, isNull);
  });

  testPhone('Home is read again after a switch, also when its answer was '
      'lost', (t) async {
    for (final lost in [false, true]) {
      var off = false;
      final app = await _onPackages(
        t,
        _app(
          screen: () => off ? _isOff : _screen,
          reply: (o) {
            if (o.method != 'POST') return null;
            off = true;
            return lost ? errorReply(500, 'server_error') : null;
          },
        ),
      );
      int reads() => app.requestsTo('GET', '/api/v1/student/home').length;
      final before = reads();
      await _tap(t, _button('Turn off'));
      expect(_button('Turn on'), findsOneWidget);
      await _tap(t, find.byTooltip('Back'));
      expect(reads(), before + 1, reason: lost ? 'lost' : 'answered');
    }
  });

  group('left before the answer', () {
    const offLine = "Your 10 hours of tennis doesn't renew automatically.";
    for (final (name, answer, said) in [
      (
        'turned off is told',
        () => jsonReply(200, {'notice': 'It is off.', 'screen': _isOff}),
        'It is off.',
      ),
      (
        'refused is told',
        () => errorReply(409, 'refused'),
        'test message for refused',
      ),
      (
        'turned off with the answer lost is read again and told',
        () => errorReply(500, 'server_error'),
        offLine,
      ),
    ]) {
      testPhone(name, (t) async {
        var sent = false;
        final app = await _onPackages(
          t,
          _app(
            screen: () => sent ? _isOff : _screen,
            reply: (o) {
              if (o.method != 'POST') return null;
              sent = true;
              return answer();
            },
          ),
        );
        await answeredAfter(
          t,
          app,
          _button('Turn off'),
          () => goTo(t, app, Routes.studentAccount),
        );
        expect(app.requestsTo('POST', _off), hasLength(1));
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
      });
    }
  });

  testPhone('without a card, the button opens "Your card" in the app', (
    t,
  ) async {
    final sharing = FakeSharing();
    final app = await _onPackages(
      t,
      _app(screen: () => _noCard, sharing: sharing),
    );
    await _tap(t, _button('Add a card to turn it on'));
    expect(_router(app).state.uri.path, Routes.studentCard);
    expect(sharing.opened, isEmpty);
    expect(app.requestsTo('POST', _on), isEmpty);
    // Back from "Your card", the packages are read again: with a card now,
    // the button turns it on.
    expect(app.requestsTo('GET', _path), hasLength(1));
    _router(app).pop();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  testPhone('a card needed meanwhile is refused under the package, with '
      '"Your card"', (t) async {
    final sharing = FakeSharing();
    final app = await _onPackages(
      t,
      _app(
        screen: () => _isOff,
        sharing: sharing,
        reply: (o) => o.method == 'POST'
            ? jsonReply(409, {
                'error': {
                  'code': 'card_needed',
                  'message': 'Add a card to turn it on.',
                  'web_url': _cardPage,
                },
              })
            : null,
      ),
    );
    await _tap(t, _button('Turn on'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('package-$_id')),
        matching: find.text('Add a card to turn it on.'),
      ),
      findsOneWidget,
    );
    await _tap(t, _button('Your card'));
    expect(_router(app).state.uri.path, Routes.studentCard);
    expect(sharing.opened, isEmpty);
    expect(app.requestsTo('GET', _path), hasLength(1));
    _router(app).pop();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _path), hasLength(2));
    expect(find.text('Add a card to turn it on.'), findsNothing);
  });

  for (final status in [404, 409]) {
    testPhone('a package that can\'t renew any more is read again, with the '
        'refusal at the top ($status)', (t) async {
      var closed = false;
      final app = await _onPackages(
        t,
        _app(
          screen: () => closed
              ? {
                  ..._screen,
                  'coaches': <Object>[],
                  'none_line': 'No packages or credit yet',
                }
              : _isOff,
          reply: (o) {
            if (o.method != 'POST') return null;
            closed = true;
            return jsonReply(status, {
              'error': {
                'code': 'package_renew_closed',
                'message': "This package can't renew automatically any more.",
              },
            });
          },
        ),
      );
      await _tap(t, _button('Turn on'));
      expect(
        find.text("This package can't renew automatically any more."),
        findsOneWidget,
      );
      expect(find.text('No packages or credit yet'), findsOneWidget);
      expect(find.text('Open hicoach.app'), findsNothing);
      expect(app.requestsTo('GET', _path), hasLength(2));
    });
  }

  testWidgets('fits 200% text on a 390px phone, with the sheet', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _onPackages(t, _app(screen: () => _usedUp));
    expect(t.takeException(), isNull);
    await _tap(t, _button(_pay));
    expect(t.takeException(), isNull);
    await _tap(t, _inSheet(_button(_pay)));
    expect(app.requestsTo('POST', _on), hasLength(1));
    expect(t.takeException(), isNull);
  });

  testPhone('buttons are at least 48px tall', (t) async {
    await _onPackages(t, _app(screen: () => _usedUp));
    expect(t.getSize(_button(_pay)).height, greaterThanOrEqualTo(48));
  });
}
