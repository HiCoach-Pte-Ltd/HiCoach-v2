import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppLifecycleState,
        Border,
        BoxDecoration,
        DecoratedBox,
        DecorationPosition,
        FilledButton,
        OutlinedButton,
        Scrollable,
        Size,
        SnackBar,
        Text,
        TextField,
        ValueKey;

import 'package:hi_coach/core/widgets/typed_text.dart';

import '../../support/fake_api.dart';
import '../../support/small_large.dart';
import '../students/students_screen_test.dart' show loadAppFonts;
import '../../support/parse_example.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

const _tennis = '6f1d2c3a-0c55-4a8e-9d1e-2b7c5a9e1f01';
const _pickleball = '9a7c4e21-3b6d-4f0a-8e5c-1d2b3c4d5e02';
const _badminton = '7e2f9a31-4c5d-4e6f-8a9b-0c1d2e3f4a30';

/// A signed-in coach part way through set-up: the examples answer, and any
/// of [replies] (by method and path) answers instead.
TestApp setupApp({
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
      ('GET', '/api/v1/coach/sports') => jsonReply(
        200,
        readExample('coach_sports'),
      ),
      ('GET', '/api/v1/coach/weekly_hours') => jsonReply(
        200,
        readExample('coach_weekly_hours'),
      ),
      ('GET', priceAdvicePath) => jsonReply(200, priceAdviceJson),
      _ => errorReply(404, 'not_found'),
    };
  },
);

/// Opens the set-up path, then [step] on top of it when given.
Future<void> open(WidgetTester t, TestApp app, [String? step]) async {
  await app.pump(t);
  final router = app.container.read(routerProvider);
  router.go(Routes.setup);
  await t.pumpAndSettle();
  if (step != null) {
    router.push(step);
    await t.pumpAndSettle();
  }
}

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

/// The example's sports with only the one that has no rate.
Map<String, dynamic> _oneUnrated() {
  final json = readExample('coach_sports')! as Map<String, dynamic>;
  return json
    ..['sports'] = [
      for (final s in json['sports'] as List)
        if ((s as Map)['id'] == _pickleball) s,
    ];
}

void main() {
  group('the set-up path', () {
    testPhone('shows the six steps, which are done, and the next one', (
      t,
    ) async {
      final app = setupApp();
      await open(t, app);
      for (final s in [
        'Welcome, Mei',
        'Tennis coach\nSkip any step and come back to it later.',
        'Get set up',
        '2 of 6 done',
        'Account',
        'Signed in with Google',
        'Photo and showcase video',
        'Rate and packages',
        'What a lesson costs, and packages if you sell them',
        'Weekly hours',
        'Invite your students',
        'Next',
        'Set your rate',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.text('Done'), findsNWidgets(2));
    });

    testPhone('the main button opens the next step; Back returns', (t) async {
      final app = setupApp();
      await open(t, app);
      await t.tap(find.text('Set your rate'));
      await t.pumpAndSettle();
      expect(find.text('Your rate'), findsOneWidget);
      // The path's count, as on Home, not a fixed step number.
      expect(find.text('2 of 6 done'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('2 of 6 done'), findsOneWidget);
    });

    testPhone('after Skip the main button offers the step after it; Back does '
        'not skip', (t) async {
      await open(t, setupApp());
      await t.tap(find.text('Set your rate'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.text('Set your rate'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.text('Set your rate'), findsNothing);
      expect(find.text('Set your hours'), findsOneWidget);
      expect(find.bySemanticsLabel('Weekly hours, next'), findsOneWidget);
    });

    testPhone('with only skipped steps left, the main button goes Home', (
      t,
    ) async {
      final setup = readExample('coach_setup')! as Map<String, dynamic>;
      for (final s in setup['steps'] as List) {
        (s as Map)['done'] = s['key'] != 'photo_video';
      }
      final photo = (setup['steps'] as List)[4] as Map;
      photo['line'] = 'Add your photo';
      final app = setupApp(
        replies: {('GET', '/api/v1/coach/setup'): (_) => jsonReply(200, setup)},
      );
      await open(t, app);
      // The video is there already: the button asks for the photo alone.
      expect(find.text('Add your photo and video'), findsNothing);
      await t.tap(find.widgetWithText(FilledButton, 'Add your photo'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      await t.tap(find.text('Go to Home'));
      await t.pumpAndSettle();
      expect(find.text('Morning, Daniel'), findsOneWidget);
    });

    testPhone('a step row opens that step', (t) async {
      final app = setupApp();
      await open(t, app);
      await t.tap(find.text('Weekly hours'));
      await t.pumpAndSettle();
      expect(find.text('2 of 6 done'), findsOneWidget);
      expect(find.text('Step 5 of 6'), findsNothing);
    });

    testPhone('a step shows how many are done, whichever step it is', (
      t,
    ) async {
      // Everything but the photo and video is done: that step is the third,
      // and its screen says 5 of 6, as Home does.
      final setup = readExample('coach_setup')! as Map<String, dynamic>
        ..['done_count'] = 5
        ..['label'] = '5 of 6 done';
      final app = setupApp(
        replies: {('GET', '/api/v1/coach/setup'): (_) => jsonReply(200, setup)},
      );
      await open(t, app, Routes.setupPhoto);
      expect(find.text('5 of 6 done'), findsOneWidget);
      expect(find.textContaining('Step'), findsNothing);
    });

    testPhone('Skip for now goes Home', (t) async {
      final app = setupApp();
      await open(t, app);
      await t.tap(find.text('Skip for now'));
      await t.pumpAndSettle();
      expect(find.text('Morning, Daniel'), findsOneWidget);
    });

    testPhone('a failed load offers Try again', (t) async {
      var fail = true;
      final app = setupApp(
        replies: {
          ('GET', '/api/v1/coach/setup'): (_) => fail
              ? errorReply(500, 'server_error')
              : jsonReply(200, readExample('coach_setup')),
        },
      );
      await open(t, app);
      expect(find.text("Couldn't load this page."), findsOneWidget);
      fail = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('2 of 6 done'), findsOneWidget);
    });
  });

  group('Sport', () {
    testPhone('lists the sports taught and adds one from the list', (t) async {
      final app = setupApp(
        replies: {
          ('POST', '/api/v1/coach/sports'): (_) =>
              jsonReply(201, readExample('coach_sports')),
        },
      );
      await open(t, app, Routes.setupSport);
      expect(find.text('Tennis'), findsOneWidget);
      expect(find.text('S\$80 an hour'), findsOneWidget);
      expect(find.text('Pickleball'), findsOneWidget);
      expect(find.text('Rate not set yet'), findsOneWidget);
      await t.tap(find.text('Badminton'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/coach/sports').single.data, {
        'sport_id': _badminton,
      });
    });

    testPhone('only a sport with a rate says to tap it to change the rate', (
      t,
    ) async {
      final app = setupApp(
        replies: {
          ('GET', '/api/v1/coach/sports'): (_) => jsonReply(200, _oneUnrated()),
        },
      );
      await open(t, app, Routes.setupSport);
      expect(find.textContaining('to change its rate'), findsNothing);
      expect(find.textContaining('You set your rate later.'), findsOneWidget);
    });

    testPhone('a sport typed in is sent by name; a refusal shows its '
        'message', (t) async {
      final app = setupApp(
        replies: {
          ('POST', '/api/v1/coach/sports'): (_) =>
              errorReply(422, 'sport_name'),
        },
      );
      await open(t, app, Routes.setupSport);
      await t.enterText(find.byType(TextField), 'Padel');
      await t.tap(find.text('Add'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/coach/sports').single.data, {
        'name': 'Padel',
      });
      expect(find.text('test message for sport_name'), findsOneWidget);
    });

    testPhone('removing a sport sends DELETE', (t) async {
      final app = setupApp(
        replies: {
          ('DELETE', '/api/v1/coach/sports/$_pickleball'): (_) =>
              jsonReply(200, readExample('coach_sports')),
        },
      );
      await open(t, app, Routes.setupSport);
      await t.tap(find.byTooltip('Stop teaching Pickleball'));
      await t.pumpAndSettle();
      // It asks first; "Keep it", or a tap beside the question, sends nothing.
      expect(find.text('Stop teaching Pickleball?'), findsOneWidget);
      await t.tap(find.text('Keep it'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Stop teaching Pickleball'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      expect(find.text('Stop teaching Pickleball?'), findsNothing);
      expect(
        app.requestsTo('DELETE', '/api/v1/coach/sports/$_pickleball'),
        isEmpty,
      );
      await t.tap(find.byTooltip('Stop teaching Pickleball'));
      await t.pumpAndSettle();
      await t.tap(
        find.widgetWithText(OutlinedButton, 'Stop teaching Pickleball'),
      );
      await t.pumpAndSettle();
      expect(
        app.requestsTo('DELETE', '/api/v1/coach/sports/$_pickleball'),
        hasLength(1),
      );
    });

    testPhone('a sport removed with the answer lost is gone on the next press, '
        'with no refusal', (t) async {
      var removed = false;
      final without = readExample('coach_sports')! as Map;
      (without['sports'] as List).removeWhere(
        (s) => (s as Map)['id'] == _pickleball,
      );
      final app = setupApp(
        replies: {
          ('GET', '/api/v1/coach/sports'): (_) =>
              jsonReply(200, removed ? without : readExample('coach_sports')),
          ('DELETE', '/api/v1/coach/sports/$_pickleball'): (o) {
            if (removed) return errorReply(404, 'not_found');
            removed = true;
            return noAnswer(o);
          },
        },
      );
      await open(t, app, Routes.setupSport);
      for (var press = 0; press < 2; press++) {
        await t.tap(find.byTooltip('Stop teaching Pickleball'));
        await t.pumpAndSettle();
        await t.tap(
          find.widgetWithText(OutlinedButton, 'Stop teaching Pickleball'),
        );
        await t.pumpAndSettle();
      }
      expect(find.byTooltip('Stop teaching Pickleball'), findsNothing);
      expect(find.text('test message for not_found'), findsNothing);
    });

    testPhone('the only sport can be removed too, after a warning', (t) async {
      final only = {
        'sports': [
          {
            'id': _tennis,
            'sport_id': '1b0e6a52-7d4c-4e21-a7a5-3f2d9c8b6e10',
            'name': 'Tennis',
            'hourly_rate_cents': 8000,
            'rate_label': 'S\$80 an hour',
          },
        ],
        'choices': <Object?>[],
      };
      final app = setupApp(
        replies: {
          ('GET', '/api/v1/coach/sports'): (_) => jsonReply(200, only),
          ('DELETE', '/api/v1/coach/sports/$_tennis'): (_) =>
              jsonReply(200, {'sports': <Object?>[], 'choices': <Object?>[]}),
        },
      );
      await open(t, app, Routes.setupSport);
      await t.tap(find.byTooltip('Stop teaching Tennis'));
      await t.pumpAndSettle();
      expect(
        find.textContaining("It's your only sport, so add the one you teach"),
        findsOneWidget,
      );
      await t.tap(find.widgetWithText(OutlinedButton, 'Stop teaching Tennis'));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('DELETE', '/api/v1/coach/sports/$_tennis'),
        hasLength(1),
      );
      expect(find.text('Tennis'), findsNothing);
      // Nothing to save until a sport is added.
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save and continue'),
            )
            .onPressed,
        isNull,
      );
    });

    testPhone('tapping a sport with a rate opens its price sheet', (t) async {
      final app = setupApp(
        replies: {
          ('GET', '/api/v1/coach/sports/$_tennis/price_change'): (_) =>
              jsonReply(200, readExample('coach_price_change')),
        },
      );
      await open(t, app, Routes.setupSport);
      await t.tap(find.text('Tennis'));
      await t.pumpAndSettle();
      expect(find.text('New rate for Tennis'), findsOneWidget);
    });

    testPhone('tapping a sport without a rate opens the Rate step', (t) async {
      final app = setupApp();
      await open(t, app, Routes.setupSport);
      await t.tap(find.text('Pickleball'));
      await t.pumpAndSettle();
      expect(find.text('Your rate'), findsOneWidget);
    });

    testPhone('Save and continue goes back to the path', (t) async {
      final app = setupApp();
      await open(t, app, Routes.setupSport);
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      // The path says the step is done; a bar would cover its button.
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('2 of 6 done'), findsOneWidget);
    });
  });

  group('Rate', () {
    testPhone('sets the first rate of a sport without one, for new bookings '
        'only', (t) async {
      final app = setupApp(
        replies: {
          ('PATCH', '/api/v1/coach/sports/$_pickleball'): (_) =>
              jsonReply(200, readExample('coach_sports')),
        },
      );
      await open(t, app, Routes.setupRate);
      expect(find.text('2 of 6 done'), findsOneWidget);
      // Tennis has its rate already: shown, not changed here.
      expect(find.text('S\$80 an hour'), findsOneWidget);
      expect(find.text('Pickleball, S\$ an hour'), findsOneWidget);
      await t.enterText(find.byType(TextField), '70');
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      expect(
        app
            .requestsTo('PATCH', '/api/v1/coach/sports/$_pickleball')
            .single
            .data,
        {'hourly_rate_cents': 7000, 'applies_to': 'new_bookings'},
      );
      expect(app.requestsTo('PATCH', '/api/v1/coach/sports/$_tennis'), isEmpty);
      expect(find.text('2 of 6 done'), findsOneWidget);
    });

    testPhone('with no sport yet, the button goes to add one, and saving it '
        'comes back to its rate', (t) async {
      var sports = readExample('coach_sports')! as Map<String, dynamic>
        ..['sports'] = <Object?>[];
      final app = setupApp(
        replies: {
          ('GET', '/api/v1/coach/sports'): (_) => jsonReply(200, sports),
          ('POST', '/api/v1/coach/sports'): (_) =>
              jsonReply(200, sports = _oneUnrated()),
        },
      );
      await open(t, app, Routes.setupRate);
      expect(
        find.text('Add the sport you teach first, then set its rate.'),
        findsOneWidget,
      );
      await t.tap(find.text('Add your sport').last);
      await t.pumpAndSettle();
      expect(find.text('What do you teach?'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Pickleball');
      await t.tap(find.text('Add'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      expect(find.text('Your rate'), findsOneWidget);
      expect(find.text('S\$ an hour'), findsOneWidget);
    });

    testPhone('opening Packages saves the rate typed first, as a package '
        'needs it', (t) async {
      var sports = _oneUnrated();
      final app = setupApp(
        replies: {
          ('GET', '/api/v1/coach/sports'): (_) => jsonReply(200, sports),
          ('PATCH', '/api/v1/coach/sports/$_pickleball'): (_) => jsonReply(
            200,
            sports = {
              ...sports,
              'sports': [
                {
                  ...((sports['sports'] as List).single as Map),
                  'hourly_rate_cents': 7000,
                  'rate_label': 'S\$70 an hour',
                },
              ],
            },
          ),
        },
      );
      await open(t, app, Routes.setupRate);
      final router = app.container.read(routerProvider);

      // No sport has a rate: the box asks for it.
      await t.tap(find.text('Packages'));
      await t.pumpAndSettle();
      expect(find.text('Type a rate up to S\$1,000.'), findsOneWidget);
      expect(router.state.uri.path, Routes.setupRate);

      await t.enterText(find.byType(TextField), '70');
      await t.tap(find.text('Packages'));
      await t.pumpAndSettle();
      expect(
        app
            .requestsTo('PATCH', '/api/v1/coach/sports/$_pickleball')
            .single
            .data,
        {'hourly_rate_cents': 7000, 'applies_to': 'new_bookings'},
      );
      expect(router.state.uri.path, Routes.settingsPackages);

      // Back on the step the rate is set, and the path goes on from there.
      router.pop();
      await t.pumpAndSettle();
      expect(find.text('S\$70 an hour'), findsOneWidget);
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(router.state.uri.path, Routes.setup);
    });

    testPhone('a sport left without a rate does not keep Packages shut when '
        'another has one', (t) async {
      final app = setupApp();
      await open(t, app, Routes.setupRate);
      await t.tap(find.text('Packages'));
      await t.pumpAndSettle();
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.settingsPackages,
      );
      expect(app.adapter.requests.where((r) => r.method == 'PATCH'), isEmpty);
    });

    testPhone('a rate over S\$1,000 is not sent', (t) async {
      final app = setupApp();
      await open(t, app, Routes.setupRate);
      await t.enterText(find.byType(TextField), '1001');
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      expect(find.text('Type a rate up to S\$1,000.'), findsOneWidget);
      expect(app.adapter.requests.where((r) => r.method == 'PATCH'), isEmpty);
      // No rate, so nothing about what the coach receives.
      await t.pump(const Duration(milliseconds: 500));
      expect(app.requestsTo('GET', priceAdvicePath), isEmpty);
    });

    testPhone('typing another rate takes away what Save said', (t) async {
      const refusal = 'test message for invalid_rate';
      final app = setupApp(
        replies: {
          ('PATCH', '/api/v1/coach/sports/$_pickleball'): (_) =>
              errorReply(422, 'invalid_rate'),
        },
      );
      await open(t, app, Routes.setupRate);
      await t.enterText(find.byType(TextField), '1');
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      expect(find.text(refusal), findsOneWidget);
      await t.enterText(find.byType(TextField), '80');
      await t.pumpAndSettle();
      expect(find.text(refusal), findsNothing);

      await t.enterText(find.byType(TextField), '1001');
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      expect(find.text('Type a rate up to S\$1,000.'), findsOneWidget);
      await t.enterText(find.byType(TextField), '80');
      await t.pumpAndSettle();
      expect(find.text('Type a rate up to S\$1,000.'), findsNothing);
    });

    testPhone('a rate typed shows what the coach receives; Use takes the '
        'suggested rate', (t) async {
      final app = setupApp();
      await open(t, app, Routes.setupRate);
      expect(find.textContaining('you receive'), findsNothing);
      await t.enterText(find.byType(TextField), '80');
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', priceAdvicePath).single.queryParameters, {
        'rate_cents': '8000',
      });
      expect(
        find.text(priceAdviceJson['receive_line']! as String),
        findsOneWidget,
      );
      expect(find.text('To receive S\$80, charge S\$85.'), findsOneWidget);

      await t.tap(find.text('Use S\$85'));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        '85',
      );
    });
  });

  group('Weekly hours', () {
    testPhone('a date with its own hours can have the usual ones again', (
      t,
    ) async {
      const address = '/api/v1/coach/weekly_hours/other_dates/2027-02-01';
      final app = setupApp(
        replies: {
          ('DELETE', address): (_) => jsonReply(200, {
            ...readExample('coach_weekly_hours')! as Map<String, dynamic>,
            'other_dates': <Object?>[],
          }),
        },
      );
      await open(t, app, Routes.setupHours);
      await t.scrollUntilVisible(
        find.text('Use usual hours'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Mon 1 Feb'), findsOneWidget);
      expect(find.text('9:00 am – 10:00 am'), findsOneWidget);
      await t.tap(find.text('Use usual hours'));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', address), hasLength(1));
      expect(find.text('Other hours on one date'), findsNothing);
      expect(
        find.text('Mon 1 Feb has your usual hours again.'),
        findsOneWidget,
      );
    });

    testPhone('says why the usual hours on a date were refused', (t) async {
      final app = setupApp(
        replies: {
          ('DELETE', '/api/v1/coach/weekly_hours/other_dates/2027-02-01'): (
            _,
          ) => errorReply(422, 'invalid_hours'),
        },
      );
      await open(t, app, Routes.setupHours);
      await t.scrollUntilVisible(
        find.text('Use usual hours'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Use usual hours'));
      await t.pumpAndSettle();
      expect(find.text('test message for invalid_hours'), findsOneWidget);
      expect(find.text('Mon 1 Feb'), findsOneWidget);
    });

    testPhone('shows each day; a changed day is saved with the whole week', (
      t,
    ) async {
      final app = setupApp(
        replies: {
          ('PUT', '/api/v1/coach/weekly_hours'): (_) =>
              jsonReply(200, readExample('coach_weekly_hours')),
        },
      );
      await open(t, app, Routes.setupHours);
      expect(find.text('2 of 6 done'), findsOneWidget);
      expect(
        find.text(
          'Students book lessons inside these times. Tap a day to '
          'change it, or to use its hours on other days.',
        ),
        findsOneWidget,
      );
      expect(find.text('Day off'), findsOneWidget);
      await t.tap(find.text('Fri'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add hours'));
      await t.pumpAndSettle();
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.text('9:00 am – 12:00 pm'), findsOneWidget);
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      final sent =
          app.requestsTo('PUT', '/api/v1/coach/weekly_hours').single.data
              as Map<String, dynamic>;
      final days = sent['days'] as List<Object?>;
      expect(days, hasLength(7));
      // The others stay as the server has them.
      expect(sent['changed'], [5]);
      expect(days[4], {
        'weekday': 5,
        'blocks': [
          {'starts': '09:00', 'ends': '12:00'},
        ],
      });
      expect(days[0], {
        'weekday': 1,
        'blocks': [
          {'starts': '07:00', 'ends': '10:00'},
          {'starts': '17:00', 'ends': '21:00'},
        ],
      });
      expect(find.text('Get set up'), findsOneWidget);
    });

    testPhone("opened from Settings and the browser's page loaded again: Save "
        'goes back to Settings', (t) async {
      final app = setupApp(
        replies: {
          ('PUT', '/api/v1/coach/weekly_hours'): (_) =>
              jsonReply(200, readExample('coach_weekly_hours')),
        },
      );
      await open(t, app);
      app.container
          .read(routerProvider)
          .go(Routes.fromSettings(Routes.setupHours));
      await t.pumpAndSettle();
      await t.tap(find.text('Fri'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add hours'));
      await t.pumpAndSettle();
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.settings,
      );
    });

    testPhone('To is always an hour or more after From', (t) async {
      final app = setupApp();
      await open(t, app, Routes.setupHours);
      await t.tap(find.text('Fri'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add hours'));
      await t.pumpAndSettle();
      Future<void> pick(String was, String now) async {
        await t.tap(find.text(was).last);
        await t.pumpAndSettle();
        await t.ensureVisible(find.text(now).last);
        await t.pumpAndSettle();
        await t.tap(find.text(now).last);
        await t.pumpAndSettle();
      }

      // 9:00 am to 12:00 pm: a later From takes To along.
      await pick('9:00 am', '12:30 pm');
      expect(find.text('1:30 pm'), findsOneWidget);
      await t.tap(find.text('1:30 pm'));
      await t.pumpAndSettle();
      expect(find.text('1:00 pm'), findsNothing);
      await t.tap(find.text('2:00 pm').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.text('12:30 pm – 2:00 pm'), findsOneWidget);
    });

    testPhone('hours changed and not saved are asked about before leaving', (
      t,
    ) async {
      final app = setupApp();
      await open(t, app, Routes.setupHours);
      // A day opened and left as it was is no change.
      await t.tap(find.text('Mon'));
      await t.pumpAndSettle();
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(TypedText.asksBeforeRefresh, isFalse);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Get set up'), findsOneWidget);

      await t.tap(find.text('Weekly hours'));
      await t.pumpAndSettle();
      await t.tap(find.text('Mon'));
      await t.pumpAndSettle();
      await t.tap(find.text('Day off').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(TypedText.asksBeforeRefresh, isTrue);
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await t.tap(find.text('Keep editing'));
      await t.pumpAndSettle();
      expect(find.text('Save and continue'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(find.text('Get set up'), findsOneWidget);
    });

    testPhone('hours changed and not saved are back after the phone closed the '
        'app, also when it opens with no signal first', (t) async {
      void go(List<AppLifecycleState> states) =>
          states.forEach(t.binding.handleAppLifecycleStateChanged);
      const away = [AppLifecycleState.inactive, AppLifecycleState.hidden];
      const back = [AppLifecycleState.inactive, AppLifecycleState.resumed];
      const line =
          "The hours you changed are still here. They aren't saved "
          'yet.';
      final app = setupApp();
      await open(t, app, Routes.setupHours);
      go(away);
      await t.pump();
      expect(await app.changedHours.read(), isNull);
      go(back);
      await t.tap(find.text('Tue'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('hours-also-all')));
      await t.pumpAndSettle();
      await t.tap(find.text('Set for every day'));
      await t.pumpAndSettle();
      final week = [
        for (final e in find.textContaining(RegExp('am|pm')).evaluate())
          (e.widget as Text).data,
      ];
      expect(find.text(line), findsNothing);
      go(away);
      await t.pump();
      final kept = await app.changedHours.read();
      go(back);

      // The app starts again on the same phone.
      final offline = setupApp(
        replies: {
          ('GET', '/api/v1/coach/weekly_hours'): (o) =>
              throw DioException.connectionError(
                requestOptions: o,
                reason: 'no signal',
              ),
        },
      );
      await offline.changedHours.write(kept!);
      await open(t, offline, Routes.setupHours);
      go(away);
      await t.pump();
      final still = await offline.changedHours.read();
      go(back);

      final again = setupApp();
      await again.changedHours.write(still!);
      await open(t, again, Routes.setupHours);
      expect(find.text(line), findsOneWidget);
      expect([
        for (final e in find.textContaining(RegExp('am|pm')).evaluate())
          (e.widget as Text).data,
      ], week);

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(await again.changedHours.read(), isNull);
    });

    testPhone('a day works from the keyboard and with a screen reader', (
      t,
    ) async {
      final app = setupApp();
      await open(t, app, Routes.setupHours);
      final semantics = t.ensureSemantics();
      final tuesday = find.bySemanticsLabel(RegExp('^Tue, '));
      expect(
        t.getSemantics(tuesday),
        isSemantics(isButton: true, hasTapAction: true),
      );
      semantics.dispose();

      // Tab to the first day: the ring shows round it, inside the card's own
      // edge.
      final ring = find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.position == DecorationPosition.foreground &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).border ==
                Border.all(
                  color: HiCoachColors.brand.emerald700,
                  width: 2,
                  strokeAlign: -2,
                ),
      );
      for (var i = 0; i < 6 && ring.evaluate().isEmpty; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      }
      expect(
        find.descendant(of: ring, matching: find.text('Mon')),
        findsOneWidget,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('Done'), findsOneWidget);
    });

    testPhone('Day off clears a day', (t) async {
      final app = setupApp();
      await open(t, app, Routes.setupHours);
      await t.tap(find.text('Tue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Day off').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.text('Day off'), findsNWidgets(2));
    });

    testPhone('the hours of one day can be set for every day', (t) async {
      final app = setupApp(
        replies: {
          ('PUT', '/api/v1/coach/weekly_hours'): (_) =>
              jsonReply(200, readExample('coach_weekly_hours')),
        },
      );
      await open(t, app, Routes.setupHours);
      await t.tap(find.text('Tue'));
      await t.pumpAndSettle();
      expect(find.text('Same hours on'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('hours-also-all')));
      await t.pumpAndSettle();
      expect(find.text('Clear'), findsOneWidget);
      expect(find.text('Done'), findsNothing);
      await t.tap(find.text('Set for every day'));
      await t.pumpAndSettle();
      expect(find.text('5:00 pm – 9:00 pm'), findsNWidgets(7));
      expect(find.text('Day off'), findsNothing);
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      final sent =
          app.requestsTo('PUT', '/api/v1/coach/weekly_hours').single.data
              as Map<String, dynamic>;
      final days = sent['days'] as List<Object?>;
      for (var i = 0; i < 7; i++) {
        expect(days[i], {
          'weekday': i + 1,
          'blocks': [
            {'starts': '17:00', 'ends': '21:00'},
          ],
        });
      }
    });

    testPhone('the days to copy to have one text size on a small phone with '
        'text at 200%', (t) async {
      await t.runAsync(loadAppFonts);
      await open(t, setupApp(), Routes.setupHours);
      await t.tap(find.text('Tue'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('hours-also-3')));
      await smallPhoneLargeText(t);
      final heights = {
        for (final day in [1, 3, 4, 5, 6, 7])
          (t
                      .getRect(
                        find.descendant(
                          of: find.byKey(ValueKey('hours-also-$day')),
                          matching: find.byType(Text),
                          skipOffstage: false,
                        ),
                      )
                      .height *
                  10)
              .round(),
      };
      expect(heights, hasLength(1));
    });

    testPhone('the hours of one day can be set for the days ticked only', (
      t,
    ) async {
      final app = setupApp(
        replies: {
          ('PUT', '/api/v1/coach/weekly_hours'): (_) =>
              jsonReply(200, readExample('coach_weekly_hours')),
        },
      );
      await open(t, app, Routes.setupHours);
      await t.tap(find.text('Fri'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add hours'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('hours-also-6')));
      await t.pumpAndSettle();
      expect(find.text('Set for Fri and 1 more day'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('hours-also-7')));
      await t.pumpAndSettle();
      await t.tap(find.text('Set for Fri and 2 more days'));
      await t.pumpAndSettle();
      // Fri, Sat and Sun have the new hours; Mon and Wed keep their mornings.
      expect(find.text('9:00 am – 12:00 pm'), findsNWidgets(3));
      expect(find.text('7:00 am – 10:00 am'), findsNWidgets(2));
      expect(find.text('7:00 am – 11:00 am'), findsNothing);
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      final sent =
          app.requestsTo('PUT', '/api/v1/coach/weekly_hours').single.data
              as Map<String, dynamic>;
      final days = sent['days'] as List<Object?>;
      for (final i in [4, 5, 6]) {
        expect(days[i], {
          'weekday': i + 1,
          'blocks': [
            {'starts': '09:00', 'ends': '12:00'},
          ],
        });
      }
      expect(days[1], {
        'weekday': 2,
        'blocks': [
          {'starts': '17:00', 'ends': '21:00'},
        ],
      });
    });

    testPhone('a day off is copied too, and a tick can be taken back', (
      t,
    ) async {
      final app = setupApp();
      await open(t, app, Routes.setupHours);
      await t.tap(find.text('Tue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Day off').last);
      await t.pumpAndSettle();
      expect(find.text('Also a day off on'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('hours-also-4')));
      await t.tap(find.byKey(const ValueKey('hours-also-1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('hours-also-1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Set for Tue and 1 more day'));
      await t.pumpAndSettle();
      // Tue, Thu and the Fri that was off already; Mon keeps its hours.
      expect(find.text('Day off'), findsNWidgets(3));
      expect(find.text('7:00 am – 10:00 am'), findsNWidgets(2));
    });

    // A new coach's first day, 25 Dec 2026.
    testPhone('with every day off, only hours are offered to other days', (
      t,
    ) async {
      final week = readExample('coach_weekly_hours')! as Map<String, dynamic>;
      final app = setupApp(
        replies: {
          ('GET', '/api/v1/coach/weekly_hours'): (_) => jsonReply(200, {
            ...week,
            'days': [
              for (final day in week['days'] as List<Object?>)
                {...day! as Map<String, dynamic>, 'blocks': <Object?>[]},
            ],
          }),
        },
      );
      await open(t, app, Routes.setupHours);
      await t.tap(find.text('Mon'));
      await t.pumpAndSettle();
      expect(find.text('Also a day off on'), findsNothing);
      expect(find.text('Every day'), findsNothing);
      await t.tap(find.text('Add hours'));
      await t.pumpAndSettle();
      expect(find.text('Same hours on'), findsOneWidget);
      expect(find.text('Every day'), findsOneWidget);
    });

    testPhone('a refused week shows the API message and stays', (t) async {
      final app = setupApp(
        replies: {
          ('PUT', '/api/v1/coach/weekly_hours'): (_) =>
              errorReply(422, 'invalid_hours'),
        },
      );
      await open(t, app, Routes.setupHours);
      await t.tap(find.text('Save and continue'));
      await t.pumpAndSettle();
      expect(find.text('test message for invalid_hours'), findsOneWidget);
      expect(find.text('2 of 6 done'), findsOneWidget);
    });
  });

  // First week in the browser, 24 Dec 2026.
  testPhone('Enter in the rate box saves it, and a rate typed is asked about '
      'before Back loses it', (t) async {
    final app = setupApp(
      replies: {
        ('GET', '/api/v1/coach/sports'): (_) => jsonReply(200, _oneUnrated()),
        ('PATCH', '/api/v1/coach/sports/$_pickleball'): (_) =>
            jsonReply(200, _oneUnrated()),
      },
    );
    await open(t, app, Routes.setupRate);
    await t.enterText(find.byType(TextField), '90');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await t.tap(find.text('Keep writing'));
    await t.pumpAndSettle();

    await t.showKeyboard(find.byType(TextField));
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/sports/$_pickleball'),
      hasLength(1),
    );
    expect(find.text('Leave without saving?'), findsNothing);
  });
}
