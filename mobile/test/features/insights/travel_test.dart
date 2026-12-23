import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/insights/travel_models.dart';
import 'package:material_ui/material_ui.dart' show Size;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../home/earnings_trend_test.dart' show testPhone;
import 'earnings_screen_test.dart'
    show earningsApp, nothingYet, open, tap, travelReply;

const _path = '/api/v1/coach/travel';
const _again =
    'You can do this again from 1 January. The figures go when you close the '
    'app.';

Map<String, dynamic> _example() =>
    readExample('coach_travel')! as Map<String, dynamic>;

Map<String, dynamic> _status({required bool ready, required String line}) => {
  'period': '2026-12',
  'ready': ready,
  'line': line,
  'figures': null,
};

Future<void> _ask(WidgetTester t) => tap(t, find.text('Work out my travel'));

void main() {
  test('the example parses, and a missing key is a FormatException', () {
    final answer = TravelAnswer.fromJson(_example());
    expect(answer.ready, isFalse);
    final travel = answer.figures!;
    expect(travel.hourly!.withTravel, r'S$58');
    expect(travel.hourly!.students.first.note, '5 h taught, 30 min travel');
    expect(travel.distance!.rows.first.size, 34000);
    for (final key in ['hourly', 'distance', 'credit']) {
      final json = _example();
      (json['figures'] as Map).remove(key);
      expect(() => TravelAnswer.fromJson(json), throwsFormatException);
    }
    expect(
      () => TravelAnswer.fromJson(_example()..remove('ready')),
      throwsFormatException,
    );
  });

  testPhone('nothing is worked out until the coach asks', (t) async {
    final app = earningsApp();
    await open(t, app);
    expect(app.requestsTo('GET', _path).single.queryParameters, {
      'period': '2026-12',
    });
    expect(app.requestsTo('POST', _path), isEmpty);
    expect(find.text(r'S$58'), findsNothing);
    expect(find.textContaining('You can do this once a month'), findsOneWidget);

    await _ask(t);
    expect(app.requestsTo('POST', _path).single.data, {'period': '2026-12'});
    expect(find.text(r'S$58'), findsOneWidget);
    expect(find.text('an hour with travel'), findsOneWidget);
    expect(find.text('5 h taught, 30 min travel'), findsOneWidget);
    expect(find.text(_again), findsOneWidget);
    expect(find.textContaining('from Google Maps'), findsOneWidget);
    expect(find.text('Work out my travel'), findsNothing);

    await tap(t, find.text('By place'));
    expect(find.text('Kallang Tennis Centre'), findsOneWidget);
    expect(find.text('5 h taught, 30 min travel'), findsNothing);
  });

  testPhone('one tap fills both cards, and stays when the coach comes back', (
    t,
  ) async {
    final app = earningsApp();
    await open(t, app);
    await tap(t, find.text('Travel'));
    expect(find.text('Work out my travel'), findsNWidgets(2));
    await tap(t, find.text('Work out my travel').first);
    expect(find.text('115 km to 18 lessons this month'), findsOneWidget);
    expect(find.text('34 km'), findsOneWidget);
    expect(find.text('2 lessons, about 17 km each'), findsOneWidget);
    expect(find.text('Pie'), findsNothing);

    await tap(t, find.text('Stats'));
    await tap(t, find.text('Earnings').first);
    expect(find.text(r'S$58'), findsOneWidget);
    expect(app.requestsTo('POST', _path), hasLength(1));
  });

  testPhone('with only group classes the totals show and no student does', (
    t,
  ) async {
    final classes = _example();
    final figures = classes['figures'] as Map<String, dynamic>;
    (figures['hourly'] as Map<String, dynamic>)['students'] = <Object?>[];
    (figures['distance'] as Map<String, dynamic>)
      ..['line'] = '9 km'
      ..['to'] = 'to 1 group class this month'
      ..['rows'] = <Object?>[];
    await open(
      t,
      earningsApp(
        travel: (o) =>
            jsonReply(200, o.method == 'POST' ? classes : travelReply(o)),
      ),
    );
    await tap(t, find.text('Travel'));
    await tap(t, find.text('Work out my travel').first);
    expect(find.text('9 km to 1 group class this month'), findsOneWidget);
    expect(
      find.text('Only group classes in this time. See them by place.'),
      findsOneWidget,
    );
    await tap(t, find.text('By place'));
    expect(find.text('Kallang Tennis Centre'), findsOneWidget);
  });

  testPhone("a look that was used has no button", (t) async {
    const used =
        'You worked out your travel on 11 Dec. You can do it again from 1 '
        'January.';
    await open(
      t,
      earningsApp(
        travel: (_) => jsonReply(200, _status(ready: false, line: used)),
      ),
    );
    expect(find.text(used), findsOneWidget);
    expect(find.text('Work out my travel'), findsNothing);
  });

  testPhone('without a start for the trips there is a way to pick one', (
    t,
  ) async {
    const line = 'To see this, pick where your trips start in Settings.';
    final app = earningsApp(
      travel: (_) => jsonReply(200, {
        ..._status(ready: false, line: line),
        'opens': 'trips_start',
      }),
    );
    await open(t, app);
    expect(find.text(line), findsOneWidget);
    await tap(t, find.text('Pick where your trips start'));
    // Opened with what is saved: Save sends every distance again.
    expect(find.text('Distance surcharges'), findsWidgets);
    expect(find.text('30'), findsOneWidget);
    final before = app.requestsTo('GET', _path).length;
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _path).length, greaterThan(before));
  });

  testPhone('when Google is down the coach can try again', (t) async {
    var down = true;
    final app = earningsApp(
      travel: (o) => o.method == 'POST' && down
          ? errorReply(503, 'travel_unavailable')
          : jsonReply(200, travelReply(o)),
    );
    await open(t, app);
    await _ask(t);
    expect(find.text('test message for travel_unavailable'), findsOneWidget);
    expect(find.text('What an hour really earns'), findsOneWidget);
    down = false;
    await _ask(t);
    expect(find.text(r'S$58'), findsOneWidget);
    expect(find.text('test message for travel_unavailable'), findsNothing);
  });

  testPhone('more than five places open with a button', (t) async {
    final json = _example();
    ((json['figures'] as Map)['hourly'] as Map)['places'] = [
      for (var i = 1; i <= 7; i++)
        {
          'name': 'Court $i',
          'cents': 8000 - i * 100,
          'line': 'S\$${80 - i} an hour',
          'note': '1 h taught, 10 min travel',
        },
    ];
    await open(
      t,
      earningsApp(
        travel: (o) =>
            jsonReply(200, o.method == 'POST' ? json : travelReply(o)),
      ),
    );
    await _ask(t);
    await tap(t, find.text('By place'));
    expect(find.text('Court 6'), findsNothing);
    await tap(t, find.text('See all 7'));
    expect(find.text('Court 7'), findsOneWidget);
  });

  testPhone('a coach who has earned nothing yet sees no travel', (t) async {
    final app = earningsApp(page: nothingYet());
    await open(t, app);
    expect(find.text('What an hour really earns'), findsNothing);
    expect(app.requestsTo('GET', _path), isEmpty);
  });

  testWidgets('a narrow phone with large text fits, before and after', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, earningsApp());
    await tap(t, find.text('Travel'));
    t.view.physicalSize = const Size(320, 6000);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await tap(t, find.text('Work out my travel').first);
    expect(t.takeException(), isNull);
  });
}
