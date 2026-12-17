import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../links/links_test.dart' show FakeSharing;

// "Your packages" in the app, on the API's example answer
// (docs/api/examples/student_packages.json). Sat 12 Dec 2026: Lisa bought
// Daniel's 10 hours of tennis for S$955, and it renews automatically. The app
// shows the server's words and posts the package's api_path.

const _path = '/api/v1/student/packages';
const _id = '00000000-0000-4000-8000-000000000501';
const _off = '$_path/$_id/auto_renew_off';
const _on = '$_path/$_id/auto_renew_on';
const _cardPage = 'https://hicoach.app/account/card?return_to=%2Fhome';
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

Map<String, dynamic> get _usedUp =>
    _with({..._offPackage, 'renew_now_line': _buysNow});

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
          'none_line': 'You have no packages or credit yet.',
        },
      ),
    );
    expect(find.text('You have no packages or credit yet.'), findsOneWidget);
    expect(find.text('Turn off'), findsNothing);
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

  testPhone('Turn off, tapped twice while on its way, sends once and shows '
      'the notice and the new screen', (t) async {
    final answer = Completer<void>();
    final app = await _onPackages(t, _app());
    app.adapter.hold = answer.future;
    await t.tap(_button('Turn off'));
    await t.pump();
    await t.tap(_button('Turn off'), warnIfMissed: false);
    await t.pump();
    answer.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _off), hasLength(1));
    expect(
      find.text("Your 10 hours of tennis won't renew automatically."),
      findsOneWidget,
    );
    expect(
      find.text("Your 10 hours of tennis doesn't renew automatically."),
      findsOneWidget,
    );
    expect(_button('Turn on'), findsOneWidget);
  });

  testPhone('Turn on with credit left sends at once, asking nothing', (
    t,
  ) async {
    final app = await _onPackages(t, _app(screen: () => _isOff));
    await _tap(t, _button('Turn on'));
    expect(_sheet, findsNothing);
    expect(app.requestsTo('POST', _on), hasLength(1));
    expect(
      find.text('Your 10 hours of tennis renews automatically.'),
      findsWidgets,
    );
  });

  testPhone('a package used up says it buys the next one now, and Turn on '
      'asks first in those words; Keep it sends nothing', (t) async {
    final app = await _onPackages(t, _app(screen: () => _usedUp));
    expect(find.text(_buysNow), findsOneWidget);

    await _tap(t, _button('Turn on'));
    expect(_inSheet(find.text('Turn on?')), findsOneWidget);
    expect(_inSheet(find.text(_buysNow)), findsOneWidget);
    await _tap(t, _inSheet(find.text('Keep it')));
    expect(_sheet, findsNothing);
    expect(app.requestsTo('POST', _on), isEmpty);

    await _tap(t, _button('Turn on'));
    final sure = _inSheet(_button('Turn on'));
    await t.tap(sure);
    await t.tap(sure, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _on), hasLength(1));
    expect(
      find.text('Your 10 hours of tennis renews automatically.'),
      findsWidgets,
    );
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
  });

  testPhone('a package that can\'t renew any more is read again, with the '
      'refusal at the top', (t) async {
    var closed = false;
    final app = await _onPackages(
      t,
      _app(
        screen: () => closed
            ? {
                ..._screen,
                'coaches': <Object>[],
                'none_line': 'You have no packages or credit yet.',
              }
            : _isOff,
        reply: (o) {
          if (o.method != 'POST') return null;
          closed = true;
          return jsonReply(409, {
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
    expect(find.text('You have no packages or credit yet.'), findsOneWidget);
    expect(find.text('Open hicoach.app'), findsNothing);
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  testWidgets('fits 200% text on a 390px phone, with the sheet', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _onPackages(t, _app(screen: () => _usedUp));
    expect(t.takeException(), isNull);
    await _tap(t, _button('Turn on'));
    expect(t.takeException(), isNull);
    await _tap(t, _inSheet(_button('Turn on')));
    expect(app.requestsTo('POST', _on), hasLength(1));
    expect(t.takeException(), isNull);
  });

  testPhone('buttons are at least 48px tall', (t) async {
    await _onPackages(t, _app(screen: () => _usedUp));
    expect(t.getSize(_button('Turn on')).height, greaterThanOrEqualTo(48));
  });
}
