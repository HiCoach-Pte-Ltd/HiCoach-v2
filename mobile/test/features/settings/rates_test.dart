import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/hc_text_field.dart';
import 'package:hi_coach/core/widgets/typed_text.dart';
import 'package:hi_coach/features/settings/price_models.dart';
import 'package:hi_coach/features/settings/rates_screen.dart'
    show classRatesLine;
import 'package:material_ui/material_ui.dart'
    show
        DropdownButtonFormField,
        FilledButton,
        OutlinedButton,
        Size,
        TextField,
        ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

const _tennis = '6f1d2c3a-0c55-4a8e-9d1e-2b7c5a9e1f01';
const _pickleball = '9a7c4e21-3b6d-4f0a-8e5c-1d2b3c4d5e02';
final _shown =
    (readExample('coach_price_change')! as Map<String, dynamic>)['shown']
        as String;
const _chloe = '4c2a8e60-1f3b-4d5c-9e7a-0b2c4d6e8f13';
const _classRatesPath = '/api/v1/coach/sports/$_tennis/class_rates';
const _rise = '8d3f1b72-5e6a-4c7b-9d8e-1f2a3b4c5d60';

/// A signed-in coach: the examples answer, and any of [replies] (by method
/// and path) answers instead.
TestApp ratesApp({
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
      ('GET', '/api/v1/coach/sports') => jsonReply(
        200,
        readExample('coach_sports'),
      ),
      ('GET', '/api/v1/coach/sports/$_tennis/price_change') => jsonReply(
        200,
        readExample('coach_price_change'),
      ),
      ('PATCH', '/api/v1/coach/sports/$_tennis') => jsonReply(
        200,
        readExample('coach_sport_rate'),
      ),
      ('PUT', _classRatesPath) => jsonReply(200, readExample('coach_sports')),
      ('GET', '/api/v1/coach/price_changes') => jsonReply(
        200,
        readExample('coach_price_changes'),
      ),
      ('DELETE', '/api/v1/coach/price_changes/$_rise') => jsonReply(200, {
        'price_changes': <Object?>[],
      }),
      ('GET', priceAdvicePath) => jsonReply(200, priceAdviceJson),
      _ => errorReply(404, 'not_found'),
    };
  },
);

/// Opens Settings' Sports and rates over Home.
Future<void> openRates(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.settingsRates);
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

Finder rateBox() => find.descendant(
  of: find.byKey(const ValueKey('price-rate')),
  matching: find.byType(TextField),
);

/// What S$80 does, the rate Tennis has: nothing to Ravi's weekly lesson, and a
/// rise for Chloe's, kept at S$70, unless [chloeToo].
ResponseBody rateNowReply({bool chloeToo = false}) {
  final json = readExample('coach_price_change')! as Map<String, dynamic>
    ..['hourly_rate_cents'] = 8000;
  final rows = [
    for (final s in json['series'] as List) s as Map<String, dynamic>,
  ];
  rows[0].addAll({'change': 'same', 'line': 'Already S\$80 an hour.'});
  rows[1]['planned_line'] = null;
  rows[1].addAll(
    chloeToo
        ? {'change': 'same', 'line': 'Already S\$80 an hour.'}
        : {'rate_label': 'S\$70 an hour'},
  );
  return jsonReply(200, json);
}

/// Opens Tennis's price sheet and asks what S$90 would do.
Future<void> askNinety(WidgetTester t, TestApp app) async {
  await openRates(t, app);
  await t.tap(find.byKey(const ValueKey('rate-$_tennis')));
  await t.pumpAndSettle();
  await t.enterText(rateBox(), '90');
  await t.tap(find.text('Continue'));
  await t.pumpAndSettle();
}

/// The tennis class rates, from Settings' Sports and rates.
Future<void> openClassRates(WidgetTester t, TestApp app) async {
  await openRates(t, app);
  await t.tap(find.byKey(const ValueKey('class-rates-$_tennis')));
  await t.pumpAndSettle();
}

Finder classRateBox(int students, {String label = 'Each student'}) =>
    find.descendant(
      of: find.descendant(
        of: find.byKey(ValueKey('class-rate-$students')),
        matching: find.widgetWithText(HcTextField, label),
      ),
      matching: find.byType(TextField),
    );

Finder wholeClassBox(int students) =>
    classRateBox(students, label: 'Whole class');

/// The sports example, with tennis's class rates replaced.
Map<String, dynamic> sportsWithClassRates(List<Map<String, int>>? rates) {
  final json = readExample('coach_sports')! as Map<String, dynamic>;
  final tennis = (json['sports'] as List).first as Map<String, dynamic>;
  rates == null ? tennis.remove('class_rates') : tennis['class_rates'] = rates;
  return json;
}

bool saveEnabled(WidgetTester t) =>
    t
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Save new rate'),
        )
        .onPressed !=
    null;

void main() {
  test('the examples parse', () {
    final p = PricePreview.fromJson(
      readExample('coach_price_change')! as Map<String, dynamic>,
    );
    expect(p.sportName, 'Tennis');
    expect(p.earliestRiseOn, DateTime.utc(2026, 12, 27));
    expect(p.series.map((s) => s.rises), [true, true]);
    expect(p.series.last.plannedLine, isNotNull);
    final rises = PlannedRise.listFromJson(
      readExample('coach_price_changes')! as Map<String, dynamic>,
    );
    expect(rises.single.series, ['Ravi, Mondays at 7:00 pm']);
  });

  testPhone('one page has each sport with its rates, adding a sport, and the '
      'planned rises', (t) async {
    final app = ratesApp();
    await openRates(t, app);
    expect(find.text('Sports and rates'), findsOneWidget);
    expect(find.text('Tennis'), findsNWidgets(2)); // The sport, and its rise.
    expect(find.text('Pickleball'), findsOneWidget);
    expect(find.text('Add another sport'), findsOneWidget);
    expect(find.text('S\$80 an hour'), findsOneWidget);
    expect(find.text('Rate not set yet'), findsOneWidget);
    // Tennis has a rate, so it has both rows; Pickleball has only its own.
    expect(find.text('Private lesson'), findsNWidgets(2));
    expect(find.text('Group class'), findsOneWidget);
    expect(find.byTooltip('Stop teaching Tennis'), findsOneWidget);
    expect(
      find.text('A rise to S\$90 an hour starts on Sun 27 Dec.'),
      findsOneWidget,
    );
    expect(find.text('Ravi, Mondays at 7:00 pm'), findsOneWidget);
  });

  testPhone('a sport is added here, and one without a rate opens the Rate '
      'step', (t) async {
    final app = ratesApp(
      replies: {
        ('POST', '/api/v1/coach/sports'): (_) =>
            jsonReply(201, readExample('coach_sports')),
      },
    );
    await openRates(t, app);
    await t.tap(find.text('Badminton'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Padel');
    await t.tap(find.text('Add'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '/api/v1/coach/sports').map((r) => r.data), [
      {'sport_id': '7e2f9a31-4c5d-4e6f-8a9b-0c1d2e3f4a30'},
      {'name': 'Padel'},
    ]);

    await t.tap(find.byKey(const ValueKey('rate-$_pickleball')));
    await t.pumpAndSettle();
    expect(find.text('Your rate'), findsOneWidget);
  });

  testPhone('a sport is removed here once the coach says so; a refusal shows '
      'under that sport', (t) async {
    var refuse = true;
    final app = ratesApp(
      replies: {
        ('DELETE', '/api/v1/coach/sports/$_tennis'): (_) {
          if (refuse) return errorReply(409, 'sport_in_use');
          final json = readExample('coach_sports')! as Map<String, dynamic>;
          (json['sports'] as List).removeAt(0);
          return jsonReply(200, json);
        },
      },
    );
    await openRates(t, app);
    Future<void> stop() async {
      await t.tap(find.byTooltip('Stop teaching Tennis'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(OutlinedButton, 'Stop teaching Tennis'));
      await t.pumpAndSettle();
    }

    await stop();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sport-$_tennis')),
        matching: find.text('test message for sport_in_use'),
      ),
      findsOneWidget,
    );

    refuse = false;
    await stop();
    expect(find.byKey(const ValueKey('sport-$_tennis')), findsNothing);
    expect(find.byKey(const ValueKey('sport-$_pickleball')), findsOneWidget);
  });

  testPhone('the price sheet starts with the rate now, and Continue goes back '
      'with nothing saved when every weekly lesson has it', (t) async {
    final app = ratesApp(
      replies: {
        ('GET', '/api/v1/coach/sports/$_tennis/price_change'): (_) =>
            rateNowReply(chloeToo: true),
      },
    );
    await openRates(t, app);
    await t.tap(find.byKey(const ValueKey('rate-$_tennis')));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(rateBox()).controller!.text, '80');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(rateBox(), findsNothing);
    expect(find.byKey(const ValueKey('rate-$_tennis')), findsOneWidget);
    expect(app.requestsTo('PATCH', '/api/v1/coach/sports/$_tennis'), isEmpty);
  });

  testPhone('going back while the rate now is looked at closes one page only', (
    t,
  ) async {
    final gate = Completer<void>();
    final app = ratesApp();
    final reply = app.adapter.reply;
    app.adapter.reply = (o) => o.path.endsWith('/price_change')
        ? gate.future.then((_) => rateNowReply(chloeToo: true))
        : reply(o);
    await openRates(t, app);
    await t.tap(find.byKey(const ValueKey('rate-$_tennis')));
    await t.pumpAndSettle();
    await t.tap(find.text('Continue'));
    await t.pump();
    await t.tap(find.byTooltip('Back'));
    await t.pump();
    gate.complete();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('rate-$_tennis')), findsOneWidget);
  });

  testPhone('a weekly lesson kept at a lower price can be brought up to the '
      'rate now', (t) async {
    final app = ratesApp(
      replies: {
        ('GET', '/api/v1/coach/sports/$_tennis/price_change'): (_) =>
            rateNowReply(),
      },
    );
    await openRates(t, app);
    await t.tap(find.byKey(const ValueKey('rate-$_tennis')));
    await t.pumpAndSettle();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(rateBox(), findsOneWidget);
    // New bookings have this rate already.
    expect(find.text('New bookings only'), findsNothing);

    await t.tap(find.byKey(const ValueKey('applies-some_series')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('series-$_chloe')));
    await t.pumpAndSettle();
    await t.tap(find.text('Save new rate'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/sports/$_tennis').single.data,
      {
        'hourly_rate_cents': 8000,
        'applies_to': 'some_series',
        'series_ids': [_chloe],
        'starts_on': '2026-12-27',
        'shown': _shown,
      },
    );
  });

  testPhone('the price sheet says what the coach receives; Use takes the '
      'suggested rate and starts over', (t) async {
    final app = ratesApp();
    await askNinety(t, app);
    expect(find.text('Save new rate'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', priceAdvicePath).last.queryParameters, {
      'rate_cents': '9000',
    });
    expect(
      find.text(priceAdviceJson['receive_line']! as String),
      findsOneWidget,
    );

    await t.tap(find.text('Use S\$85'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(rateBox()).controller!.text, '85');
    // What Continue showed was about S$90: the coach continues again.
    expect(find.text('Save new rate'), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
  });

  testPhone('a rise for some classes sends them and the start day', (t) async {
    final app = ratesApp();
    await askNinety(t, app);
    expect(
      app
          .requestsTo('GET', '/api/v1/coach/sports/$_tennis/price_change')
          .single
          .queryParameters,
      {'hourly_rate_cents': '9000'},
    );
    expect(find.text('Ravi, Mondays at 7:00 pm'), findsOneWidget);
    expect(find.textContaining('Replaces: A rise to S\$85'), findsOneWidget);
    // Nothing chosen yet.
    expect(saveEnabled(t), isFalse);

    await t.tap(find.byKey(const ValueKey('applies-some_series')));
    await t.pumpAndSettle();
    expect(saveEnabled(t), isFalse);
    expect(find.text('Tick the lessons the new rate reaches.'), findsOne);
    expect(find.text('Rises start'), findsNothing);

    await t.tap(find.byKey(const ValueKey('series-$_chloe')));
    await t.pumpAndSettle();
    expect(find.text('Rises start'), findsOneWidget);
    expect(find.text('Sun 27 Dec'), findsOneWidget);
    expect(find.text('Keeps S\$80 an hour.'), findsOneWidget); // Ravi
    // Chloe is ticked, so this takes the place of the rise planned before.
    expect(find.textContaining('Replaces: A rise to S\$85'), findsOneWidget);
    expect(saveEnabled(t), isTrue);

    await t.tap(find.text('Save new rate'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/sports/$_tennis').single.data,
      {
        'hourly_rate_cents': 9000,
        'applies_to': 'some_series',
        'series_ids': [_chloe],
        'starts_on': '2026-12-27',
        'shown': _shown,
      },
    );
    // Back on Sports and rates, with what changed.
    expect(
      find.text('Tennis is now S\$90 an hour for new bookings.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('rate-done')), findsOneWidget);
    // The list of planned rises, which this rise is now in, is read again.
    expect(app.requestsTo('GET', '/api/v1/coach/price_changes'), hasLength(2));
  });

  testPhone('another start day is asked about, and sent', (t) async {
    final app = ratesApp(
      replies: {
        ('GET', '/api/v1/coach/sports/$_tennis/price_change'): (o) =>
            jsonReply(200, {
              ...readExample('coach_price_change')! as Map<String, dynamic>,
              'rises_from_on': o.queryParameters['starts_on'] ?? '2026-12-27',
            }),
      },
    );
    await askNinety(t, app);
    await t.tap(find.byKey(const ValueKey('applies-all_series')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('price-start')));
    await t.pumpAndSettle();
    await t.tap(find.text('30'));
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('Wed 30 Dec'), findsOneWidget);
    await t.tap(find.text('Save new rate'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/sports/$_tennis').single.data,
      containsPair('starts_on', '2026-12-30'),
    );
  });

  testPhone('another rate typed asks again which lessons it reaches', (
    t,
  ) async {
    final app = ratesApp();
    await askNinety(t, app);
    await t.tap(find.byKey(const ValueKey('applies-all_series')));
    await t.pumpAndSettle();
    expect(saveEnabled(t), isTrue);
    await t.enterText(rateBox(), '95');
    await t.pump();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(saveEnabled(t), isFalse);
  });

  testPhone('while a rate is checked no other can be typed over it: Save is '
      'for the rate in the box', (t) async {
    final gate = Completer<void>();
    final app = ratesApp();
    final reply = app.adapter.reply;
    app.adapter.reply = (o) => o.path.endsWith('/price_change')
        ? gate.future.then((_) => reply(o))
        : reply(o);
    await openRates(t, app);
    await t.tap(find.byKey(const ValueKey('rate-$_tennis')));
    await t.pumpAndSettle();
    await t.enterText(rateBox(), '90');
    await t.tap(find.text('Continue'));
    await t.pump(const Duration(seconds: 1));
    if (t.widget<TextField>(rateBox()).enabled ?? true) {
      await t.enterText(rateBox(), '95');
    }
    // The suggested rate would do the same.
    await t.tap(find.text('Use S\$85'), warnIfMissed: false);
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('Save new rate'), findsOneWidget);
    expect(t.widget<TextField>(rateBox()).controller!.text, '90');
    // It can be changed again, and is asked about anew.
    await t.enterText(rateBox(), '95');
    await t.pumpAndSettle();
    expect(find.text('Save new rate'), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
  });

  testPhone('a list that has changed since is shown again with what the API '
      'says, and one more press saves', (t) async {
    var asked = 0;
    final app = ratesApp(
      replies: {
        ('GET', '/api/v1/coach/sports/$_tennis/price_change'): (_) =>
            jsonReply(200, {
              ...readExample('coach_price_change')! as Map<String, dynamic>,
              'shown': 'list ${++asked}',
            }),
        ('PATCH', '/api/v1/coach/sports/$_tennis'): (o) =>
            (o.data as Map)['shown'] == 'list 1'
            ? errorReply(409, 'shown_changed')
            : jsonReply(200, readExample('coach_sport_rate')),
      },
    );
    await askNinety(t, app);
    await t.tap(find.byKey(const ValueKey('applies-all_series')));
    await t.pumpAndSettle();
    await t.tap(find.text('Save new rate'));
    await t.pumpAndSettle();
    expect(find.text('test message for shown_changed'), findsOneWidget);
    await t.tap(find.text('Save new rate'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('rate-done')), findsOneWidget);
  });

  testPhone('new bookings only reaches no class and has no start day', (
    t,
  ) async {
    final app = ratesApp();
    await askNinety(t, app);
    await t.tap(find.byKey(const ValueKey('applies-new_bookings')));
    await t.pumpAndSettle();
    expect(find.text('Rises start'), findsNothing);
    expect(find.text('Keeps S\$80 an hour.'), findsOneWidget); // Ravi
    // Chloe's rise was planned before, and still goes ahead.
    expect(find.text('Now S\$80 an hour.'), findsOneWidget);
    expect(
      find.textContaining('Still planned: A rise to S\$85'),
      findsOneWidget,
    );
    expect(find.textContaining('Replaces:'), findsNothing);
    await t.tap(find.text('Save new rate'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('PATCH', '/api/v1/coach/sports/$_tennis').single.data,
      {
        'hourly_rate_cents': 9000,
        'applies_to': 'new_bookings',
        'shown': _shown,
      },
    );
  });

  testPhone("the price sheet offers Try again when the sports can't be read", (
    t,
  ) async {
    var down = true;
    final app = ratesApp(
      replies: {
        ('GET', '/api/v1/coach/sports'): (_) => down
            ? errorReply(503, 'unavailable')
            : jsonReply(200, readExample('coach_sports')),
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.priceChange(_tennis));
    // At once, not after the 40 seconds the app goes on trying by itself.
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text("Couldn't load your sports."), findsOneWidget);
    down = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(rateBox(), findsOneWidget);
  });

  testPhone("the class rates offer Try again when the sports can't be read", (
    t,
  ) async {
    var down = true;
    final app = ratesApp(
      replies: {
        ('GET', '/api/v1/coach/sports'): (_) => down
            ? errorReply(503, 'unavailable')
            : jsonReply(200, readExample('coach_sports')),
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.classRates(_tennis));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text("Couldn't load your sports."), findsOneWidget);
    down = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't load your sports."), findsNothing);
    expect(find.byType(TextField), findsWidgets);
  });

  testPhone('both rate forms, opened by their own address, go to Sports and '
      'rates once saved', (t) async {
    final app = ratesApp();
    await app.pump(t);
    final router = app.container.read(routerProvider);

    router.go(Routes.priceChange(_tennis));
    await t.pumpAndSettle();
    await t.enterText(rateBox(), '90');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('applies-new_bookings')));
    await t.pumpAndSettle();
    await t.tap(find.text('Save new rate'));
    await t.pumpAndSettle();
    expect(router.state.uri.toString(), Routes.settingsRates);

    router.go(Routes.classRates(_tennis));
    await t.pumpAndSettle();
    await t.tap(find.text('Save rates'));
    await t.pumpAndSettle();
    expect(app.requestsTo('PUT', _classRatesPath), hasLength(1));
    expect(router.state.uri.toString(), Routes.settingsRates);
  });

  testPhone('a refused rate shows the message; typing again starts over', (
    t,
  ) async {
    final app = ratesApp(
      replies: {
        ('GET', '/api/v1/coach/sports/$_tennis/price_change'): (_) =>
            errorReply(422, 'invalid_rate'),
      },
    );
    await askNinety(t, app);
    expect(find.text('test message for invalid_rate'), findsOneWidget);
    expect(find.text('Save new rate'), findsNothing);
    await t.enterText(rateBox(), '95');
    await t.pump();
    expect(find.text('test message for invalid_rate'), findsNothing);
  });

  testPhone('a rise called off on another phone leaves the list', (t) async {
    var off = false;
    final app = ratesApp(
      replies: {
        ('GET', '/api/v1/coach/price_changes'): (_) => off
            ? jsonReply(200, {'price_changes': <Object?>[]})
            : jsonReply(200, readExample('coach_price_changes')),
        ('DELETE', '/api/v1/coach/price_changes/$_rise'): (_) =>
            errorReply(409, 'not_planned'),
      },
    );
    await openRates(t, app);
    off = true;
    await t.tap(find.text('Call off'));
    await t.pumpAndSettle();
    await t.tap(find.text('Call it off'));
    await t.pumpAndSettle();
    expect(find.text('test message for not_planned'), findsOneWidget);
    expect(find.text('Planned rises'), findsNothing);
  });

  testPhone('a planned rise can be called off', (t) async {
    final app = ratesApp();
    await openRates(t, app);
    await t.tap(find.text('Call off'));
    await t.pumpAndSettle();
    expect(find.text('Call off this rise?'), findsOneWidget);
    await t.tap(find.text('Keep it'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('DELETE', '/api/v1/coach/price_changes/$_rise'),
      isEmpty,
    );
    expect(find.text('Planned rises'), findsOneWidget);

    await t.tap(find.text('Call off'));
    await t.pumpAndSettle();
    await t.tap(find.text('Call it off'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('DELETE', '/api/v1/coach/price_changes/$_rise'),
      hasLength(1),
    );
    expect(find.text('Planned rises'), findsNothing);
  });

  group('group class rates', () {
    test('say the sizes and what each student pays, in one line', () {
      expect(classRatesLine(const {}), 'Not set yet');
      expect(classRatesLine(const {2: 6000}), r'2 students, S$60 each');
      expect(
        classRatesLine(const {2: 5000, 3: 5000}),
        r'2 to 3 students, S$50 each',
      );
      expect(
        classRatesLine(const {2: 6000, 3: 5000, 4: 5550}),
        r'2 to 4 students, S$50 to S$60 each',
      );
      // The dearest isn't always the smallest class.
      expect(
        classRatesLine(const {2: 5000, 3: 6000}),
        r'2 to 3 students, S$50 to S$60 each',
      );
    });

    testPhone('are listed for each sport with an hourly rate', (t) async {
      await openRates(t, ratesApp());
      expect(find.text(r'2 to 3 students, S$50 to S$60 each'), findsOneWidget);
      // Pickleball waits for its hourly rate, so only tennis is listed.
      expect(find.text('Not set yet'), findsNothing);
    });

    testPhone('start from the saved ones; a bigger class needs its rate', (
      t,
    ) async {
      final app = ratesApp();
      await openClassRates(t, app);
      expect(find.text('Group class rates for Tennis'), findsOneWidget);
      expect(t.widget<TextField>(classRateBox(2)).controller!.text, '60');
      expect(t.widget<TextField>(classRateBox(3)).controller!.text, '50');
      expect(classRateBox(4), findsNothing);
      expect(
        find.text(
          r'One student on their own pays your hourly rate, S$80 an hour.',
        ),
        findsOneWidget,
      );

      await t.tap(find.byType(DropdownButtonFormField<int>));
      await t.pumpAndSettle();
      await t.tap(find.text('4').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Save rates'));
      await t.pumpAndSettle();
      expect(find.text('Type a rate for every class size.'), findsOneWidget);
      expect(app.requestsTo('PUT', _classRatesPath), isEmpty);

      await t.enterText(classRateBox(4), '55.50');
      await t.pumpAndSettle();
      // The box the coach is in says what they receive from each student.
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', priceAdvicePath).last.queryParameters, {
        'rate_cents': '5550',
        'per': 'student',
      });
      expect(
        find.text(priceAdviceJson['receive_line']! as String),
        findsOneWidget,
      );
      await t.tap(find.text('Save rates'));
      await t.pumpAndSettle();
      expect(app.requestsTo('PUT', _classRatesPath).single.data, {
        'rates': [
          {'students': 2, 'hourly_rate_cents': 6000},
          {'students': 3, 'hourly_rate_cents': 5000},
          {'students': 4, 'hourly_rate_cents': 5550},
        ],
        'changed': [4],
      });
      // Back on Sports and rates.
      expect(find.text('Add another sport'), findsOneWidget);
    });

    testPhone('are typed for each student or for the whole class', (t) async {
      final app = ratesApp();
      await openClassRates(t, app);
      String text(Finder box) => t.widget<TextField>(box).controller!.text;
      // The saved rates, S$60 and S$50 each.
      expect(text(wholeClassBox(2)), '120');
      expect(text(wholeClassBox(3)), '150');

      await t.enterText(classRateBox(2), '65.50');
      await t.pump();
      expect(text(wholeClassBox(2)), '131');
      await t.enterText(wholeClassBox(2), '130');
      await t.pump();
      expect(text(classRateBox(2)), '65');
      // Another class size keeps its own.
      expect(text(classRateBox(3)), '50');

      // Emptied, or not an amount: the other box doesn't keep an old price.
      await t.enterText(wholeClassBox(3), '');
      await t.pump();
      expect(text(classRateBox(3)), '');
      await t.enterText(classRateBox(3), 'abc');
      await t.pump();
      expect(text(wholeClassBox(3)), '');

      // Everybody pays the same cents, and never more than the coach typed.
      await t.enterText(wholeClassBox(3), '100');
      await t.pump();
      expect(text(wholeClassBox(3)), '100');
      expect(text(classRateBox(3)), '33.33');
      const uneven =
          r"S$100 doesn't split evenly. Each student pays S$33.33, so the "
          r'class pays S$99.99.';
      expect(find.text(uneven), findsOneWidget);

      await t.tap(find.text('Save rates'));
      await t.pumpAndSettle();
      expect(app.requestsTo('PUT', _classRatesPath).single.data, {
        'rates': [
          {'students': 2, 'hourly_rate_cents': 6500},
          {'students': 3, 'hourly_rate_cents': 3333},
        ],
        'changed': [2, 3],
      });
    });

    testPhone('typed in either box, a price counts as unsaved until it is the '
        'saved one', (t) async {
      await openClassRates(t, ratesApp());
      Future<bool> unsaved(Finder box, String text) async {
        await t.enterText(box, text);
        await t.pump();
        return TypedText.anywhere;
      }

      expect(TypedText.anywhere, isFalse);
      // S$60 each is saved.
      expect(await unsaved(wholeClassBox(2), '130'), isTrue);
      expect(await unsaved(classRateBox(2), '60'), isFalse);
      expect(await unsaved(classRateBox(2), '65'), isTrue);
      expect(await unsaved(wholeClassBox(2), '120'), isFalse);
      expect(await unsaved(wholeClassBox(2), '130'), isTrue);
    });

    testPhone('a price for each student that is suggested changes the whole '
        "class's too", (t) async {
      await openClassRates(t, ratesApp());
      await t.enterText(wholeClassBox(2), '160');
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      await t.tap(find.text(r'Use S$85'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(classRateBox(2)).controller!.text, '85');
      expect(t.widget<TextField>(wholeClassBox(2)).controller!.text, '170');
    });

    testPhone('say the class size of each box to a screen reader', (t) async {
      final handle = t.ensureSemantics();
      await openClassRates(t, ratesApp());
      expect(find.bySemanticsLabel('2 students, each student'), findsOne);
      expect(find.bySemanticsLabel('3 students, whole class'), findsOne);
      handle.dispose();
    });

    testPhone('say which sizes were changed or taken away', (t) async {
      final app = ratesApp();
      await openClassRates(t, app);
      await t.enterText(classRateBox(2), '65');
      await t.tap(find.byType(DropdownButtonFormField<int>));
      await t.pumpAndSettle();
      await t.tap(find.text('2').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Save rates'));
      await t.pumpAndSettle();
      expect(app.requestsTo('PUT', _classRatesPath).single.data, {
        'rates': [
          {'students': 2, 'hourly_rate_cents': 6500},
        ],
        'changed': [2, 3],
      });
    });

    testPhone('start with one empty box, from an older server too', (t) async {
      for (final rates in [<Map<String, int>>[], null]) {
        await openClassRates(
          t,
          ratesApp(
            replies: {
              ('GET', '/api/v1/coach/sports'): (_) =>
                  jsonReply(200, sportsWithClassRates(rates)),
            },
          ),
        );
        expect(t.widget<TextField>(classRateBox(2)).controller!.text, isEmpty);
        expect(classRateBox(3), findsNothing);
        expect(find.text('Remove these rates'), findsNothing);
      }
    });

    testPhone('are removed once the coach says so', (t) async {
      final app = ratesApp();
      await openClassRates(t, app);
      await t.tap(find.text('Remove these rates'));
      await t.pumpAndSettle();
      await t.tap(find.text('Keep them'));
      await t.pumpAndSettle();
      expect(app.requestsTo('PUT', _classRatesPath), isEmpty);

      await t.tap(find.text('Remove these rates'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(app.requestsTo('PUT', _classRatesPath).single.data, {
        'rates': <Object?>[],
      });
    });

    testPhone("a refusal shows the server's words and keeps the boxes", (
      t,
    ) async {
      final app = ratesApp(
        replies: {
          ('PUT', _classRatesPath): (_) => errorReply(409, 'rate_needed'),
        },
      );
      await openClassRates(t, app);
      await t.tap(find.text('Save rates'));
      await t.pumpAndSettle();
      expect(find.text('test message for rate_needed'), findsOneWidget);
      expect(t.widget<TextField>(classRateBox(2)).controller!.text, '60');
    });
  });
}
