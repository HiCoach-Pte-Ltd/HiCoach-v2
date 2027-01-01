import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:hi_coach/features/packages/package_form_screen.dart'
    show packageLiveDelay;
import 'package:hi_coach/features/packages/package_models.dart';
import 'package:material_ui/material_ui.dart'
    show Scrollable, Size, TextField, ValueKey;

import '../../support/button_look.dart';
import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/focus_ring.dart';
import '../../support/parse_example.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

const _package = '0b9d3c0e-6f0e-4d0b-9a55-6a1f4f1c2d10';
const _list = '/api/v1/coach/packages';
const _tennis = '5f2c8a4e-1b7d-4c3a-8e9f-2d6b7a1c0e45';
const _padel = '2d4f6a8c-0e1b-4c3d-9a5f-7b8c9d0e1f22';

/// The preview example: 10 hours for S\$750, and the price to charge to
/// receive S\$750.
Map<String, dynamic> _preview([Map<String, dynamic> changes = const {}]) => {
  ...readExample('coach_package_preview')! as Map<String, dynamic>,
  ...changes,
};

/// What the example says the coach receives, in the API's words.
String get _receives => _preview()['receive_line'] as String;

/// What the preview sends when the suggested price would pass the most the
/// package can cost.
const _nothingSuggested = {
  'advice_line': null,
  'suggested_cents': null,
  'use_label': null,
};

const _waitingLink = '7c1e5f0a-2b3d-4e6f-8a9b-0c1d2e3f4a5b';
const _boughtLink = '9d2f6a1b-3c4e-4f70-9b0c-1d2e3f4a5b6c';

Map<String, dynamic> get _example =>
    readExample('coach_packages')! as Map<String, dynamic>;

/// The example's links: one not bought yet, one bought.
List<Object?> get _links => _example['links'] as List<Object?>;

/// The packages example with no links sent, and [changes] on top.
Map<String, dynamic> packagesWith([Map<String, dynamic> changes = const {}]) =>
    {..._example, 'links': <Object?>[], ...changes};

/// Lisa Moh, who pays for Chloe, and Marcus Tan, who pays for himself.
const _students = {
  'students': [
    {
      'learner_id': 'l1',
      'payer_id': 'p1',
      'name': 'Lisa Moh',
      'learner_name': 'Chloe',
      'line': 'Parent of Chloe',
      'for_child': true,
    },
    {
      'learner_id': 'l2',
      'payer_id': 'p2',
      'name': 'Marcus Tan',
      'learner_name': 'Marcus Tan',
      'line': null,
      'for_child': false,
    },
  ],
};

/// The price typed, as the API answers it.
Map<String, Object?> _asTyped(RequestOptions o) => {
  if (o.queryParameters['price_cents'] case final String cents)
    'price_cents': int.parse(cents),
};

/// Records what the app asked to copy, open or share.
class _FakeSharing implements Sharing {
  @override
  dynamic noSuchMethod(Invocation _) => throw UnimplementedError();

  final copied = <String>[];
  final opened = <Uri>[];
  final shared = <String>[];

  @override
  Future<void> copy(String text) async => copied.add(text);

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }

  @override
  Future<void> share(
    String text, {
    required Object origin,
    String? subject,
  }) async => shared.add(text);
}

/// A signed-in coach: the examples answer, and any of [replies] (by method
/// and path) answers instead. [sharing] stands in for the phone's apps.
TestApp packagesApp({
  Map<(String, String), FutureOr<ResponseBody> Function(RequestOptions)>
      replies =
      const {},
  Sharing? sharing,
  bool web = false,
}) => TestApp(
  token: 'tok',
  web: web,
  now: _saturdayMorning,
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  reply: (o) {
    final own = replies[(o.method, o.path)];
    if (own != null) return own(o);
    return switch ((o.method, o.path)) {
      (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
      ('GET', '/api/v1/coach/home') => jsonReply(
        200,
        readExample('coach_home'),
      ),
      ('GET', '/api/v1/coach/requests') => jsonReply(200, {
        'requests': <Object?>[],
      }),
      ('GET', '/api/v1/coach/setup') => jsonReply(
        200,
        readExample('coach_setup'),
      ),
      ('GET', '/api/v1/coach/packages') => jsonReply(200, packagesWith()),
      ('GET', '/api/v1/coach/students') => jsonReply(200, _students),
      ('GET', '/api/v1/coach/lesson_links/check') => jsonReply(200, {
        'refusal': null,
        'warnings': <Object?>[],
        'price': r'S$80',
        'price_line': 'No travel fee for this place.',
        'hourly_rate_cents': 8000,
        'usual_hourly_rate_cents': 8000,
      }),
      ('POST', '/api/v1/coach/package_links') => jsonReply(
        201,
        readExample('coach_package_link'),
      ),
      ('DELETE', '/api/v1/coach/package_links/$_waitingLink') => jsonReply(
        200,
        packagesWith({
          'links': [_links.last],
        }),
      ),
      ('GET', '/api/v1/coach/packages/preview') => jsonReply(
        200,
        _preview(_asTyped(o)),
      ),
      ('POST', '/api/v1/coach/packages') => jsonReply(201, packagesWith()),
      ('PATCH', '/api/v1/coach/packages/$_package') => jsonReply(
        200,
        packagesWith(),
      ),
      ('DELETE', '/api/v1/coach/packages/$_package') => jsonReply(
        200,
        packagesWith({'packages': <Object?>[]}),
      ),
      _ => errorReply(404, 'not_found'),
    };
  },
);

/// Opens Packages over Home.
Future<void> openPackages(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.settingsPackages);
  await t.pumpAndSettle();
}

/// Opens the form for a new package.
Future<void> openNew(WidgetTester t, TestApp app) async {
  await openPackages(t, app);
  await t.tap(find.text('Add a package'));
  await t.pumpAndSettle();
}

/// Opens the example's package to change.
Future<void> openSaved(WidgetTester t, TestApp app) async {
  await openPackages(t, app);
  await t.tap(find.byKey(const ValueKey('package-$_package')));
  await t.pumpAndSettle();
}

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

Finder box(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

Future<void> tapKey(WidgetTester t, String key) async {
  await t.tap(find.byKey(ValueKey(key)));
  await t.pumpAndSettle();
}

Future<void> tapText(WidgetTester t, String text) async {
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

Iterable<RequestOptions> previews(TestApp app) =>
    app.requestsTo('GET', '/api/v1/coach/packages/preview');

void main() {
  test('the examples parse', () {
    final all = CoachPackages.fromJson(packagesWith());
    final p = all.packages.single;
    expect(p.title, '10 hours of tennis');
    expect([p.hours, p.priceCents, p.expiryWeeks], [10, 75000, 52]);
    expect([p.paused, p.upfront], [false, false]);
    expect(all.find(_package), same(p));
    expect(all.find('nope'), isNull);
    expect(all.sports.single.hourlyRateCents, 8000);
    expect(all.hoursChoices, [5, 10, 20]);
    expect([all.expiryWeeks, all.upfrontAllowed], [52, false]);
    expect(all.upfrontLine, startsWith('Paid upfront opens once'));
    expect(all.links, isEmpty);

    final links = CoachPackages.fromJson(_example).links;
    expect(links.map((l) => l.id), [_waitingLink, _boughtLink]);
    expect(links.map((l) => l.student), ['New student', 'Lisa Moh, for Chloe']);
    expect(links.map((l) => l.bought), [false, true]);
    expect(links.first.line, 'Sent Sat 12 Dec, 9:00 am · not bought yet');
    expect(links.first.share!.shown, 'hicoach.app/p/K7QM4-XP2RD');
    expect(links.last.share, isNull);
    final sent = PackageLinkSent.fromJson(
      (readExample('coach_package_link')! as Map<String, dynamic>)['link']
          as Map<String, dynamic>,
    );
    expect([sent.student, sent.status], ['Lisa Moh, for Chloe', 'waiting']);

    expect(PackagePreview.fromJson(_preview()).receiveLine, _receives);
    final suggestion = PackagePreview.fromJson(_preview()).suggestion!;
    expect(suggestion.cents, 78400);
    expect(suggestion.useLabel, 'Use S\$784');
    expect(
      PackagePreview.fromJson(_preview(_nothingSuggested)).suggestion,
      isNull,
    );

    expect(
      () => CoachPackages.fromJson(
        packagesWith({
          'hours_choices': ['5'],
        }),
      ),
      throwsFormatException,
    );
  });

  test('what the coach types becomes hours, weeks and cents', () {
    expect(parsePackageHours(' 12 '), 12);
    expect(parsePackageHours('2'), 2);
    expect(parsePackageHours('100'), 100);
    for (final bad in ['1', '101', '2.5', 'ten', '']) {
      expect(parsePackageHours(bad), isNull, reason: bad);
    }
    expect(parsePackageWeeks('52'), 52);
    expect(parsePackageWeeks('3'), isNull);
    expect(parsePackageWeeks('105'), isNull);

    expect(parsePackagePriceCents('750', 10), 75000);
    expect(parsePackagePriceCents('S\$1,000', 10), 100000);
    expect(parsePackagePriceCents('955.5', 10), 95550);
    expect(parsePackagePriceCents('10000', 10), 1000000);
    // The least a package can cost is its own fee: the API refuses less.
    expect(parsePackagePriceCents('0.50', 10), 50);
    for (final bad in ['10000.01', '75o', '', '7.505']) {
      expect(parsePackagePriceCents(bad, 10), isNull, reason: bad);
    }
    expect(parsePackagePriceCents('2000.01', 2), isNull);
  });

  testPhone('the form opened by its own address goes to the list once saved', (
    t,
  ) async {
    final app = packagesApp();
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.packageNew);
    await t.pumpAndSettle();
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await tapText(t, 'Add package');
    expect(app.requestsTo('POST', '/api/v1/coach/packages'), hasLength(1));
    expect(find.text('Add package'), findsNothing);
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('Packages lists each package with its lines', (t) async {
    final app = packagesApp();
    await openPackages(t, app);
    expect(find.text('10 hours of tennis'), findsOneWidget);
    expect(
      find.text(
        'S\$750 · S\$75 an hour, S\$5 less than your rate\n'
        'Credit lasts 52 weeks · Paid per lesson',
      ),
      findsOneWidget,
    );
    expect(find.text('Paused'), findsNothing);
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('a paused package says so', (t) async {
    final one = {
      ...(packagesWith()['packages'] as List).single as Map<String, dynamic>,
      'status': 'paused',
    };
    await openPackages(
      t,
      packagesApp(
        replies: {
          ('GET', '/api/v1/coach/packages'): (_) => jsonReply(
            200,
            packagesWith({
              'packages': [one],
            }),
          ),
        },
      ),
    );
    expect(find.text('Paused'), findsOneWidget);
  });

  testPhone('no packages yet', (t) async {
    await openPackages(
      t,
      packagesApp(
        replies: {
          ('GET', '/api/v1/coach/packages'): (_) =>
              jsonReply(200, packagesWith({'packages': <Object?>[]})),
        },
      ),
    );
    expect(
      find.widgetWithText(HcEmptyStateCard, 'No packages yet'),
      findsOneWidget,
    );
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('a coach with no sport is sent to add one first', (t) async {
    await openPackages(
      t,
      packagesApp(
        replies: {
          ('GET', '/api/v1/coach/packages'): (_) => jsonReply(
            200,
            packagesWith({'packages': <Object?>[], 'sports': <Object?>[]}),
          ),
        },
      ),
    );
    expect(
      find.widgetWithText(
        HcEmptyStateCard,
        'Add the sport you teach first, then its packages.',
      ),
      findsOneWidget,
    );
    expect(find.text('Add a package'), findsNothing);
    await t.tap(find.text('Add your sport'));
    await t.pumpAndSettle();
    expect(find.text('What do you teach?'), findsOneWidget);
  });

  testPhone(
    'adding a package: what it says shows as the coach types, and one press '
    'adds it',
    (t) async {
      final app = packagesApp();
      await openNew(t, app);
      expect(find.text('New package'), findsOneWidget);
      // One sport: nothing to choose.
      expect(
        find.byKey(const ValueKey('package-sport-$_tennis')),
        findsNothing,
      );
      expect(t.widget<TextField>(box('package-weeks')).controller!.text, '52');

      await tapKey(t, 'package-hours-10');
      await t.enterText(box('package-price'), '750');
      await t.pumpAndSettle(packageLiveDelay);
      expect(previews(app).single.queryParameters, {
        'sport_id': _tennis,
        'hours': '10',
        'price_cents': '75000',
        'expiry_weeks': '52',
        'payout': 'per_lesson',
      });
      expect(
        find.text(r'S$750 · S$75 an hour, S$5 less than your rate'),
        findsOneWidget,
      );
      expect(find.text(_receives), findsOneWidget);
      expect(find.text(r'To receive S$750, charge S$784.'), findsOneWidget);

      await tapText(t, 'Add package');
      expect(previews(app), hasLength(1));
      expect(app.requestsTo('POST', '/api/v1/coach/packages').single.data, {
        'sport_id': _tennis,
        'hours': 10,
        'price_cents': 75000,
        'expiry_weeks': 52,
        'payout': 'per_lesson',
        'shown': '75000',
      });
      // Back on the list.
      expect(find.text('Add a package'), findsOneWidget);
      expect(find.text('New package'), findsNothing);
    },
  );

  testPhone('a package whose answer is lost is made once', (t) async {
    var made = false;
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages'): (_) => jsonReply(
          200,
          made ? packagesWith() : packagesWith({'packages': <Object?>[]}),
        ),
        ('POST', '/api/v1/coach/packages'): (o) {
          made = true;
          return noAnswer(o);
        },
      },
    );
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await tapText(t, 'Add package');
    expect(app.requestsTo('POST', '/api/v1/coach/packages'), hasLength(1));
    // Back on the list, with it.
    expect(find.text('New package'), findsNothing);
    expect(find.text('10 hours of tennis'), findsOneWidget);
  });

  testPhone('a package link whose answer is lost is made once, and can be '
      'shared', (t) async {
    var made = false;
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages'): (_) => jsonReply(
          200,
          packagesWith({
            'links': [if (made) _links.first],
          }),
        ),
        ('POST', '/api/v1/coach/package_links'): (o) {
          made = true;
          return noAnswer(o);
        },
      },
    );
    await openPackages(t, app);
    await tapKey(t, 'packages-send');
    await tapKey(t, 'send-student-l1');
    await tapKey(t, 'send-package');
    expect(app.requestsTo('POST', '/api/v1/coach/package_links'), hasLength(1));
    expect(find.text('10 hours of tennis with Daniel Reyes'), findsOneWidget);
  });

  testPhone('with the keyboard, Enter on Add package adds it once, and the '
      "list takes the form's place in the browser's history", (t) async {
    final told = browserHistory(t);
    final app = packagesApp(web: true);
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await t.pumpAndSettle();
    while (focusedWords() != 'Add package') {
      await pressTab(t);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _list), hasLength(1));
    expect(find.text('New package'), findsNothing);
    expect(told.last, (Routes.settingsPackages, true));
  });

  testPhone('a price typed over while its lines were on their way is checked '
      'itself before it is added', (t) async {
    final gate = Completer<void>();
    final app = packagesApp(
      replies: {
        ('GET', '$_list/preview'): (o) async {
          await gate.future;
          return jsonReply(
            200,
            _preview({..._nothingSuggested, ..._asTyped(o)}),
          );
        },
      },
    );
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await t.pump(packageLiveDelay);
    await t.enterText(box('package-price'), '900');
    gate.complete();
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(previews(app), hasLength(1));
    await tapText(t, 'Add package');
    final sent = app.adapter.requests;
    final added = app.requestsTo('POST', _list).single;
    expect((added.data as Map)['price_cents'], 90000);
    final checked = previews(app).last;
    expect(checked.queryParameters['price_cents'], '90000');
    expect(sent.indexOf(checked), lessThan(sent.indexOf(added)));
  });

  testPhone('a discount pressed before its price is there shows the price, and '
      'one more press adds it', (t) async {
    final app = packagesApp(
      replies: {
        ('GET', '$_list/preview'): (_) => jsonReply(
          200,
          _preview({..._nothingSuggested, 'price_cents': 72000}),
        ),
      },
    );
    t.view.physicalSize = const Size(390, 700);
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-discount'), '10');
    await t.pump();
    await tapText(t, 'Add package');
    expect(app.requestsTo('POST', _list), isEmpty);
    expect(t.widget<TextField>(box('package-price')).controller!.text, '720');
    expect(
      find
          .text(
            'The price is S\$720. Nothing is saved yet. Press again to save it.',
          )
          .hitTestable(),
      findsOneWidget,
    );
    await tapText(t, 'Add package');
    expect(app.requestsTo('POST', _list), hasLength(1));
  });

  testPhone('a price changed on another phone is shown before other changes '
      'are saved', (t) async {
    final app = packagesApp(
      replies: {
        ('GET', '$_list/preview'): (_) => jsonReply(
          200,
          _preview({..._nothingSuggested, 'price_cents': 90000}),
        ),
      },
    );
    await openSaved(t, app);
    await t.enterText(box('package-weeks'), '30');
    await tapText(t, 'Save changes');
    expect(app.requestsTo('PATCH', '$_list/$_package'), isEmpty);
    expect(t.widget<TextField>(box('package-price')).controller!.text, '900');
    expect(find.textContaining('The price is S\$900.'), findsOneWidget);
    await tapText(t, 'Save changes');
    expect(app.requestsTo('PATCH', '$_list/$_package'), hasLength(1));
  });

  // Joshua, 20 Dec 2026: "a small line below the input box".
  testPhone('the line under the price says what the coach receives as they '
      'type, and "Working out" while it is on its way', (t) async {
    final answer = Completer<ResponseBody>();
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages/preview'): (_) => answer.future,
      },
    );
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await t.pump();
    // Nothing is asked while the coach is still typing.
    expect(previews(app), isEmpty);
    await t.pump(packageLiveDelay);
    expect(previews(app).single.queryParameters['price_cents'], '75000');
    expect(find.text('Working out what you receive…'), findsOneWidget);

    answer.complete(jsonReply(200, _preview()));
    await t.pumpAndSettle();
    expect(find.text('Working out what you receive…'), findsNothing);
    expect(find.text(_receives), findsOneWidget);
  });

  testPhone('what the coach receives for a price typed over stays away', (
    t,
  ) async {
    final answers = <Object?, Completer<ResponseBody>>{};
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages/preview'): (o) =>
            (answers[o.queryParameters['price_cents']] = Completer()).future,
      },
    );
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    for (final price in ['750', '700']) {
      await t.enterText(box('package-price'), price);
      await t.pump(packageLiveDelay);
    }
    // The older question is answered last.
    for (final (cents, line) in [
      ('70000', r'You receive for S$700.'),
      ('75000', r'You receive for S$750.'),
    ]) {
      answers[cents]!.complete(
        jsonReply(200, _preview({'receive_line': line})),
      );
      await t.pumpAndSettle();
    }
    expect(find.text(r'You receive for S$700.'), findsOneWidget);
    expect(find.text(r'You receive for S$750.'), findsNothing);
  });

  // Joshua, 20 Dec 2026: a percentage off the hourly rate times the hours.
  testPhone('a discount sets the price, which the API works out, and is sent '
      'in its place', (t) async {
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages/preview'): (o) => jsonReply(
          200,
          _preview({
            ..._nothingSuggested,
            'price_cents': 72000,
            'discount_percent': 10,
            'discount_line':
                r'10% off S$800 (10 hours at your S$80 rate). It follows your '
                'rate if you change it.',
            'receive_line': r'You receive S$688.58 after the S$31.42 fee.',
          }),
        ),
      },
    );
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-discount'), '10');
    await t.pumpAndSettle(packageLiveDelay);
    expect(previews(app).last.queryParameters, {
      'sport_id': _tennis,
      'hours': '10',
      'discount_percent': '10',
      'expiry_weeks': '52',
      'payout': 'per_lesson',
    });
    final price = t.widget<TextField>(box('package-price'));
    expect(price.controller!.text, '720');
    expect(price.enabled, isFalse);
    expect(find.textContaining(r'10% off S$800'), findsOneWidget);
    expect(
      find.text(r'You receive S$688.58 after the S$31.42 fee.'),
      findsOneWidget,
    );

    await tapText(t, 'Add package');
    expect(app.requestsTo('POST', '/api/v1/coach/packages').single.data, {
      'sport_id': _tennis,
      'hours': 10,
      'discount_percent': 10,
      'expiry_weeks': 52,
      'payout': 'per_lesson',
      'shown': '75000',
    });
  });

  testPhone('a price that has changed since it was read is shown, and one more '
      'press saves it', (t) async {
    var price = 72000;
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages/preview'): (_) => jsonReply(
          200,
          _preview({
            ..._nothingSuggested,
            'price_cents': price,
            'price_line': 'price line $price',
            'shown': '$price',
          }),
        ),
        ('POST', '/api/v1/coach/packages'): (o) {
          if ((o.data as Map)['shown'] == '108000') {
            return jsonReply(201, readExample('coach_packages'));
          }
          price = 108000;
          return errorReply(409, 'shown_changed');
        },
      },
    );
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-discount'), '10');
    await t.pumpAndSettle(packageLiveDelay);
    await tapText(t, 'Add package');
    expect(find.text('test message for shown_changed'), findsOneWidget);
    expect(find.text('price line 108000'), findsOneWidget);
    await tapText(t, 'Add package');
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('a discount that can\'t be is not sent', (t) async {
    final app = packagesApp();
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-discount'), '100');
    await tapText(t, 'Add package');
    expect(find.text('Type a whole number from 1 to 99.'), findsOneWidget);
    expect(previews(app), isEmpty);
  });

  testPhone('the price to charge is suggested; Use takes it and asks '
      'again', (t) async {
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages/preview'): (o) => jsonReply(
          200,
          _preview(
            o.queryParameters['price_cents'] == '75000'
                ? const {}
                : _nothingSuggested,
          ),
        ),
      },
    );
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await t.pumpAndSettle(packageLiveDelay);
    expect(find.text('To receive S\$750, charge S\$784.'), findsOneWidget);

    await tapText(t, 'Use S\$784');
    expect(t.widget<TextField>(box('package-price')).controller!.text, '784');
    expect(previews(app).last.queryParameters['price_cents'], '78400');
    // Nothing is suggested for S$784 here, so there is no button.
    expect(find.textContaining('Use S'), findsNothing);
  });

  testPhone('changing anything asks again', (t) async {
    final app = packagesApp();
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await t.pumpAndSettle(packageLiveDelay);
    await t.enterText(box('package-weeks'), '26');
    await t.pumpAndSettle(packageLiveDelay);
    expect(previews(app).last.queryParameters['expiry_weeks'], '26');
    await tapKey(t, 'package-hours-5');
    await t.pumpAndSettle(packageLiveDelay);
    expect(previews(app).last.queryParameters['hours'], '5');
    expect(previews(app), hasLength(3));
  });

  testPhone('hours, a price or weeks that can\'t be are not sent', (t) async {
    final app = packagesApp();
    await openNew(t, app);
    await t.enterText(box('package-price'), '750');
    await tapText(t, 'Add package');
    expect(find.text('Choose how many hours.'), findsOneWidget);

    await tapKey(t, 'package-hours-other');
    await t.enterText(box('package-hours-box'), '1');
    await tapText(t, 'Add package');
    expect(
      find.text('Type a whole number of hours, 2 to 100.'),
      findsOneWidget,
    );

    await t.enterText(box('package-hours-box'), '12');
    await t.enterText(box('package-price'), '12000.01');
    await t.enterText(box('package-weeks'), '2');
    await tapText(t, 'Add package');
    expect(find.text('Type a price up to S\$12,000.'), findsOneWidget);
    expect(
      find.text('Type a whole number of weeks, 4 to 104.'),
      findsOneWidget,
    );
    expect(previews(app), isEmpty);

    await t.enterText(box('package-price'), '1000');
    await t.enterText(box('package-weeks'), '40');
    await tapText(t, 'Add package');
    expect(previews(app).last.queryParameters, {
      'sport_id': _tennis,
      'hours': '12',
      'price_cents': '100000',
      'expiry_weeks': '40',
      'payout': 'per_lesson',
    });
  });

  testPhone('Paid upfront stays closed, with the reason, until it is allowed', (
    t,
  ) async {
    final sharing = _FakeSharing();
    final app = packagesApp(sharing: sharing);
    await openNew(t, app);
    expect(find.textContaining('Paid upfront opens once'), findsOneWidget);
    expect(find.textContaining('on a short video call'), findsOneWidget);
    await tapKey(t, 'get-checked');
    expect(sharing.opened.single.path, '/6597375966');
    await tapKey(t, 'package-hours-5');
    await t.enterText(box('package-price'), '400');
    await tapKey(t, 'payout-upfront');
    await tapText(t, 'Add package');
    expect(previews(app).last.queryParameters['payout'], 'per_lesson');
  });

  testPhone('a coach who may be paid upfront, teaching two sports', (t) async {
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages'): (_) => jsonReply(
          200,
          packagesWith({
            'upfront_allowed': true,
            'upfront_line': null,
            'sports': [
              {
                'sport_id': _tennis,
                'name': 'Tennis',
                'hourly_rate_cents': 8000,
              },
              {'sport_id': _padel, 'name': 'Padel', 'hourly_rate_cents': null},
            ],
          }),
        ),
      },
    );
    await openNew(t, app);
    expect(find.textContaining('Paid upfront opens once'), findsNothing);
    await tapKey(t, 'package-hours-20');
    await t.enterText(box('package-price'), '1500');
    await tapKey(t, 'payout-upfront');
    await tapText(t, 'Add package');
    expect(find.text('Choose the sport.'), findsOneWidget);
    expect(previews(app), isEmpty);

    await tapKey(t, 'package-sport-$_padel');
    await tapText(t, 'Add package');
    expect(previews(app).last.queryParameters, {
      'sport_id': _padel,
      'hours': '20',
      'price_cents': '150000',
      'expiry_weeks': '52',
      'payout': 'upfront',
    });
  });

  testPhone('what the API refuses is shown in its words', (t) async {
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages/preview'): (_) =>
            errorReply(422, 'package_price'),
      },
    );
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await tapText(t, 'Add package');
    expect(find.text('test message for package_price'), findsOneWidget);
    expect(app.requestsTo('POST', _list), isEmpty);
  });

  testPhone('a refusal far down the form comes into view', (t) async {
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages/preview'): (_) =>
            errorReply(422, 'package_price'),
      },
    );
    t.view.physicalSize = const Size(390, 600);
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    // Back at the top of the form, with the button under it.
    await t.drag(find.byType(Scrollable).first, const Offset(0, 2000));
    await t.pumpAndSettle();
    await t.tap(find.text('Add package'));
    await t.pumpAndSettle();
    final said = find.text('test message for package_price');
    expect(said.hitTestable(), findsOneWidget);
  });

  testPhone('changing a package sends what was changed', (t) async {
    final app = packagesApp();
    await openSaved(t, app);
    // Its sport and hours are fixed: only the rest can be typed.
    expect(find.byKey(const ValueKey('package-hours-10')), findsNothing);
    expect(t.widget<TextField>(box('package-price')).controller!.text, '750');
    expect(t.widget<TextField>(box('package-weeks')).controller!.text, '52');

    await t.enterText(box('package-price'), '700');
    await tapText(t, 'Save changes');
    expect(previews(app).last.queryParameters, {
      'id': _package,
      'price_cents': '70000',
    });
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/packages/$_package').single.data,
      // Not the weeks: another phone may have changed them since.
      {'price_cents': 70000, 'shown': '75000'},
    );
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('Save changes with nothing changed goes back, with nothing sent', (
    t,
  ) async {
    final app = packagesApp();
    await openSaved(t, app);
    await tapText(t, 'Save changes');
    expect(app.requestsTo('PATCH', '$_list/$_package'), isEmpty);
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('after a lost answer the old price typed again is sent', (t) async {
    final app = packagesApp(
      replies: {('PATCH', '/api/v1/coach/packages/$_package'): noAnswer},
    );
    await openSaved(t, app);
    for (final price in ['700', '750']) {
      await t.enterText(box('package-price'), price);
      await t.pump();
      await tapText(t, 'Save changes');
    }
    // S$700 may be saved, so S$750 is a change again.
    expect(
      app
          .requestsTo('PATCH', '/api/v1/coach/packages/$_package')
          .map((r) => (r.data as Map)['price_cents']),
      [70000, 75000],
    );
  });

  testPhone('pausing a package', (t) async {
    final app = packagesApp();
    await openSaved(t, app);
    expect(
      find.textContaining(
        'If the price goes up or the credit lasts shorter, those students are '
        'asked first.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Pausing stops new purchases, and packages that renew',
      ),
      findsOneWidget,
    );
    await tapText(t, 'Pause this package');
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/packages/$_package').single.data,
      {'status': 'paused'},
    );
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('while renewals are off, nothing says that packages renew', (
    t,
  ) async {
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages'): (_) =>
            jsonReply(200, packagesWith({'renewals_on': false})),
      },
    );
    await openSaved(t, app);
    expect(
      find.text(
        'A change is for students who buy from now on. Credit already bought '
        'stays as it is.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Pausing stops new purchases. You can put it back any time.'),
      findsOneWidget,
    );
    await tapText(t, 'Delete this package');
    expect(
      find.text(
        'No one can buy 10 hours of tennis again. Students who already bought '
        'it keep their credit.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('renew'), findsNothing);
  });

  testPhone('a package deleted on another phone says so once pressed', (
    t,
  ) async {
    var gone = false;
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages'): (_) => jsonReply(
          200,
          gone ? packagesWith({'packages': <Object?>[]}) : packagesWith({}),
        ),
        ('PATCH', '/api/v1/coach/packages/$_package'): (_) =>
            errorReply(404, 'not_found'),
      },
    );
    await openSaved(t, app);
    gone = true;
    await tapKey(t, 'package-pause');
    expect(
      find.text("This package isn't on your list any more."),
      findsOneWidget,
    );
  });

  testPhone('a link bought through meanwhile shows that after the refusal', (
    t,
  ) async {
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages'): (_) =>
            jsonReply(200, packagesWith({'links': _links})),
        ('DELETE', '/api/v1/coach/package_links/$_waitingLink'): (_) =>
            errorReply(409, 'package_link_used'),
      },
    );
    await openPackages(t, app);
    final reads = app.requestsTo('GET', '/api/v1/coach/packages').length;
    await tapKey(t, 'package-link-$_waitingLink');
    await tapText(t, 'Cancel this link');
    await tapText(t, 'Cancel link');
    expect(find.text('test message for package_link_used'), findsOneWidget);
    expect(
      app.requestsTo('GET', '/api/v1/coach/packages'),
      hasLength(reads + 1),
    );
  });

  testPhone('deleting a package asks first', (t) async {
    final app = packagesApp();
    await openSaved(t, app);
    await tapText(t, 'Delete this package');
    expect(find.text('Delete this package?'), findsOneWidget);
    expectWayOut(t, 'Keep it');
    expectDangerButton(t, 'Delete');
    expect(find.textContaining('it stops renewing by itself'), findsOneWidget);
    await tapText(t, 'Keep it');
    expect(
      app.requestsTo('DELETE', '/api/v1/coach/packages/$_package'),
      isEmpty,
    );

    await tapText(t, 'Delete this package');
    await tapText(t, 'Delete');
    expect(
      app.requestsTo('DELETE', '/api/v1/coach/packages/$_package'),
      hasLength(1),
    );
    expect(
      find.widgetWithText(HcEmptyStateCard, 'No packages yet'),
      findsOneWidget,
    );
  });

  testPhone('Settings opens Packages', (t) async {
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/settings'): (_) =>
            jsonReply(200, readExample('coach_settings')),
        ('GET', '/api/v1/coach/weekly_hours'): (_) =>
            jsonReply(200, readExample('coach_weekly_hours')),
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.settings);
    await t.pumpAndSettle();
    await tapKey(t, 'settings-packages');
    expect(find.text('10 hours of tennis'), findsOneWidget);
  });

  testPhone('Send a package: the student, the package, then Share the link', (
    t,
  ) async {
    final sharing = _FakeSharing();
    final app = packagesApp(sharing: sharing);
    await openPackages(t, app);
    expect(find.text('Links sent'), findsNothing);
    await tapKey(t, 'packages-send');
    expect(find.text('Send a package'), findsOneWidget);
    expect(find.text('Lisa Moh · Parent of Chloe'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsOneWidget);
    expect(find.text('New student'), findsOneWidget);
    // The coach's one package is already picked.
    expect(find.text(r'10 hours of tennis · S$750'), findsOneWidget);

    // Nothing is sent until a student is chosen.
    await tapKey(t, 'send-package');
    expect(find.text('Choose the student.'), findsOneWidget);
    expect(app.requestsTo('POST', '/api/v1/coach/package_links'), isEmpty);

    await tapKey(t, 'send-student-l1');
    await tapKey(t, 'send-package');
    expect(app.requestsTo('POST', '/api/v1/coach/package_links').single.data, {
      'package_id': _package,
      'student': {'learner_id': 'l1', 'payer_id': 'p1'},
    });
    // "Share the link" is up, with the message ready.
    expect(find.text('10 hours of tennis with Daniel Reyes'), findsOneWidget);
    expect(find.text('Message to Lisa'), findsOneWidget);
    await tapText(t, 'WhatsApp');
    expect(sharing.opened.single.host, 'wa.me');
    expect(
      sharing.opened.single.queryParameters['text'],
      endsWith('hicoach.app/p/K7QM4-XP2RD'),
    );
    await tapText(t, 'Done');
    // Back on Packages.
    expect(find.text('Send a package'), findsNothing);
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('Send a package says when nobody matches, and when more match '
      'than are shown', (t) async {
    final students = [
      for (var i = 1; i <= 9; i++)
        {
          'learner_id': 'm$i',
          'payer_id': 'm$i',
          'name': 'Student $i',
          'learner_name': 'Student $i',
          'line': null,
          'for_child': false,
        },
    ];
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/students'): (_) =>
            jsonReply(200, {'students': students}),
        ('POST', '/api/v1/coach/students/search'): (o) => jsonReply(200, {
          'students': (o.data as Map)['query'] == '9'
              ? [students.last]
              : <Object?>[],
        }),
      },
    );
    await openPackages(t, app);
    await tapKey(t, 'packages-send');
    expect(
      find.text('Showing the first 8. Search by name to find the rest.'),
      findsOneWidget,
    );
    final search = find.descendant(
      of: find.byKey(const ValueKey('send-student-search')),
      matching: find.byType(TextField),
    );
    await t.enterText(search, 'zoe');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('No student or parent with that name.'), findsOneWidget);
    await t.enterText(search, '9');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('Student 9'), findsOneWidget);
    expect(find.textContaining('Showing the first'), findsNothing);
  });

  group('a coach with more students than the server sends at once', () {
    // The server sends the first 50; Zoe comes after them.
    Map<String, Object?> student(String id, String name) => {
      'learner_id': id,
      'payer_id': 'pay-$id',
      'name': name,
      'learner_name': name,
      'line': null,
      'for_child': false,
    };
    final first = [for (var i = 1; i <= 50; i++) student('m$i', 'Student $i')];
    final zoe = student('zoe', 'Zoe Ang');

    TestApp app({FutureOr<ResponseBody> Function(RequestOptions)? search}) =>
        packagesApp(
          replies: {
            ('GET', '/api/v1/coach/students'): (o) => jsonReply(200, {
              'students': o.queryParameters['payer_id'] == 'pay-zoe'
                  ? [zoe]
                  : first,
            }),
            ('POST', '/api/v1/coach/students/search'): (o) =>
                search?.call(o) ??
                jsonReply(200, {
                  'students': [
                    for (final s in [...first, zoe])
                      if ((s['name']! as String).toLowerCase().contains(
                        (o.data as Map)['query'] as String,
                      ))
                        s,
                  ],
                }),
          },
        );

    Future<void> type(WidgetTester t, String words) async {
      await t.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('send-student-search')),
          matching: find.byType(TextField),
        ),
        words,
      );
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
    }

    testPhone('Send a package finds a student past the first 50', (t) async {
      final it = app();
      await openPackages(t, it);
      await tapKey(t, 'packages-send');
      await type(t, 'zoe');
      expect(find.text('Zoe Ang'), findsOneWidget);
      await tapKey(t, 'send-student-zoe');
      // Another search keeps the one picked, once.
      await type(t, 'student 1');
      expect(find.text('Zoe Ang'), findsOneWidget);
      expect(
        find.text(
          'Showing the first 8. Type more of the name to find the rest.',
        ),
        findsOneWidget,
      );
      await type(t, 'zo');
      expect(find.text('Zoe Ang'), findsOneWidget);
      await tapKey(t, 'send-package');
      expect(it.requestsTo('POST', '/api/v1/coach/package_links').single.data, {
        'package_id': _package,
        'student': {'learner_id': 'zoe', 'payer_id': 'pay-zoe'},
      });
    });

    testPhone('nobody found, then a search that fails can be tried again', (
      t,
    ) async {
      var down = false;
      final it = app(
        search: (o) => down
            ? errorReply(500, 'down')
            : jsonReply(200, {'students': <Object?>[]}),
      );
      await openPackages(t, it);
      await tapKey(t, 'packages-send');
      await type(t, 'qqq');
      expect(find.text('No student or parent with that name.'), findsOneWidget);
      down = true;
      await type(t, 'qq');
      expect(find.text("Couldn't load your students."), findsOneWidget);
      // The words stay, to be changed or tried again.
      expect(find.text('qq'), findsOneWidget);
      down = false;
      await tapText(t, 'Try again');
      expect(find.text("Couldn't load your students."), findsNothing);
      expect(find.text('No student or parent with that name.'), findsOneWidget);
    });

    testPhone('the answer to words since typed over is not shown', (t) async {
      final slow = Completer<void>();
      final it = app(
        search: (o) {
          final zoes = (o.data as Map)['query'] == 'zoe';
          final answer = jsonReply(200, {
            'students': [zoes ? zoe : first.first],
          });
          return zoes ? slow.future.then((_) => answer) : answer;
        },
      );
      await openPackages(t, it);
      await tapKey(t, 'packages-send');
      await type(t, 'zoe');
      await type(t, 'student 1');
      expect(find.text('Student 1'), findsOneWidget);
      slow.complete();
      await t.pumpAndSettle();
      expect(find.text('Student 1'), findsOneWidget);
      expect(find.text('Zoe Ang'), findsNothing);
    });

    testPhone('opened from a card, the student picked meanwhile stays', (
      t,
    ) async {
      final slow = Completer<void>();
      final it = app();
      final reply = it.adapter.reply;
      it.adapter.reply = (o) => o.queryParameters['payer_id'] == null
          ? reply(o)
          : slow.future.then((_) => reply(o));
      await it.pump(t);
      it.container
          .read(routerProvider)
          .push(Routes.packageSendTo('zoe', 'pay-zoe'));
      await t.pumpAndSettle();
      await tapKey(t, 'send-student-m2');
      slow.complete();
      await t.pumpAndSettle();
      await tapKey(t, 'send-package');
      expect(
        (it.requestsTo('POST', '/api/v1/coach/package_links').single.data
            as Map)['student'],
        {'learner_id': 'm2', 'payer_id': 'pay-m2'},
      );
    });

    testPhone('opened from the card of a student past the first 50, they are '
        'picked', (t) async {
      final it = app();
      await it.pump(t);
      it.container
          .read(routerProvider)
          .push(Routes.packageSendTo('zoe', 'pay-zoe'));
      await t.pumpAndSettle();
      await tapKey(t, 'send-package');
      expect(
        (it.requestsTo('POST', '/api/v1/coach/package_links').single.data
            as Map)['student'],
        {'learner_id': 'zoe', 'payer_id': 'pay-zoe'},
      );
    });
  });

  testPhone('a package for a new student, and what the API refuses', (t) async {
    var refuse = true;
    final app = packagesApp(
      sharing: _FakeSharing(),
      replies: {
        ('POST', '/api/v1/coach/package_links'): (_) => refuse
            ? errorReply(409, 'package_paused')
            : jsonReply(201, readExample('coach_package_link')),
      },
    );
    await openPackages(t, app);
    await tapKey(t, 'packages-send');
    await tapKey(t, 'send-student-new');
    expect(find.textContaining('Whoever opens the link first'), findsOneWidget);
    await tapKey(t, 'send-package');
    expect(find.text('test message for package_paused'), findsOneWidget);

    refuse = false;
    await tapKey(t, 'send-package');
    expect(app.requestsTo('POST', '/api/v1/coach/package_links').last.data, {
      'package_id': _package,
      'student': {'new': true},
    });
    expect(find.text('Message'), findsOneWidget);
  });

  testPhone('leaving while the link is made: the coach is told where it is', (
    t,
  ) async {
    final answer = Completer<ResponseBody>();
    final app = packagesApp(
      sharing: _FakeSharing(),
      replies: {('POST', '/api/v1/coach/package_links'): (_) => answer.future},
    );
    await openPackages(t, app);
    await tapKey(t, 'packages-send');
    await tapKey(t, 'send-student-l1');
    await t.tap(find.byKey(const ValueKey('send-package')));
    await t.pump();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Send a package'), findsNothing);
    answer.complete(jsonReply(201, readExample('coach_package_link')));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Your package link is ready. Open it under Links sent, in Packages, '
        'to share it.',
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testPhone('leaving while the link is made: a refusal is still said', (
    t,
  ) async {
    final answer = Completer<ResponseBody>();
    final app = packagesApp(
      sharing: _FakeSharing(),
      replies: {('POST', '/api/v1/coach/package_links'): (_) => answer.future},
    );
    await openPackages(t, app);
    await tapKey(t, 'packages-send');
    await tapKey(t, 'send-student-l1');
    await t.tap(find.byKey(const ValueKey('send-package')));
    await t.pump();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    answer.complete(errorReply(409, 'package_paused'));
    await t.pumpAndSettle();
    expect(find.text('test message for package_paused'), findsOneWidget);
  });

  testPhone(
    'with several packages the coach picks one; paused ones are left out',
    (t) async {
      final one = packagesWith()['packages'] as List<Object?>;
      final first = one.single! as Map<String, dynamic>;
      final app = packagesApp(
        sharing: _FakeSharing(),
        replies: {
          ('GET', '/api/v1/coach/packages'): (_) => jsonReply(
            200,
            packagesWith({
              'packages': [
                first,
                {
                  ...first,
                  'id': 'five',
                  'hours': 5,
                  'title': '5 hours of tennis',
                  'price_cents': 40000,
                },
                {
                  ...first,
                  'id': 'paused',
                  'title': '20 hours of tennis',
                  'status': 'paused',
                },
              ],
            }),
          ),
        },
      );
      await openPackages(t, app);
      await tapKey(t, 'packages-send');
      expect(find.text(r'5 hours of tennis · S$400'), findsOneWidget);
      expect(find.textContaining('20 hours of tennis'), findsNothing);

      await tapKey(t, 'send-student-l2');
      await tapKey(t, 'send-package');
      expect(find.text('Choose the package.'), findsOneWidget);
      await tapKey(t, 'send-package-five');
      await tapKey(t, 'send-package');
      expect(
        (app.requestsTo('POST', '/api/v1/coach/package_links').single.data
            as Map<String, dynamic>)['package_id'],
        'five',
      );
    },
  );

  testPhone('with no package on offer there is nothing to send', (t) async {
    final paused = {
      ...(packagesWith()['packages'] as List<Object?>).single!
          as Map<String, dynamic>,
      'status': 'paused',
    };
    final app = packagesApp(
      replies: {
        ('GET', '/api/v1/coach/packages'): (_) => jsonReply(
          200,
          packagesWith({
            'packages': [paused],
          }),
        ),
      },
    );
    await openPackages(t, app);
    expect(find.byKey(const ValueKey('packages-send')), findsNothing);
    app.container.read(routerProvider).push(Routes.packageSend);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('send-package')), findsNothing);
    expect(
      find.widgetWithText(HcEmptyStateCard, 'Your packages are paused'),
      findsOneWidget,
    );
    await t.tap(find.text('Open Packages'));
    await t.pumpAndSettle();
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('the links sent: one not bought is shared again or cancelled', (
    t,
  ) async {
    final sharing = _FakeSharing();
    final app = packagesApp(
      sharing: sharing,
      replies: {
        ('GET', '/api/v1/coach/packages'): (_) =>
            jsonReply(200, packagesWith({'links': _links})),
      },
    );
    await openPackages(t, app);
    expect(find.text('Links sent'), findsOneWidget);
    expect(find.text('New student'), findsOneWidget);
    expect(
      find.text('Sent Sat 12 Dec, 9:00 am · not bought yet'),
      findsOneWidget,
    );
    expect(find.text(r'Bought Sun 13 Dec for S$750'), findsOneWidget);

    // A bought link has nothing to open.
    await tapKey(t, 'package-link-$_boughtLink');
    expect(find.text('Share the link again'), findsNothing);

    await tapKey(t, 'package-link-$_waitingLink');
    // On the row, and in the sheet over it.
    expect(find.text('New student'), findsNWidgets(2));
    await tapText(t, 'Share the link again');
    expect(find.text('10 hours of tennis with Daniel Reyes'), findsOneWidget);
    await tapText(t, 'Copy');
    expect(sharing.copied, ['https://hicoach.app/p/K7QM4-XP2RD']);
    await tapText(t, 'Done');

    await tapKey(t, 'package-link-$_waitingLink');
    await tapText(t, 'Cancel this link');
    expect(find.text('Cancel this link?'), findsOneWidget);
    await tapText(t, 'Keep it');
    expect(
      app.requestsTo('DELETE', '/api/v1/coach/package_links/$_waitingLink'),
      isEmpty,
    );

    await tapKey(t, 'package-link-$_waitingLink');
    await tapText(t, 'Cancel this link');
    await tapText(t, 'Cancel link');
    expect(
      app.requestsTo('DELETE', '/api/v1/coach/package_links/$_waitingLink'),
      hasLength(1),
    );
    expect(
      find.text('Sent Sat 12 Dec, 9:00 am · not bought yet'),
      findsNothing,
    );
    expect(find.text(r'Bought Sun 13 Dec for S$750'), findsOneWidget);
  });

  testPhone('New lesson offers Package beside Lesson and Group class', (
    t,
  ) async {
    final app = packagesApp(sharing: _FakeSharing());
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.lessonLink);
    await t.pumpAndSettle();
    expect(find.text('Send a lesson link'), findsOneWidget);
    await tapText(t, 'Package');
    expect(find.text('Send a lesson link'), findsNothing);
    expect(find.text('Send a package link'), findsOneWidget);

    await tapKey(t, 'send-student-l2');
    await tapKey(t, 'send-package');
    expect(app.requestsTo('POST', '/api/v1/coach/package_links').single.data, {
      'package_id': _package,
      'student': {'learner_id': 'l2', 'payer_id': 'p2'},
    });
    expect(find.text('Message to Marcus'), findsOneWidget);
    await tapText(t, 'Done');
    // Still on New lesson, ready for another.
    expect(find.text('Send a package link'), findsOneWidget);

    await tapText(t, 'Lesson');
    expect(find.text('Send a lesson link'), findsOneWidget);
  });

  testPhone('opened from a lesson, Send a package has that student chosen', (
    t,
  ) async {
    final app = packagesApp(sharing: _FakeSharing());
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.packageSendTo('l2', 'p2'));
    await t.pumpAndSettle();
    expect(find.text('Send a package'), findsOneWidget);

    // Marcus is chosen already: one tap sends it.
    await tapKey(t, 'send-package');
    expect(app.requestsTo('POST', '/api/v1/coach/package_links').single.data, {
      'package_id': _package,
      'student': {'learner_id': 'l2', 'payer_id': 'p2'},
    });
    expect(find.text('Message to Marcus'), findsOneWidget);
  });

  testPhone('a student the coach no longer has is simply not chosen', (
    t,
  ) async {
    final app = packagesApp();
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.packageSendTo('gone', 'p2'));
    await t.pumpAndSettle();
    await tapKey(t, 'send-package');
    expect(find.text('Choose the student.'), findsOneWidget);
    expect(app.requestsTo('POST', '/api/v1/coach/package_links'), isEmpty);
  });

  // First week in the browser, 24 Dec 2026: Back threw away what was typed.
  testPhone('leaving a package typed and not saved asks first', (t) async {
    final app = packagesApp();
    await openPackages(t, app);
    await tapText(t, 'Add a package');
    // Nothing changed: it closes without asking.
    await t.tap(find.byTooltip('Back').last);
    await t.pumpAndSettle();
    expect(find.text('New package'), findsNothing);

    await tapText(t, 'Add a package');
    await t.enterText(box('package-price'), '750');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back').last);
    await t.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tapText(t, 'Keep writing');
    expect(find.text('750'), findsOneWidget);

    await t.tap(find.byTooltip('Back').last);
    await t.pumpAndSettle();
    await tapText(t, 'Leave');
    expect(find.text('New package'), findsNothing);
  });

  testWidgets('on a computer Tab gets to the whole form before the button', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = packagesApp();
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.packageNew);
    await t.pumpAndSettle();
    final stops = <String>[];
    for (var i = 0; i < 40 && !stops.contains('Add package'); i++) {
      await pressTab(t);
      stops.add(focusedWords());
    }
    expect(stops, contains('Add package'));
    expect(stops.join('|'), contains('Paid per lesson'));
  });
}
