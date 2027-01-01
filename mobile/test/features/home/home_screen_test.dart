import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/class_card.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:hi_coach/features/home/home_screen.dart';
import 'package:hi_coach/features/home/ranked_avatar.dart';
import 'package:hi_coach/features/schedule/requests_view.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:material_ui/material_ui.dart'
    show
        BoxDecoration,
        CircularProgressIndicator,
        Color,
        Container,
        CustomPaint,
        FilledButton,
        FractionallySizedBox,
        OutlinedButton,
        Scaffold,
        Size,
        Text,
        TextButton,
        ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../schedule/schedule_support.dart' show classCard;
import '../students/students_screen_test.dart' show loadAppFonts;

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

/// The coach_home example with dotted-path changes, e.g. `money.wallet_cents`.
Map<String, dynamic> home([Map<String, Object?> changes = const {}]) {
  final json = deepCopy(readExample('coach_home')) as Map<String, dynamic>;
  changes.forEach((path, value) {
    final keys = path.split('.');
    var node = json;
    for (final k in keys.take(keys.length - 1)) {
      node = node[k] as Map<String, dynamic>;
    }
    node[keys.last] = value;
  });
  return json;
}

Object? deepCopy(Object? v) => switch (v) {
  Map() => {for (final e in v.entries) e.key as String: deepCopy(e.value)},
  List() => [for (final e in v) deepCopy(e)],
  _ => v,
};

/// The 4 requests [home] counts.
Map<String, dynamic> requestsExample() =>
    deepCopy(readExample('coach_requests')) as Map<String, dynamic>;

/// Home with rain on Marcus's card: what the API sends after rain, or [dry].
Map<String, dynamic> homeWithRain({bool dry = false}) {
  final body = home();
  final rain = deepCopy(readExample('lesson_rain')) as Map<String, dynamic>;
  if (dry) rain['card_line'] = 'Thundery showers · no rain as of 8:45 am';
  (((body['today'] as Map)['lessons'] as List).first as Map)['rain'] = rain;
  return body;
}

/// A signed-in coach whose Home answers with [body] (or [homeReply]). The
/// requests list is [requests] (none unless given), and accepting or
/// declining a booking answers with what is left of it.
TestApp appWith(
  Object? body, {
  DateTime? now,
  DateTime Function()? clock,
  ResponseBody Function(RequestOptions)? homeReply,
  Map<String, dynamic>? requests,
}) => TestApp(
  token: 'tok',
  now: clock == null ? now ?? saturdayMorning : null,
  clock: clock,
  reply: (o) => switch ((o.method, o.path)) {
    (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
    (_, '/api/v1/coach/home') =>
      homeReply != null ? homeReply(o) : jsonReply(200, body),
    (_, '/api/v1/coach/earnings_trend') => jsonReply(
      200,
      readExample('coach_earnings_trend'),
    ),
    ('GET', '/api/v1/coach/requests') => jsonReply(
      200,
      requests ?? {'requests': <Object?>[]},
    ),
    ('POST', final path) when path.startsWith('/api/v1/coach/bookings/') =>
      jsonReply(200, {
        'requests': (requests?['requests'] as List<Object?>? ?? [])
            .skip(1)
            .toList(),
        'requests_waiting': 3,
        'declined_names': <Object?>[],
      }),
    _ => errorReply(404, 'not_found'),
  },
);

/// A widget test on a phone 390 wide and tall enough to lay out all of Home
/// (a real phone scrolls).
void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

void main() {
  testPhone('Home fills in the weather by itself once the server has read it', (
    t,
  ) async {
    var loads = 0;
    final app = appWith(
      null,
      homeReply: (_) {
        loads++;
        final body = home({'rain_loading': loads == 1});
        final lessons = (body['today'] as Map)['lessons'] as List;
        (lessons.first as Map)['rain'] = loads == 1
            ? null
            : readExample('lesson_rain');
        return jsonReply(200, body);
      },
    );
    await app.pump(t);
    expect(find.text('Thundery showers · rain in the last hour'), findsNothing);

    await t.pump(const Duration(seconds: 4));
    // The lessons stay on screen while Home loads again.
    expect(find.byType(HcLessonCard), findsNWidgets(2));
    await t.pumpAndSettle();
    expect(
      find.text('Thundery showers · rain in the last hour'),
      findsOneWidget,
    );

    await t.pump(const Duration(minutes: 1));
    expect(loads, 2);
  });

  testPhone('Home loads again every 2 minutes while a lesson with rain on its '
      'card starts within the hour, until it has started', (t) async {
    var now = saturdayMorning; // Marcus's lesson is at 9:00 am.
    var loads = 0;
    var down = false;
    final app = appWith(
      null,
      clock: () => now,
      homeReply: (_) {
        loads++;
        if (down) return errorReply(503, 'unavailable');
        return jsonReply(200, homeWithRain(dry: loads == 1));
      },
    );
    await app.pump(t);
    expect(
      find.text('Thundery showers · no rain as of 8:45 am'),
      findsOneWidget,
    );

    // Out of signal for a few minutes: what was there stays, and it goes on
    // trying.
    down = true;
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(seconds: 20));
    }
    expect(loads, greaterThan(1));
    expect(
      find.text('Thundery showers · no rain as of 8:45 am'),
      findsOneWidget,
    );
    down = false;
    for (var i = 0; i < 9; i++) {
      await t.pump(const Duration(seconds: 20));
    }
    expect(
      find.text('Thundery showers · rain in the last hour'),
      findsOneWidget,
    );

    now = saturdayMorning.add(const Duration(minutes: 16));
    await t.pump(const Duration(minutes: 2));
    await t.pumpAndSettle();
    final afterStart = loads;
    // Only with the other open screens, on each quarter of an hour.
    await t.pump(const Duration(minutes: 30));
    await t.pumpAndSettle();
    expect(loads, lessThanOrEqualTo(afterStart + 2));
  });

  testPhone('Home opened earlier loads again when the hour before the lesson '
      'begins', (t) async {
    final start = t.binding.clock.now();
    var loads = 0;
    final app = appWith(
      null,
      clock: () =>
          saturdayMorning // From 7:30 am.
              .subtract(const Duration(minutes: 75))
              .add(t.binding.clock.now().difference(start)),
      homeReply: (_) {
        loads++;
        return jsonReply(200, homeWithRain());
      },
      requests: requestsExample(),
    );
    await app.pump(t);
    // Counted without the reading on each quarter of an hour.
    await t.pump(const Duration(minutes: 29));
    final before = loads;
    await t.pump(const Duration(minutes: 1));
    expect(loads, before + 1);
  });

  testPhone('Home draws the example', (t) async {
    final app = appWith(home());
    await app.pump(t);
    for (final s in [
      'Sat 12 Dec',
      'Morning, Daniel',
      '2 lessons',
      'Marcus Tan',
      'Chloe (Lisa Moh)',
      'Month to date',
      'S\$1,598.52',
      'S\$380.60 expected from booked lessons',
      'S\$1,399.56',
      'S\$76.12 pending',
      'Withdraw by 11:59 pm tonight to be paid on Sun 13 Dec.',
      'December to date',
      'S\$1,598.52 of your best month, S\$4,683.36',
      'Today',
      'Invite',
      'Your students',
      'Top by earnings in December',
    ]) {
      // Marcus is today's lesson and 5th on the leaderboard.
      final count = s == 'Marcus Tan' ? 2 : 1;
      expect(find.text(s), findsNWidgets(count), reason: s);
    }
    expect(
      find.text('Wallet'),
      findsNWidgets(2),
    ); // the figure's label and the tab
    expect(app.requestsTo('GET', '/api/v1/coach/home'), hasLength(1));
    // Set up already: no "Get set up" card.
    expect(find.text('Get set up'), findsNothing);
  });

  testPhone("today's card-paid lesson shows what it earns", (t) async {
    await appWith(home()).pump(t);
    expect(find.text('You earn S\$76.12'), findsOneWidget);
    // Only what the coach earns: what the student's card pays is on the
    // lesson's own page. Chloe's lesson is paid with credit: no line.
    expect(find.textContaining('card'), findsNothing);
  });

  testPhone('the money sits in the dark band, with no section titles', (
    t,
  ) async {
    await appWith(home()).pump(t);
    expect(find.text('Money coming in'), findsNothing);
    expect(find.text('On your way'), findsNothing);
    expect(find.text('Month to date'), findsOneWidget);
  });

  testPhone('the first lesson still to come is marked Next', (t) async {
    await appWith(home()).pump(t);
    expect(find.text('Next'), findsOneWidget);
    final next = find.ancestor(
      of: find.text('Next'),
      matching: find.byType(HcLessonCard),
    );
    expect(
      find.descendant(of: next, matching: find.text('Marcus Tan')),
      findsOneWidget,
    );
  });

  testPhone('a lesson weather stopped is not Next: the 11 am one is', (
    t,
  ) async {
    final body = home();
    (((body['today'] as Map)['lessons'] as List).first
            as Map)['weather_stopped'] =
        true;
    await appWith(
      body,
      now: DateTime.utc(2026, 12, 12, 1, 30), // 9:30 am in Singapore
    ).pump(t);
    expect(find.text('Stopped by weather'), findsOneWidget);
    final next = find.ancestor(
      of: find.text('Next'),
      matching: find.byType(HcLessonCard),
    );
    expect(
      find.descendant(of: next, matching: find.text('Chloe (Lisa Moh)')),
      findsOneWidget,
    );
  });

  testPhone('after the 9 am lesson ends, the 11 am one is Next', (t) async {
    await appWith(
      home(),
      now: DateTime.utc(2026, 12, 12, 2, 30), // 10:30 am in Singapore
    ).pump(t);
    final next = find.ancestor(
      of: find.text('Next'),
      matching: find.byType(HcLessonCard),
    );
    expect(
      find.descendant(of: next, matching: find.text('Chloe (Lisa Moh)')),
      findsOneWidget,
    );
  });

  testPhone('the Schedule tab shows 4 requests waiting and Messages none', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await appWith(home(), requests: requestsExample()).pump(t);
    expect(
      find.bySemanticsLabel('Schedule, 4 requests waiting'),
      findsOneWidget,
    );
    final badge = find.byKey(const ValueKey('hc-tab-badge'));
    expect(badge, findsOneWidget);
    expect(
      find.descendant(of: badge, matching: find.text('4')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Messages'), findsOneWidget);
    handle.dispose();
  });

  // "Chloe, James Wu and 3 …" cut the last word at 320px.
  testPhone('who asked is never cut on a small phone', (t) async {
    await t.runAsync(loadAppFonts);
    t.view.physicalSize = const Size(320, 1300);
    final requests = readExample('coach_requests') as Map<String, dynamic>;
    await appWith(home(), requests: requests).pump(t);
    final names = t.renderObject<RenderParagraph>(
      find.text('James Wu, Sarah Koh and 2 more'),
    );
    expect(names.didExceedMaxLines, isFalse);
    expect(names.size.height, greaterThan(30), reason: 'on two lines');
  });

  testPhone('requests on Home are one closed row with the count', (t) async {
    final handle = t.ensureSemantics();
    final requests = readExample('coach_requests') as Map<String, dynamic>;
    await appWith(home(), requests: requests).pump(t);
    final row = find.byKey(const ValueKey('home-requests-row'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-requests-count')),
        matching: find.text('4'),
      ),
      findsOneWidget,
    );
    expect(find.text('Requests waiting'), findsOneWidget);
    expect(find.text('James Wu, Sarah Koh and 2 more'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        '4 requests waiting, James Wu, Sarah Koh and 2 more',
      ),
      findsOneWidget,
    );
    // Closed: no cards, nothing to answer yet, and it stays a 44px target.
    expect(find.byType(RequestCardList), findsNothing);
    expect(find.text('Decline'), findsNothing);
    expect(find.text('See all 4 requests'), findsNothing);
    expect(t.getSize(row).height, greaterThanOrEqualTo(44));
    handle.dispose();
  });

  testPhone('the requests row opens and closes', (t) async {
    final requests = readExample('coach_requests') as Map<String, dynamic>;
    await appWith(home(), requests: requests).pump(t);
    await t.tap(find.byKey(const ValueKey('home-requests-row')));
    await t.pumpAndSettle();
    expect(find.byType(RequestCardList), findsOneWidget);
    expect(find.text('James Wu, Sarah Koh and 2 more'), findsNothing);
    await t.tap(find.byKey(const ValueKey('home-requests-row')));
    await t.pumpAndSettle();
    expect(find.byType(RequestCardList), findsNothing);
    expect(find.text('James Wu, Sarah Koh and 2 more'), findsOneWidget);
  });

  testPhone("a parent's request names the child it is for", (t) async {
    final requests =
        deepCopy(readExample('coach_requests')) as Map<String, dynamic>;
    final first = (requests['requests'] as List<Object?>).first as Map;
    (first['lesson'] as Map)
      ..['learner_name'] = 'Chloe'
      ..['payer_name'] = 'Lisa Moh';
    requests['requests'] = [first];
    await appWith(home(), requests: requests).pump(t);
    final row = find.byKey(const ValueKey('home-requests-row'));
    expect(
      find.descendant(of: row, matching: find.text('Chloe')),
      findsOneWidget,
    );
  });

  testPhone('one request says who is waiting', (t) async {
    final requests =
        deepCopy(readExample('coach_requests')) as Map<String, dynamic>;
    requests['requests'] = (requests['requests'] as List<Object?>)
        .take(1)
        .toList();
    await appWith(home(), requests: requests).pump(t);
    expect(find.text('Request waiting'), findsOneWidget);
    expect(find.text('James Wu'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-requests-count')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
  });

  testPhone('the oldest two requests show on Home, ready to answer', (t) async {
    final requests = readExample('coach_requests') as Map<String, dynamic>;
    final app = appWith(home(), requests: requests);
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('home-requests-row')));
    await t.pumpAndSettle();
    final cards = find.byType(RequestCardList);
    Finder inCards(String text) =>
        find.descendant(of: cards, matching: find.text(text));
    expect(inCards('James Wu'), findsOneWidget);
    expect(inCards('Sarah Koh'), findsOneWidget);
    expect(inCards('Alex Tan'), findsNothing); // the fourth, on Requests
    expect(find.text('Decline'), findsNWidgets(2));
    expect(find.text('Accept every Wed'), findsOneWidget);

    await t.tap(find.text('Accept'));
    await t.pumpAndSettle();
    // Priya asked for James's time too, so Home asks first.
    await t.tap(find.byKey(const ValueKey('same-time-accept')));
    await t.pumpAndSettle();
    final first = (requests['requests'] as List<Object?>).first as Map;
    expect(
      app.requestsTo('POST', '/api/v1/coach/bookings/${first['id']}/accept'),
      hasLength(1),
    );
    expect(find.text('Lesson confirmed.'), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/home'), hasLength(2));
  });

  testPhone('See all requests opens Requests on Schedule', (t) async {
    // Taller than the other tests, so the open list ends above New lesson.
    t.view.physicalSize = const Size(390, 2000);
    final requests = readExample('coach_requests') as Map<String, dynamic>;
    await appWith(home(), requests: requests).pump(t);
    await t.tap(find.byKey(const ValueKey('home-requests-row')));
    await t.pumpAndSettle();
    // James's and Priya's requests are one stack, which is taller than a
    // card: the button can be below the fold.
    await t.ensureVisible(find.text('See all 4 requests'));
    await t.pumpAndSettle();
    await t.tap(find.text('See all 4 requests'));
    await t.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(RequestCardList),
        matching: find.text('Alex Tan'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('home-requests-row')), findsNothing);
  });

  testPhone('no requests waiting shows no badge', (t) async {
    final app = appWith(home({'requests_waiting': 0}));
    await app.pump(t);
    expect(find.byKey(const ValueKey('hc-tab-badge')), findsNothing);
    expect(find.byKey(const ValueKey('home-requests-row')), findsNothing);
    expect(find.textContaining('equests waiting'), findsNothing);
    expect(app.requestsTo('GET', '/api/v1/coach/requests'), isEmpty);
  });

  testPhone('no S\$0 for a coach with no earnings', (t) async {
    await appWith(
      home({'month.earned_cents': null, 'month.best_month_cents': null}),
    ).pump(t);
    expect(find.textContaining('S\$0'), findsNothing);
    expect(find.text('Month to date'), findsNothing);
    expect(find.textContaining('expected from booked'), findsNothing);
    expect(find.text('December to date'), findsNothing);
    expect(find.text('On your way'), findsNothing);
    expect(find.text('S\$1,399.56'), findsOneWidget); // the wallet stays
  });

  for (final (name, width) in [('a phone', 390.0), ('a computer', 1280.0)]) {
    testPhone('on $name, booked lessons show as money coming in before the '
        'first earning', (t) async {
      t.view.physicalSize = Size(width, 1600);
      await appWith(
        home({'month.earned_cents': null, 'month.best_month_cents': null}),
      ).pump(t);
      expect(find.text('Money coming in'), findsOneWidget);
      expect(find.text('S\$380.60 expected'), findsOneWidget);
      expect(find.text('From booked lessons in December.'), findsOneWidget);
      expect(find.text('Invite a student'), findsNothing);
      await t.tap(find.widgetWithText(TextButton, 'Earnings'));
      await t.pumpAndSettle();
      expect(
        GoRouter.of(t.element(find.byType(Scaffold).last)).state.uri,
        Uri.parse(Routes.earnings),
      );
    });
  }

  testPhone('the expected caption is hidden when nothing is booked', (t) async {
    await appWith(home({'month.booked_cents': 0})).pump(t);
    expect(find.textContaining('expected from booked'), findsNothing);
    expect(find.text('S\$1,598.52'), findsOneWidget);
  });

  testPhone('a coach with no earnings and an empty wallet has no money', (
    t,
  ) async {
    await appWith(
      home({
        'month.earned_cents': null,
        'month.best_month_cents': null,
        'month.booked_cents': 0,
        'money.wallet_cents': 0,
        'money.pending_cents': 0,
        'money.can_withdraw': false,
        'students': null,
      }),
    ).pump(t);
    // Today's card-paid lesson still says what it earns; nothing else names
    // an amount.
    expect(
      find.byWidgetPredicate((w) {
        final text = w is Text ? w.data ?? '' : '';
        return text.contains('S\$') && !text.startsWith('You earn ');
      }),
      findsNothing,
    );
    expect(find.text('Money coming in'), findsOneWidget);
    expect(find.text('Invite a student'), findsOneWidget);
    expect(find.text('Wallet'), findsOneWidget); // the tab only
  });

  testPhone('a wallet and a month below zero show on Home', (t) async {
    await appWith(
      home({
        'money.wallet_cents': -180000,
        'money.pending_cents': -400,
        'money.can_withdraw': false,
        'month.earned_cents': -8000,
      }),
    ).pump(t);
    expect(find.text(r'-S$1,800'), findsOneWidget);
    expect(find.text(r'-S$4 pending'), findsOneWidget);
    expect(find.text(r'-S$80'), findsOneWidget);
    // Said as minus: a screen reader can pass over the sign.
    for (final said in [r'S$1,800', r'S$4 pending', r'S$80']) {
      expect(
        find.bySemanticsLabel(RegExp('minus ${RegExp.escape(said)}')),
        findsOneWidget,
      );
    }
    // No bar towards the best month from below zero.
    expect(find.textContaining('of your best month'), findsNothing);
    expect(find.text("Couldn't load your day."), findsNothing);
  });

  testPhone('Invite on the day-one money card opens Invite', (t) async {
    await appWith(
      home({
        'month.earned_cents': null,
        'month.best_month_cents': null,
        'month.booked_cents': 0,
      }),
    ).pump(t);
    expect(find.text('Money from lessons shows here.'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Invite'));
    await t.pumpAndSettle();
    expect(find.text('Your booking page'), findsOneWidget); // Invite
  });

  // A free day never shows the next lesson under "Today" (Joshua, 12 Dec
  // 2026): its own day heads it.
  testPhone('no lessons today shows the next lesson under Tomorrow', (t) async {
    await appWith(home({'today.lessons': <Object?>[]})).pump(t);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('Sun 13 Dec'), findsOneWidget); // small, beside it
    expect(find.text('Today'), findsNothing);
    expect(find.textContaining('Free today'), findsNothing);
    expect(find.textContaining('Next lesson'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(HcLessonCard),
        matching: find.text('Priya Lim'),
      ),
      findsOneWidget,
    );
    expect(find.text('No lessons today'), findsNothing);
    expect(find.text('Fill your week'), findsNothing);
    expect(find.textContaining('0 lessons'), findsNothing);
  });

  testPhone('a next lesson after tomorrow is headed by its date', (t) async {
    await appWith(
      home({
        'today.lessons': <Object?>[],
        'today.next_lesson.starts_at': '2026-12-14T08:00:00+08:00',
        'today.next_lesson.ends_at': '2026-12-14T09:00:00+08:00',
      }),
    ).pump(t);
    expect(find.text('Mon 14 Dec'), findsOneWidget); // only the heading
    expect(find.text('Tomorrow'), findsNothing);
    expect(find.text('Today'), findsNothing);
    expect(find.byType(HcLessonCard), findsOneWidget);
  });

  testPhone('no lessons today and none ahead says Fill your week', (t) async {
    await appWith(
      home({'today.lessons': <Object?>[], 'today.next_lesson': null}),
    ).pump(t);
    expect(find.text('Fill your week'), findsOneWidget);
    expect(
      find.text(
        'Send a lesson link on WhatsApp. Your student accepts and pays in '
        'HiCoach.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Next lesson'), findsNothing);
    expect(find.text('No lessons today'), findsNothing);
    await t.tap(find.widgetWithText(TextButton, 'Send a lesson link'));
    await t.pumpAndSettle();
    expect(find.text('Send lesson link'), findsOneWidget); // New lesson
  });

  testPhone('the header Invite pill opens the invite page', (t) async {
    await appWith(home()).pump(t);
    await t.tap(find.bySemanticsLabel('Invite').first);
    await t.pumpAndSettle();
    expect(find.text('Your booking page'), findsOneWidget); // Invite
  });

  testPhone('one lesson says "1 lesson"', (t) async {
    final one = (home()['today'] as Map)['lessons'] as List;
    await appWith(
      home({
        'today.lessons': [one.first],
      }),
    ).pump(t);
    expect(find.text('1 lesson'), findsOneWidget);
  });

  testPhone('Withdraw is a text button, not the primary', (t) async {
    await appWith(home()).pump(t);
    expect(find.widgetWithText(TextButton, 'Withdraw'), findsOneWidget);
    // The one main button is New lesson.
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'New lesson'), findsOneWidget);
    final size = t.getSize(find.widgetWithText(TextButton, 'Withdraw'));
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testPhone('with nothing to withdraw, Home has no Withdraw prompt '
      'but still shows what is pending', (t) async {
    await appWith(home({'money.wallet_cents': 0, 'money.can_withdraw': false}))
        .pump(t);
    expect(find.widgetWithText(TextButton, 'Withdraw'), findsNothing);
    expect(find.textContaining('Withdraw by'), findsNothing);
    expect(find.text('S\$0'), findsOneWidget);
    expect(find.text('S\$76.12 pending'), findsOneWidget);
  });

  testPhone('a withdrawal the bank turned away is on Home, and opens Wallet', (
    t,
  ) async {
    const line = 'S\$228.36 couldn\'t be paid: check your bank account.';
    await appWith(
      home({
        // Other money could be withdrawn, but to the same account.
        'money.can_withdraw': true,
        'money.failed_line': line,
      }),
    ).pump(t);
    expect(find.text(line), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Withdraw'), findsNothing);
    final check = find.widgetWithText(TextButton, 'Check');
    expect(t.getSize(check).height, greaterThanOrEqualTo(44));
    await t.tap(check);
    await t.pumpAndSettle();
    expect(find.text('Balance'), findsOneWidget); // the Wallet tab
  });

  testPhone('with large text, Withdraw starts where its line does', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await appWith(home()).pump(t);
    expect(
      t.getTopLeft(find.text('Withdraw')).dx,
      t.getTopLeft(find.textContaining('Withdraw by')).dx,
    );
  });

  testPhone('the Invite pill has a 44px tap target', (t) async {
    await appWith(home()).pump(t);
    final size = t.getSize(find.bySemanticsLabel('Invite').first);
    expect(size.height, greaterThanOrEqualTo(44));
    expect(size.width, greaterThanOrEqualTo(44));
  });

  testPhone('withdraw line names the day when it is not tonight', (t) async {
    await appWith(
      home({
        'money.withdraw_by': '2026-12-19T23:59:00+08:00',
        'money.paid_on': '2026-12-20',
      }),
    ).pump(t);
    expect(
      find.text('Withdraw by Sat 19 Dec, 11:59 pm to be paid on Sun 20 Dec.'),
      findsOneWidget,
    );
  });

  testPhone('"tonight" follows Singapore time, not UTC', (t) async {
    // 11:30 pm Sat in Singapore is 3:30 pm UTC: still Saturday both ways.
    // 1:00 am Sun in Singapore is 5:00 pm Sat UTC: no longer tonight.
    await appWith(home(), now: DateTime.utc(2026, 12, 12, 17)).pump(t);
    expect(
      find.text('Withdraw by Sat 12 Dec, 11:59 pm to be paid on Sun 13 Dec.'),
      findsOneWidget,
    );
  });

  group('greeting by Singapore hour', () {
    // (Singapore wall clock hour, minute, expected greeting)
    for (final (h, m, word) in [
      (0, 0, 'Morning'),
      (11, 59, 'Morning'),
      (12, 0, 'Afternoon'),
      (17, 59, 'Afternoon'),
      (18, 0, 'Evening'),
      (23, 30, 'Evening'),
    ]) {
      testPhone('$h:$m is $word', (t) async {
        final now = DateTime.utc(
          2026,
          12,
          12,
          h,
          m,
        ).subtract(const Duration(hours: 8));
        await appWith(home(), now: now).pump(t);
        expect(find.text('$word, Daniel'), findsOneWidget);
      });
    }

    test('homeGreeting reads the Singapore hour', () {
      expect(homeGreeting(DateTime.utc(2026, 12, 12, 3, 59)), 'Morning');
      expect(homeGreeting(DateTime.utc(2026, 12, 12, 4)), 'Afternoon');
      expect(homeGreeting(DateTime.utc(2026, 12, 12, 10)), 'Evening');
    });
  });

  group('month milestone', () {
    testPhone('bar fills earned over best month', (t) async {
      await appWith(home()).pump(t);
      final bar = t.widget<FractionallySizedBox>(
        find.byKey(const ValueKey('milestone-bar-fill')),
      );
      expect(bar.widthFactor, closeTo(159852 / 468336, 1e-9));
    });

    testPhone('the bar is capped at 100%', (t) async {
      await appWith(home({'month.earned_cents': 500000})).pump(t);
      final bar = t.widget<FractionallySizedBox>(
        find.byKey(const ValueKey('milestone-bar-fill')),
      );
      expect(bar.widthFactor, 1.0);
    });

    testPhone('past the best month it says so', (t) async {
      await appWith(home({'month.best_month_cents': 100000})).pump(t);
      expect(
        find.text('Your best month so far. The best before it was S\$1,000'),
        findsOneWidget,
      );
      expect(find.textContaining('of your best month'), findsNothing);
    });

    testPhone('a coach moved from the old app reads which months it means', (
      t,
    ) async {
      await appWith(home({'month.best_since_moving': true})).pump(t);
      expect(
        find.text('S\$1,598.52 of your best month in the new app, S\$4,683.36'),
        findsOneWidget,
      );
      await appWith(
        home({
          'month.best_since_moving': true,
          'month.best_month_cents': 100000,
        }),
      ).pump(t);
      expect(
        find.text(
          'Your best month in the new app so far. The best before it was '
          'S\$1,000',
        ),
        findsOneWidget,
      );
    });

    testPhone('in the month of the move, what the month leaves out is said', (
      t,
    ) async {
      const line = "What you earned in the old app isn't counted here.";
      await appWith(home()).pump(t);
      expect(find.text(line), findsNothing);
      await appWith(home({'month.old_app_line': line})).pump(t);
      expect(find.text(line), findsOneWidget);
    });

    testPhone('no best month: no milestone', (t) async {
      await appWith(home({'month.best_month_cents': null})).pump(t);
      expect(find.text('December to date'), findsNothing);
      expect(find.text('On your way'), findsNothing);
      expect(find.byKey(const ValueKey('milestone-bar-fill')), findsNothing);
      expect(find.text('S\$1,598.52'), findsOneWidget); // the stat
    });

    testPhone('never earned: no milestone', (t) async {
      await appWith(home({'month.earned_cents': null})).pump(t);
      expect(find.text('December to date'), findsNothing);
      expect(find.text('On your way'), findsNothing);
    });
  });

  group('your students', () {
    Map<String, Object?> card({
      List<Object?>? top,
      List<Object?> lines = const [],
    }) => {
      'heading': 'Top by earnings in December',
      'top':
          top ??
          [
            {'name': 'Alex Tan', 'earned_cents': 30448},
            {'name': 'Priya Lim', 'earned_cents': 30448},
            {'name': 'Chloe', 'earned_cents': 22836},
            {'name': 'James Wong', 'earned_cents': 22836},
            {'name': 'Marcus Tan', 'earned_cents': 22836},
          ],
      'lines': lines,
    };

    double fill(WidgetTester t, int rank) => t
        .widget<FractionallySizedBox>(
          find.byKey(ValueKey('student-bar-fill-$rank')),
        )
        .widthFactor!;

    /// The fill behind row [rank].
    Color? rowColour(WidgetTester t, int rank) =>
        (t
                    .widget<Container>(
                      find
                          .ancestor(
                            of: find.byKey(ValueKey('student-crown-$rank')),
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration)
            .color;

    /// The metal of the crown row [rank] wears.
    CrownMetal crown(WidgetTester t, int rank) {
      final paints = find.descendant(
        of: find.byKey(ValueKey('student-crown-$rank')),
        matching: find.byType(CustomPaint),
      );
      return t
          .widgetList<CustomPaint>(paints)
          .map((p) => p.painter)
          .whereType<Crown>()
          .single
          .metal;
    }

    const byRow = [
      CrownMetal.gold,
      CrownMetal.silver,
      CrownMetal.bronze,
      CrownMetal.iron,
      CrownMetal.iron,
    ];

    testPhone('a long name takes a second line before it is cut', (t) async {
      const long = 'Chan Zhi Hao Benjamin Alexander Christopher';
      // The real letters: the test font's are so wide that both names wrap.
      await t.runAsync(loadAppFonts);
      await appWith(
        home({
          'students': card(
            top: [
              {'name': 'Alex Tan', 'earned_cents': 30448},
              {'name': long, 'earned_cents': 22836},
            ],
          ),
        }),
      ).pump(t);
      double height(String name) => t.getSize(find.text(name).last).height;
      expect(height(long), height('Alex Tan') * 2);
    });

    testPhone('two of one name say when their last lesson was', (t) async {
      final handle = t.ensureSemantics();
      await appWith(
        home({
          'students': card(
            top: [
              {
                'name': 'Chloe',
                'earned_cents': 30448,
                'note': 'Last lesson Sat 5 Dec',
              },
              {
                'name': 'Chloe',
                'earned_cents': 22836,
                'note': 'Last lesson Wed 9 Dec',
              },
            ],
          ),
        }),
      ).pump(t);
      expect(find.text('Last lesson Sat 5 Dec'), findsOneWidget);
      expect(
        find.bySemanticsLabel('2nd, Chloe, Last lesson Wed 9 Dec, S\$228.36'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testPhone('the top five are a leaderboard; a tie shares its place', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      await appWith(home()).pump(t);
      expect(find.text('S\$304.48'), findsNWidgets(2));
      expect(find.text('S\$228.36'), findsNWidgets(3));
      expect(fill(t, 1), 1.0);
      expect(fill(t, 2), 1.0);
      expect(fill(t, 3), closeTo(22836 / 30448, 1e-9));
      expect(fill(t, 5), closeTo(22836 / 30448, 1e-9));
      // Alex and Priya earned the same and share 1st in words, but the
      // crowns go by row whatever the ties (Joshua, 9 Dec 2026): gold,
      // silver, bronze, then iron circlets.
      expect([for (var r = 1; r <= 5; r++) crown(t, r)], byRow);
      expect(find.text('Tied for the top spot'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Joint 1st, Alex Tan, S\$304.48, Tied for the top spot',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Joint 1st, Priya Lim, S\$304.48'),
        findsOneWidget,
      );
      // The green row goes by row too: the first alone has it (Joshua, 23 Dec
      // 2026).
      expect(
        [for (var r = 1; r <= 5; r++) rowColour(t, r)],
        [HiCoachColors.brand.emerald50, for (var r = 2; r <= 5; r++) null],
      );
      expect(
        find.bySemanticsLabel('Joint 3rd, Chloe, S\$228.36'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Joint 3rd, James Wong, S\$228.36'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Joint 3rd, Marcus Tan, S\$228.36'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testPhone('the leader says how far ahead it is', (t) async {
      await appWith(
        home({
          'students': card(
            top: [
              {'name': 'Alex Tan', 'earned_cents': 30448},
              {'name': 'Priya Lim', 'earned_cents': 22836},
              {'name': 'Chloe', 'earned_cents': 7612},
              {'name': 'Marcus Lee', 'earned_cents': 3814},
              {'name': 'Ravi Nair', 'earned_cents': 1907},
            ],
          ),
        }),
      ).pump(t);
      // Every place its own; the crowns are the same as with ties.
      expect([for (var r = 1; r <= 5; r++) crown(t, r)], byRow);
      expect(find.text('S\$76.12 ahead of Priya'), findsOneWidget);
    });

    testPhone("the card sits under the day's lessons", (t) async {
      await appWith(home()).pump(t);
      // Marcus is today's lesson first, and on the leaderboard below.
      final lesson = t.getTopLeft(find.text('Marcus Tan').first);
      final students = t.getTopLeft(find.text('Your students'));
      expect(students.dy, greaterThan(lesson.dy));
    });

    testPhone('lines the coach can act on show under the bars', (t) async {
      await appWith(
        home({
          'students': card(lines: ["3 students haven't booked in 30 days"]),
        }),
      ).pump(t);
      expect(find.text("3 students haven't booked in 30 days"), findsOneWidget);
      expect(find.text('Top by earnings in December'), findsOneWidget);
    });

    testPhone('with nobody ranked, the lines show without a heading', (
      t,
    ) async {
      await appWith(
        home({
          'students': card(
            top: [],
            lines: ["1 student hasn't booked in 30 days"],
          ),
        }),
      ).pump(t);
      expect(find.text('Your students'), findsOneWidget);
      expect(find.text("1 student hasn't booked in 30 days"), findsOneWidget);
      expect(find.text('Top by earnings in December'), findsNothing);
    });

    testPhone('one student fills the bar', (t) async {
      await appWith(
        home({
          'students': card(
            top: [
              {'name': 'Chloe', 'earned_cents': 7612},
            ],
          ),
        }),
      ).pump(t);
      expect(fill(t, 1), 1.0);
      expect(find.byKey(const ValueKey('student-bar-fill-2')), findsNothing);
      // Nobody to be ahead of.
      expect(find.textContaining('ahead of'), findsNothing);
      expect(find.text('Tied for the top spot'), findsNothing);
    });

    testPhone('no card when the server sends none', (t) async {
      await appWith(home({'students': null})).pump(t);
      expect(find.text('Your students'), findsNothing);
      expect(find.text('Month to date'), findsOneWidget);
    });

    testPhone('an answer without the card still loads', (t) async {
      await appWith(home()..remove('students')).pump(t);
      expect(find.text('Your students'), findsNothing);
      expect(find.text('Month to date'), findsOneWidget);
    });
  });

  group('group classes', () {
    testPhone('a class today sits with the lessons and is counted', (t) async {
      await appWith(
        home({
          'today.group_classes': [classCard()],
        }),
      ).pump(t);
      expect(find.text('2 lessons, 1 class'), findsOneWidget);
      expect(find.text("Beginners' clinic"), findsOneWidget);
      expect(find.text('Group class · 2 of 4 joined'), findsOneWidget);
      // The 9 am lesson is still what is next.
      expect(
        find.ancestor(
          of: find.text('Next'),
          matching: find.byType(HcLessonCard),
        ),
        findsOneWidget,
      );
    });

    testPhone('what is over sits under Earlier today, below what is on', (
      t,
    ) async {
      final json = home({
        'today.group_classes': [classCard()],
      });
      double y(String text) => t.getTopLeft(find.text(text)).dy;

      // 10:30 am: the 9 am lesson is over, the 11 am one and the class aren't.
      final app = appWith(json, now: DateTime.utc(2026, 12, 12, 2, 30));
      await app.pump(t);
      expect(y('11:00 am'), lessThan(y("Beginners' clinic")));
      expect(y("Beginners' clinic"), lessThan(y('Earlier today')));
      expect(y('Earlier today'), lessThan(y('9:00 am')));
    });

    testPhone('with everything over, the day has no Earlier today', (t) async {
      await appWith(home(), now: DateTime.utc(2026, 12, 12, 12)).pump(t);
      expect(find.text('9:00 am'), findsOneWidget);
      expect(find.text('Earlier today'), findsNothing);
    });

    testPhone('once the lessons are over, the 3 pm class is Next', (t) async {
      await appWith(
        home({
          'today.group_classes': [classCard()],
        }),
        now: DateTime.utc(2026, 12, 12, 4, 30), // 12:30 pm in Singapore
      ).pump(t);
      expect(
        find.ancestor(
          of: find.text('Next'),
          matching: find.byType(HcClassCard),
        ),
        findsOneWidget,
      );
    });

    testPhone('a class nobody has joined waits and is never Next', (t) async {
      await appWith(
        home({
          'today.lessons': <Object?>[],
          'today.group_classes': [classCard(joined: 0)],
        }),
      ).pump(t);
      expect(find.text('1 class'), findsOneWidget);
      expect(find.text('Group class · 0 of 4 joined'), findsOneWidget);
      expect(find.byIcon(Symbols.hourglass_empty_rounded), findsOneWidget);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Free today'), findsNothing);
    });

    testPhone('a class weather stopped is never Next', (t) async {
      await appWith(
        home({
          'today.lessons': <Object?>[],
          'today.group_classes': [classCard(ended: 'stopped_by_weather')],
        }),
      ).pump(t);
      expect(find.text('Stopped by weather'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
    });

    testPhone('a free day shows the class that is next', (t) async {
      await appWith(
        home({
          'today.lessons': <Object?>[],
          'today.next_class': classCard(
            start: '2026-12-13T06:00:00+08:00',
            end: '2026-12-13T07:30:00+08:00',
          ),
        }),
      ).pump(t);
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.text('Sun 13 Dec'), findsOneWidget);
      expect(find.text('Today'), findsNothing);
      expect(find.textContaining('Next class'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(HcClassCard),
          matching: find.text("Beginners' clinic"),
        ),
        findsOneWidget,
      );
      // The class comes first, so the next lesson's card is not drawn.
      expect(find.byType(HcLessonCard), findsNothing);
    });

    testPhone('an answer without classes still loads', (t) async {
      final body = home();
      (body['today'] as Map<String, dynamic>)
        ..remove('group_classes')
        ..remove('next_class');
      await appWith(body).pump(t);
      expect(find.text('2 lessons'), findsOneWidget);
    });
  });

  group('loading and errors', () {
    testPhone('shows a spinner and the tab bar while loading', (t) async {
      final answer = Completer<ResponseBody>();
      final app = TestApp(
        token: 'tok',
        now: saturdayMorning,
        reply: (o) => o.path == '/api/v1/me'
            ? jsonReply(200, {'user': userJson()})
            : answer.future,
      );
      addTearDown(app.container.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: app.container,
          child: const HiCoachApp(),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Sat 12 Dec'), findsOneWidget);
      expect(find.text('Couldn\'t load your day.'), findsNothing);

      answer.complete(jsonReply(200, home()));
      await t.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Morning, Daniel'), findsOneWidget);
    });

    testPhone('an offline start shows the error and Try again works', (
      t,
    ) async {
      var online = false;
      final app = appWith(
        home(),
        homeReply: (o) => online ? jsonReply(200, home()) : offline(o),
      );
      await app.pump(t);
      expect(find.text('Couldn\'t load your day.'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Try again'), findsOneWidget);
      expect(find.text('Home'), findsOneWidget); // tab bar still there

      online = true;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Couldn\'t load your day.'), findsNothing);
      expect(find.text('Morning, Daniel'), findsOneWidget);
    });

    testPhone('a server error shows the same message', (t) async {
      final app = appWith(
        null,
        homeReply: (_) => errorReply(500, 'server_error'),
      );
      await app.pump(t);
      expect(find.text('Couldn\'t load your day.'), findsOneWidget);
    });

    testPhone('an answer the app cannot read shows the same message', (
      t,
    ) async {
      await appWith(home({'requests_waiting': 'many'})).pump(t);
      expect(find.text('Couldn\'t load your day.'), findsOneWidget);
    });

    testPhone('a 401 goes to Sign in with no error shown', (t) async {
      final app = appWith(
        null,
        homeReply: (_) => errorReply(401, 'unauthorized'),
      );
      await app.pump(t);
      expect(find.text('Couldn\'t load your day.'), findsNothing);
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testPhone('pull to refresh loads again and shows the new answer', (
      t,
    ) async {
      var wallet = 40000;
      final app = appWith(
        null,
        homeReply: (_) => jsonReply(200, home({'money.wallet_cents': wallet})),
      );
      await app.pump(t);
      expect(find.text('S\$400'), findsOneWidget);

      wallet = 52000;
      await t.fling(find.text('Marcus Tan').first, const Offset(0, 400), 1000);
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', '/api/v1/coach/home'), hasLength(2));
      expect(find.text('S\$520'), findsOneWidget);
    });

    testPhone('a failed refresh keeps what was already on screen', (t) async {
      var fail = false;
      final app = appWith(
        null,
        homeReply: (o) => fail ? offline(o) : jsonReply(200, home()),
      );
      await app.pump(t);
      fail = true;
      await t.fling(find.text('Marcus Tan').first, const Offset(0, 400), 1000);
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(HcLessonCard),
          matching: find.text('Marcus Tan'),
        ),
        findsOneWidget,
      );
    });
  });

  group('day one', () {
    /// Home while set-up isn't done (the coach_setup example: 2 of 6, the
    /// rate next, no weekly hours), with nothing booked.
    Map<String, dynamic> dayOne() => home({
      'setup': readExample('coach_setup'),
      'today.lessons': <Object?>[],
      'today.next_lesson': null,
    });

    testPhone('Get set up shows the count and the next step only', (t) async {
      await appWith(dayOne()).pump(t);
      expect(find.text('Get set up'), findsOneWidget);
      expect(find.text('2 of 6 done'), findsOneWidget);
      expect(find.text('Rate and packages'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('Account'), findsNothing);
      expect(find.byKey(const ValueKey('setup-bar-done')), findsNWidgets(2));
    });

    testPhone('a coach from the old app is asked for their bank account', (
      t,
    ) async {
      final app = appWith(
        home({
          'setup.title': 'Finish your move',
          'setup.total': 7,
          'setup.label': '4 of 7 done',
          'setup.done_count': 4,
          'setup.complete': false,
          'setup.next_step': 'bank_account',
          'setup.steps': [
            {
              'key': 'bank_account',
              'title': 'Bank account',
              'line': 'Add your bank account to withdraw.',
              'done': false,
            },
          ],
        }),
      );
      await app.pump(t);
      expect(find.text('Finish your move'), findsOneWidget);
      expect(find.text('Get set up'), findsNothing);
      expect(find.text('4 of 7 done'), findsOneWidget);
      await t.tap(find.text('Bank account'));
      await t.pumpAndSettle();
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.settingsBankAccount,
      );
    });

    testPhone('the next step opens it', (t) async {
      await appWith(dayOne()).pump(t);
      await t.tap(find.text('Rate and packages'));
      await t.pumpAndSettle();
      expect(find.text('Your rate'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
    });

    testPhone('See all steps stands in line with the card\'s title', (t) async {
      await appWith(dayOne()).pump(t);
      expect(
        t.getTopLeft(find.text('See all steps')).dx,
        t.getTopLeft(find.text('Get set up')).dx,
      );
    });

    testPhone('a skipped step is not offered again; See all steps has it', (
      t,
    ) async {
      final app = appWith(dayOne());
      await app.pump(t);
      for (final step in [
        'Rate and packages',
        'Weekly hours',
        'Photo and showcase video',
      ]) {
        await t.tap(find.text(step));
        await t.pumpAndSettle();
        await t.tap(find.text('Skip'));
        await t.pumpAndSettle();
        expect(find.text('Get set up'), findsOneWidget);
        expect(find.text(step), findsNothing);
      }
      expect(find.text('Invite your students'), findsOneWidget);
      await t.tap(find.text('See all steps'));
      await t.pumpAndSettle();
      expect(app.container.read(routerProvider).state.uri.path, Routes.setup);
    });

    testPhone('with no weekly hours, Today asks for them', (t) async {
      final summary = dayOne();
      summary['setup'] = {
        ...summary['setup'] as Map<String, dynamic>,
        'to_book': {
          'step': 'hours',
          'title': 'Set your hours so students can book',
          'line': "Students can't book on this page yet. Still to add: your weekly hours.",
        },
      };
      await appWith(summary).pump(t);
      expect(find.text('Set your hours so students can book'), findsOneWidget);
      expect(find.text('Fill your week'), findsNothing);
      await t.tap(find.text('Set your hours'));
      await t.pumpAndSettle();
      expect(find.text('Weekly hours'), findsOneWidget);
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      // "Get set up" had the rate next, and still has it; then not the hours.
      await t.tap(find.text('Rate and packages'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.text('Weekly hours'), findsNothing);
      expect(find.text('Photo and showcase video'), findsOneWidget);
    });

    testPhone('with hours but no rate, Home asks for the rate once: Today '
        'asks only after Skip in the set-up', (t) async {
      final summary = dayOne();
      summary['setup'] = {
        ...summary['setup'] as Map<String, dynamic>,
        'to_book': {
          'step': 'rate',
          'title': 'Set your rate so students can book',
          'line':
              "Students can't book on this page yet. Still to add: your rate.",
        },
      };
      await appWith(summary).pump(t);
      expect(find.text('Rate and packages'), findsOneWidget);
      expect(find.text('Set your rate so students can book'), findsNothing);
      expect(find.text('Today'), findsNothing);
      expect(find.text('Fill your week'), findsNothing);
      await t.tap(find.text('Rate and packages'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.text('Rate and packages'), findsNothing);
      expect(find.text('Set your rate so students can book'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Fill your week'), findsNothing);
      await t.tap(find.text('Set your rate'));
      await t.pumpAndSettle();
      expect(find.text('Your rate'), findsOneWidget);
    });
  });

  group('tabs', () {
    testPhone('Students opens /students', (t) async {
      final app = appWith(home());
      await app.pump(t);
      await t.tap(find.text('Students'));
      await t.pumpAndSettle();
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.students,
      );
      expect(find.text('Home'), findsOneWidget, reason: 'tab bar on Students');
    });

    testPhone('Schedule opens /schedule', (t) async {
      await appWith(home()).pump(t);
      await t.tap(find.text('Schedule'));
      await t.pumpAndSettle();
      expect(find.text('Marcus Tan'), findsNothing);
      // The screen's title and its tab.
      expect(find.text('Schedule'), findsNWidgets(2));
    });

    testPhone('Home from a placeholder shows Home again', (t) async {
      await appWith(home()).pump(t);
      await t.tap(find.text('Students'));
      await t.pumpAndSettle();
      await t.tap(find.text('Home'));
      await t.pumpAndSettle();
      expect(find.text('Morning, Daniel'), findsOneWidget);
    });
  });
}
