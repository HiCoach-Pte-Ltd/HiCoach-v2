import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/packages/package_models.dart';
import 'package:material_ui/material_ui.dart' show Size, TextField, ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

const _package = '0b9d3c0e-6f0e-4d0b-9a55-6a1f4f1c2d10';
const _tennis = '5f2c8a4e-1b7d-4c3a-8e9f-2d6b7a1c0e45';
const _padel = '2d4f6a8c-0e1b-4c3d-9a5f-7b8c9d0e1f22';

const _receives =
    'You receive S\$723.50 after the S\$26.50 fee: S\$72.35 for each hour a '
    'student uses.';

/// The packages example, with [changes] on top.
Map<String, dynamic> packagesWith([Map<String, dynamic> changes = const {}]) =>
    {...readExample('coach_packages')! as Map<String, dynamic>, ...changes};

/// A signed-in coach: the examples answer, and any of [replies] (by method
/// and path) answers instead.
TestApp packagesApp({
  Map<(String, String), ResponseBody Function(RequestOptions)> replies =
      const {},
}) => TestApp(
  token: 'tok',
  now: _saturdayMorning,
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
      ('GET', '/api/v1/coach/packages/preview') => jsonReply(
        200,
        readExample('coach_package_preview'),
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

    final preview = PackagePreview.fromJson(
      readExample('coach_package_preview')! as Map<String, dynamic>,
    );
    expect(preview.receiveLine, _receives);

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
    expect(parsePackagePriceCents('1.04', 10), 104);
    expect(parsePackagePriceCents('10000', 10), 1000000);
    for (final bad in ['1.03', '10000.01', '75o', '', '7.505']) {
      expect(parsePackagePriceCents(bad, 10), isNull, reason: bad);
    }
    expect(parsePackagePriceCents('2000.01', 2), isNull);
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
    expect(find.textContaining('No packages yet.'), findsOneWidget);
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
      find.text('Add the sport you teach first, then its packages.'),
      findsOneWidget,
    );
    expect(find.text('Add a package'), findsNothing);
  });

  testPhone('adding a package: Continue shows what it says, then it is sent', (
    t,
  ) async {
    final app = packagesApp();
    await openNew(t, app);
    expect(find.text('New package'), findsOneWidget);
    // One sport: nothing to choose.
    expect(find.byKey(const ValueKey('package-sport-$_tennis')), findsNothing);
    expect(t.widget<TextField>(box('package-weeks')).controller!.text, '52');

    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await tapText(t, 'Continue');
    expect(previews(app).single.queryParameters, {
      'sport_id': _tennis,
      'hours': '10',
      'price_cents': '75000',
      'expiry_weeks': '52',
      'payout': 'per_lesson',
    });
    expect(find.byKey(const ValueKey('package-preview')), findsOneWidget);
    expect(find.text(_receives), findsOneWidget);

    await tapText(t, 'Add package');
    expect(app.requestsTo('POST', '/api/v1/coach/packages').single.data, {
      'sport_id': _tennis,
      'hours': 10,
      'price_cents': 75000,
      'expiry_weeks': 52,
      'payout': 'per_lesson',
    });
    // Back on the list.
    expect(find.text('Add a package'), findsOneWidget);
    expect(find.text('New package'), findsNothing);
  });

  testPhone('changing anything after Continue asks again', (t) async {
    final app = packagesApp();
    await openNew(t, app);
    await tapKey(t, 'package-hours-10');
    await t.enterText(box('package-price'), '750');
    await tapText(t, 'Continue');
    expect(find.text('Add package'), findsOneWidget);

    await t.enterText(box('package-weeks'), '26');
    await t.pumpAndSettle();
    expect(find.text('Add package'), findsNothing);
    expect(find.byKey(const ValueKey('package-preview')), findsNothing);
    await tapText(t, 'Continue');
    expect(previews(app).last.queryParameters['expiry_weeks'], '26');
    expect(find.text('Add package'), findsOneWidget);
  });

  testPhone('hours, a price or weeks that can\'t be are not sent', (t) async {
    final app = packagesApp();
    await openNew(t, app);
    await t.enterText(box('package-price'), '750');
    await tapText(t, 'Continue');
    expect(find.text('Choose how many hours.'), findsOneWidget);

    await tapKey(t, 'package-hours-other');
    await t.enterText(box('package-hours-box'), '1');
    await tapText(t, 'Continue');
    expect(
      find.text('Type a whole number of hours, 2 to 100.'),
      findsOneWidget,
    );

    await t.enterText(box('package-hours-box'), '12');
    await t.enterText(box('package-price'), '0.50');
    await t.enterText(box('package-weeks'), '2');
    await tapText(t, 'Continue');
    expect(
      find.text('Type a price from S\$1.04 to S\$12,000.'),
      findsOneWidget,
    );
    expect(
      find.text('Type a whole number of weeks, 4 to 104.'),
      findsOneWidget,
    );
    expect(previews(app), isEmpty);

    await t.enterText(box('package-price'), '1000');
    await t.enterText(box('package-weeks'), '40');
    await tapText(t, 'Continue');
    expect(previews(app).single.queryParameters, {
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
    final app = packagesApp();
    await openNew(t, app);
    expect(find.textContaining('Paid upfront opens once'), findsOneWidget);
    await tapKey(t, 'package-hours-5');
    await t.enterText(box('package-price'), '400');
    await tapKey(t, 'payout-upfront');
    await tapText(t, 'Continue');
    expect(previews(app).single.queryParameters['payout'], 'per_lesson');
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
    await tapText(t, 'Continue');
    expect(find.text('Choose the sport.'), findsOneWidget);
    expect(previews(app), isEmpty);

    await tapKey(t, 'package-sport-$_padel');
    await tapText(t, 'Continue');
    expect(previews(app).single.queryParameters, {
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
    await tapText(t, 'Continue');
    expect(find.text('test message for package_price'), findsOneWidget);
    expect(find.text('Add package'), findsNothing);
  });

  testPhone('changing a package sends its price, weeks and payout', (t) async {
    final app = packagesApp();
    await openSaved(t, app);
    // Its sport and hours are fixed: only the rest can be typed.
    expect(find.byKey(const ValueKey('package-hours-10')), findsNothing);
    expect(t.widget<TextField>(box('package-price')).controller!.text, '750');
    expect(t.widget<TextField>(box('package-weeks')).controller!.text, '52');

    await t.enterText(box('package-price'), '700');
    await tapText(t, 'Continue');
    expect(previews(app).single.queryParameters, {
      'id': _package,
      'price_cents': '70000',
      'expiry_weeks': '52',
      'payout': 'per_lesson',
    });
    await tapText(t, 'Save changes');
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/packages/$_package').single.data,
      {'price_cents': 70000, 'expiry_weeks': 52, 'payout': 'per_lesson'},
    );
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('pausing a package', (t) async {
    final app = packagesApp();
    await openSaved(t, app);
    await tapText(t, 'Pause this package');
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/packages/$_package').single.data,
      {'status': 'paused'},
    );
    expect(find.text('Add a package'), findsOneWidget);
  });

  testPhone('deleting a package asks first', (t) async {
    final app = packagesApp();
    await openSaved(t, app);
    await tapText(t, 'Delete this package');
    expect(find.text('Delete this package?'), findsOneWidget);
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
    expect(find.textContaining('No packages yet.'), findsOneWidget);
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
}
