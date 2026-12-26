import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/insights/busy_hours_card.dart';
import 'package:hi_coach/features/insights/stats_models.dart';
import 'package:hi_coach/features/insights/stats_people_cards.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chart_contrast.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart' show slow;
import '../home/earnings_trend_test.dart' show testPhone;
import 'earnings_screen_test.dart' show earningsApp, open, tap;

const _path = '/api/v1/coach/stats';

Map<String, dynamic> _stats() =>
    readExample('coach_stats')! as Map<String, dynamic>;

/// From Home to Stats, by way of Earnings.
Future<void> openStats(WidgetTester t, TestApp app) async {
  await open(t, app);
  await tap(t, find.text('Stats'));
}

String _readout(WidgetTester t) =>
    t.widget<Text>(find.byKey(const ValueKey('busy-readout'))).data!;

void main() {
  test('the example parses', () {
    final p = StatsPage.fromJson(_stats());
    expect(p.head.title, 'December 2026');
    expect(p.hours.line, '64% taken');
    expect(p.hours.parts.map((x) => x.percent), [64, 11, 25]);
    expect(p.rest!.parts.last.label, 'Still free');
    expect(p.busyHours!.rows.first.cells[1], isNull);
    expect(p.busyHours!.rows.first.cells[5]!.level, 4);
    expect(p.contacts.map((x) => x.sendPackage), [false, true, false]);
    expect(p.bookingPage.rows.map((x) => x.percent), [100, 11, 7]);
    expect(p.students!.fresh, 3);
    expect(p.weather!.rows[1].percent, 100);
  });

  test('a missing key is a FormatException', () {
    final json = _stats()..remove('hours');
    expect(() => StatsPage.fromJson(json), throwsFormatException);
  });

  testPhone('open hours, how lessons went and who to get in touch with', (
    t,
  ) async {
    final app = earningsApp();
    await openStats(t, app);
    expect(app.requestsTo('GET', _path).single.queryParameters, isEmpty);
    expect(find.text('Your open hours, December so far'), findsOneWidget);
    expect(find.text('64% taken'), findsOneWidget);
    expect(find.text('18 h'), findsOneWidget);
    expect(find.text('Travel'), findsNWidgets(2));
    expect(find.text('Your average month is 58%'), findsOneWidget);
    expect(find.text('Rest of December'), findsOneWidget);
    expect(find.text('Still free'), findsOneWidget);
    expect(find.text('You usually answer requests in'), findsOneWidget);
    expect(find.text('42 min'), findsOneWidget);
    expect(find.text('Last lesson 2 Nov'), findsOneWidget);
  });

  testPhone('a square says how often that time was booked', (t) async {
    await openStats(t, earningsApp());
    const summary =
        'Fullest on Saturday mornings, emptiest on Saturday evenings.';
    expect(_readout(t), summary);
    // Saturdays from 6 am, then nothing where the coach is closed.
    final saturday = find.byKey(const ValueKey('busy-0-5'));
    await tap(t, saturday);
    expect(_readout(t), 'Saturday, 6 am to 8 am: always booked');
    expect(find.byKey(const ValueKey('busy-0-1')), findsNothing);
    await tap(t, saturday);
    expect(_readout(t), summary);
    expect(
      find.bySemanticsLabel('Monday, 6 am to 8 am: booked 50% of the time'),
      findsOneWidget,
    );
  });

  // Coach screens audit, finding 24.
  testPhone('every chart colour can be seen on its card', (t) async {
    await openStats(t, earningsApp());
    expect(paleFills(t, find.byType(BusyHoursCard)), isEmpty);
    expect(paleFills(t, find.byType(StudentMixCard)), isEmpty);
    expect(paleFills(t, find.byType(BookingPageCard)), isEmpty);
  });

  testPhone('Message opens the chat, and Send package the packages', (t) async {
    final app = earningsApp();
    await openStats(t, app);
    final contacts = _stats()['contacts'] as List;
    final ravi = contacts[0] as Map<String, dynamic>;
    final alex = contacts[1] as Map<String, dynamic>;
    await tap(t, find.byKey(ValueKey('contact-${ravi['learner_id']}')));
    expect(app.requestsTo('POST', '/api/v1/coach/conversations').single.data, {
      'person_id': ravi['payer_id'],
    });
    await tap(t, find.byKey(ValueKey('contact-${alex['learner_id']}')));
    expect(find.text('64% taken'), findsNothing);
    expect(find.text('Send a package'), findsWidgets);
  });

  testPhone('Message pressed twice opens one chat, and says why when it '
      "can't", (t) async {
    const chats = '/api/v1/coach/conversations';
    final app = earningsApp();
    await openStats(t, app);
    final ravi = (_stats()['contacts'] as List).first as Map;
    final message = find.byKey(ValueKey('contact-${ravi['learner_id']}'));
    await t.ensureVisible(message);
    await t.pumpAndSettle();
    final answer = slow(app);
    await t.tap(message);
    await t.pump();
    await t.tap(message);
    await t.pump();
    answer();
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', chats), hasLength(1));
    // No chat opens in this app: the refusal is said.
    expect(find.text('test message for not_found'), findsOneWidget);
  });

  testPhone('the booking page, the students and the weather', (t) async {
    await openStats(t, earningsApp());
    expect(
      find.text('Views from 52 people', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('84'), findsOneWidget);
    expect(find.text("Your own visits don't count."), findsOneWidget);
    expect(find.text('New and returning students'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('3 of 4'), findsOneWidget);
    expect(
      find.text('Afternoon 12 pm to 5 pm', findRichText: true),
      findsOneWidget,
    );
    expect(find.text(r'-S$380.60'), findsOneWidget);
    expect(find.text('5 lessons'), findsOneWidget);
  });

  testPhone('parts with nothing to show are left out', (t) async {
    const none = 'This fills in when someone opens your booking page.';
    final json = _stats()
      ..['booking_page'] = {'rows': <Object?>[], 'note': none}
      ..['students'] = null
      ..['weather'] = null;
    await openStats(t, earningsApp(stats: json));
    expect(find.text(none), findsOneWidget);
    expect(find.textContaining('eturning students'), findsNothing);
    expect(find.textContaining('Lost to weather'), findsNothing);
  });

  testPhone('over all time only the packages bought again are left', (t) async {
    final json = _stats();
    (json['students'] as Map)
      ..['new'] = 0
      ..['returning'] = 0;
    await openStats(t, earningsApp(stats: json));
    expect(find.text('Returning students'), findsOneWidget);
    expect(find.text('3 of 4'), findsOneWidget);
    expect(find.text('New'), findsNothing);
  });

  testPhone('the period stays when changing between Earnings and Stats', (
    t,
  ) async {
    final app = earningsApp();
    await open(t, app);
    await tap(t, find.byTooltip('Show November 2026'));
    await tap(t, find.text('Stats'));
    expect(app.requestsTo('GET', _path).single.queryParameters, {
      'period': '2026-11',
    });
  });

  testPhone('more than five students open with a button', (t) async {
    final json = _stats();
    json['contacts'] = [
      for (var i = 1; i <= 7; i++)
        {
          'name': 'Student $i',
          'line': 'Last lesson $i Nov',
          'action': 'message',
          'learner_id': 'l$i',
          'payer_id': 'p$i',
        },
    ];
    await openStats(t, earningsApp(stats: json));
    expect(find.text('Student 6'), findsNothing);
    await tap(t, find.text('See all 7'));
    expect(find.text('Student 7'), findsOneWidget);
  });

  testPhone('a coach who has just started', (t) async {
    final json = _stats()
      ..['hours'] = {
        'title': 'Your open hours, December so far',
        'line': null,
        'parts': <Object?>[],
        'note': 'This fills in after your first lesson.',
      }
      ..['rest'] = null
      ..['busy_hours'] = null
      ..['contacts'] = <Object?>[];
    await openStats(t, earningsApp(stats: json));
    expect(find.text('This fills in after your first lesson.'), findsOneWidget);
    expect(find.text('Busy and empty hours'), findsNothing);
    expect(find.textContaining('No one right now.'), findsOneWidget);
  });

  testPhone('without weekly hours there is a way to set them', (t) async {
    final json = _stats()
      ..['hours'] = {
        'title': 'Your open hours, December so far',
        'line': null,
        'parts': <Object?>[],
        'note': 'Set your weekly hours in Settings to see how full they are.',
        'opens': 'weekly_hours',
      };
    final app = earningsApp(stats: json);
    await openStats(t, app);
    await tap(t, find.text('Set your weekly hours'));
    final where = app.container.read(routerProvider).state.uri;
    expect('$where', Routes.fromSettings(Routes.setupHours));
  });

  testWidgets('a narrow phone with large text fits', (t) async {
    t.view.physicalSize = const Size(390, 4200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await openStats(t, earningsApp());
    t.view.physicalSize = const Size(320, 4200);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('on a computer it has two columns beside the menu', (t) async {
    t.view.physicalSize = const Size(1280, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await openStats(t, earningsApp());
    expect(
      t.getTopLeft(find.text('Busy and empty hours')).dx,
      greaterThan(t.getTopLeft(find.text('How lessons went')).dx + 300),
    );
  });
}
