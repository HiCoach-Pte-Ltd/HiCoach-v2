import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/models/class_card.dart';
import 'package:hi_coach/core/models/lesson_card.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/class_card.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:hi_coach/features/rain/rain.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:material_ui/material_ui.dart'
    show
        MediaQuery,
        MediaQueryData,
        Size,
        TextField,
        TextScaler,
        ValueKey,
        Widget;

import '../../support/fake_api.dart';
import '../../support/pump.dart';
import '../chat/chat_test.dart' show chatApp;
import '../lesson/lesson_support.dart' show example, pumpLesson, testPhone;
import '../links/links_test.dart' show FakeSharing;

/// Marcus's lesson today, and Lisa's chat, in the examples.
const _marcus = 'ce730386-0718-54ed-9b83-1bb9c7193159';
const _lisa = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a01';
const _chats = '/api/v1/coach/conversations';

/// The lesson's page says it in full; the card on one line.
const _forecast = "NEA's forecast: thundery showers";
const _rained = 'Rain near Farrer Park Tennis Centre in the last hour';
const _cardRained = 'Thundery showers · rain in the last hour';
const _cardDry = 'Thundery showers · no rain as of 8:45 am';
const _ask = 'Ask Marcus about the court';
const _message =
    'Hi Marcus, it has rained near Farrer Park Tennis Centre in the last '
    'hour. How does the court look? Is our 9:00 am lesson still on?';

/// What the API sends for Marcus's lesson at 8:45 am after rain.
Map<String, dynamic> _rain() => example('lesson_rain');

/// The same lesson after a dry hour.
Map<String, dynamic> _dry() => _rain()
  ..['card_line'] = _cardDry
  ..['check'] = {
    'rained': false,
    'line': 'No rain near Farrer Park Tennis Centre as of 8:45 am',
    'ask': null,
  };

/// Home's example with [rain] on Marcus's card.
Map<String, dynamic> _home(Map<String, dynamic> rain) {
  final home = example('coach_home');
  final lessons = (home['today'] as Map)['lessons'] as List;
  (lessons.first as Map)['rain'] = rain;
  return home;
}

LessonCard _lesson(Object? rain, {bool sent = true}) => LessonCard.fromJson({
  'id': _marcus,
  'starts_at': '2026-12-12T09:00:00+08:00',
  'ends_at': '2026-12-12T10:00:00+08:00',
  'learner_name': 'Marcus Tan',
  'payer_name': null,
  'location_name': 'Farrer Park Tennis Centre',
  'private_note': null,
  'status': 'confirmed',
  'late_cancellation': false,
  'series': null,
  'reschedule': null,
  if (sent) 'rain': rain,
});

/// A group class this afternoon as Schedule and Home send it, with [rain].
Map<String, dynamic> _classJson(Object? rain, {bool sent = true}) => {
  'id': 'a3c1f0de-0000-4000-8000-000000000001',
  'title': "Beginners' clinic",
  'starts_at': '2026-12-12T16:00:00+08:00',
  'ends_at': '2026-12-12T17:30:00+08:00',
  'location_name': 'Farrer Park Tennis Centre',
  'capacity': 4,
  'joined': 2,
  'joined_line': '2 of 4 joined',
  'weekly': false,
  if (sent) 'rain': rain,
};

/// What a class's card carries after rain: its rain check never has a message
/// to send, because a class has several students.
Map<String, dynamic> _classRain() =>
    _rain()..['check'] = {'rained': true, 'line': _rained, 'ask': null};

void main() {
  test('the rain example parses', () {
    final rain = LessonRain.fromJson(_rain());
    expect(rain.forecast, 'Thundery showers');
    expect(rain.line, _forecast);
    expect(rain.cardLine, _cardRained);
    expect(rain.check!.rained, isTrue);
    expect(rain.check!.line, _rained);
    expect(rain.check!.ask!.label, _ask);
    expect(rain.check!.ask!.message, _message);
  });

  test('a dry hour has no message to send', () {
    final check = LessonRain.fromJson(_dry()).check!;
    expect(check.rained, isFalse);
    expect(check.ask, isNull);
  });

  test('a server from before the card line still parses', () {
    final rain = LessonRain.fromJson(_rain()..remove('card_line'));
    expect(rain.cardLine, isNull);
    expect(rain.line, _forecast);
  });

  test('a card with no rain, or from before rain existed, has none', () {
    expect(_lesson(null).rain, isNull);
    expect(_lesson(null, sent: false).rain, isNull);
    expect(_lesson(_rain()).rain!.forecast, 'Thundery showers');
  });

  test('rain in a shape the app does not know is refused', () {
    expect(() => LessonRain.fromJson({}), throwsFormatException);
    expect(
      () => LessonRain.fromJson(_rain()..['forecast'] = 60),
      throwsFormatException,
    );
    expect(
      () => LessonRain.fromJson(
        _rain()..['check'] = {'rained': 'yes', 'line': 'x', 'ask': null},
      ),
      throwsFormatException,
    );
  });

  testWidgets('the card shows the forecast and the rain check on one line', (
    t,
  ) async {
    var asked = 0;
    var opened = 0;
    await t.pumpWidget(
      wrap(
        HcLessonCard(
          lesson: _lesson(_rain()),
          onTap: () => opened++,
          onAskAboutRain: () => asked++,
        ),
      ),
    );
    expect(find.text(_cardRained), findsOneWidget);
    expect(find.byIcon(Symbols.rainy_rounded), findsOneWidget);
    // The full sentences are on the lesson's page, and for a screen reader.
    expect(find.text(_forecast), findsNothing);
    expect(find.text(_rained), findsNothing);
    expect(find.bySemanticsLabel('$_forecast. $_rained'), findsOneWidget);
    expect(find.text(_ask), findsOneWidget);

    // The button asks; it does not open the lesson. The rest of the card does.
    await t.tap(find.byKey(const ValueKey('ask-about-rain')));
    await t.pump();
    expect((asked, opened), (1, 0));
    await t.tap(find.text('Marcus Tan'));
    await t.pump();
    expect((asked, opened), (1, 1));
  });

  testWidgets('a dry hour says so, with no button', (t) async {
    await t.pumpWidget(
      wrap(HcLessonCard(lesson: _lesson(_dry()), onAskAboutRain: () {})),
    );
    expect(find.text(_cardDry), findsOneWidget);
    expect(find.byKey(const ValueKey('ask-about-rain')), findsNothing);
  });

  testWidgets('a card with no rain, or nowhere to ask, shows no extras', (
    t,
  ) async {
    await t.pumpWidget(wrap(HcLessonCard(lesson: _lesson(null))));
    expect(find.textContaining('rain'), findsNothing);
    expect(find.byKey(const ValueKey('ask-about-rain')), findsNothing);

    await t.pumpWidget(wrap(HcLessonCard(lesson: _lesson(_rain()))));
    expect(find.text(_cardRained), findsOneWidget);
    expect(find.byKey(const ValueKey('ask-about-rain')), findsNothing);
  });

  test('a class card reads its rain, and has none when none is sent', () {
    final rain = ClassCard.fromJson(_classJson(_classRain())).rain!;
    expect(rain.cardLine, _cardRained);
    expect(rain.check!.rained, isTrue);
    expect(rain.check!.ask, isNull);
    expect(ClassCard.fromJson(_classJson(null)).rain, isNull);
    expect(ClassCard.fromJson(_classJson(null, sent: false)).rain, isNull);
  });

  testWidgets('a class card shows the rain line, no button', (t) async {
    await t.pumpWidget(
      wrap(
        HcClassCard(groupClass: ClassCard.fromJson(_classJson(_classRain()))),
      ),
    );
    expect(find.text(_cardRained), findsOneWidget);
    expect(find.byKey(const ValueKey('ask-about-rain')), findsNothing);

    await t.pumpWidget(
      wrap(HcClassCard(groupClass: ClassCard.fromJson(_classJson(null)))),
    );
    expect(find.textContaining('rain'), findsNothing);
  });

  testPhone('Home names the weather sources when only a class shows rain', (
    t,
  ) async {
    final home = example('coach_home');
    ((home['today'] as Map)['group_classes'] as List).add(
      _classJson(_classRain()),
    );
    final app = chatApp(
      replies: {('GET', '/api/v1/coach/home'): (_) => jsonReply(200, home)},
    );
    await app.pump(t);
    expect(find.text(_cardRained), findsOneWidget);
    expect(find.text(_ask), findsNothing);
    expect(find.text(RainCredit.label), findsOneWidget);
  });

  testPhone('Home shows rain on the card and names its sources', (t) async {
    final app = chatApp(
      replies: {
        ('GET', '/api/v1/coach/home'): (_) => jsonReply(200, _home(_rain())),
      },
    );
    await app.pump(t);
    expect(find.text(_cardRained), findsOneWidget);
    expect(find.text(_ask), findsOneWidget);
    expect(find.text(RainCredit.label), findsOneWidget);
  });

  testPhone('with no rain on any card, Home names no weather source', (
    t,
  ) async {
    final app = chatApp();
    await app.pump(t);
    expect(find.text('Marcus Tan'), findsWidgets);
    expect(find.text(RainCredit.label), findsNothing);
  });

  testPhone('the button opens the chat with the question as a draft', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('GET', '/api/v1/coach/home'): (_) => jsonReply(200, _home(_rain())),
        ('POST', _chats): (_) => jsonReply(201, {
          'conversation': {'id': _lisa},
        }),
      },
    );
    await app.pump(t);
    await t.tap(find.text(_ask));
    await t.pumpAndSettle();

    // The chat of that lesson's student, not the lesson's own screen.
    expect(app.requestsTo('POST', _chats).single.data, {'lesson_id': _marcus});
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$_marcus'), isEmpty);
    // The question waits in the box: the coach can change it, and nothing has
    // been sent.
    final box = t.widget<TextField>(find.byType(TextField));
    expect(box.controller!.text, _message);
    expect(app.requestsTo('POST', '$_chats/$_lisa/messages'), isEmpty);
  });

  testPhone('the credit names NEA as the source and opens the licence', (
    t,
  ) async {
    final sharing = FakeSharing();
    final app = chatApp(
      overrides: [sharingProvider.overrideWithValue(sharing)],
      replies: {
        ('GET', '/api/v1/coach/home'): (_) => jsonReply(200, _home(_rain())),
      },
    );
    await app.pump(t);
    expect(find.text('Weather data: NEA'), findsOneWidget);
    await t.tap(find.text(RainCredit.label));
    await t.pumpAndSettle();
    // The forecasts are read again since 12 Dec 2026, so the notice names
    // them beside the rainfall (Joshua: "let's just use NEA's forecast").
    expect(
      find.text(
        "Contains information from the National Environment Agency's 2-hour "
        'weather forecast, 24-hour weather forecast and rainfall datasets, '
        'accessed from data.gov.sg, which is made available under the terms '
        'of the Singapore Open Data Licence version 1.0.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('OpenWeather'), findsNothing);
    expect(find.textContaining('openweathermap'), findsNothing);

    await t.tap(find.text('Singapore Open Data Licence'));
    await t.pump();
    expect(sharing.opened, [
      Uri.parse('https://data.gov.sg/open-data-licence'),
    ]);

    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.textContaining('National Environment Agency'), findsNothing);
  });

  testWidgets('at twice the text size the card line and the credit fit', (
    t,
  ) async {
    Widget big(Widget child) => ProviderScope(
      overrides: [sharingProvider.overrideWithValue(FakeSharing())],
      child: MediaQuery(
        data: const MediaQueryData(
          textScaler: TextScaler.linear(2),
          size: Size(390, 844),
        ),
        child: wrap(child),
      ),
    );
    await t.pumpWidget(big(HcLessonCard(lesson: _lesson(_dry()))));
    expect(find.text(_cardDry), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.pumpWidget(big(const RainCredit()));
    await t.tap(find.text(RainCredit.label));
    await t.pumpAndSettle();
    expect(find.textContaining('National Environment Agency'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.ensureVisible(find.text('Close'));
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.textContaining('National Environment Agency'), findsNothing);
  });

  testPhone('lesson details show the forecast, the rain check and the ask', (
    t,
  ) async {
    final app = await pumpLesson(
      t,
      change: (j) => (j['lesson'] as Map)['rain'] = _rain(),
    );
    expect(find.text('Forecast'), findsOneWidget);
    expect(find.byIcon(Symbols.rainy_rounded), findsOneWidget);
    expect(find.text(_forecast), findsOneWidget);
    expect(find.text('Rain check'), findsOneWidget);
    expect(find.text(_rained), findsOneWidget);
    expect(find.text(RainCredit.label), findsOneWidget);

    await t.tap(find.text(_ask));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _chats).single.data, {
      'lesson_id': 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885',
    });
  });

  testPhone('lesson details with no rain show none of it', (t) async {
    await pumpLesson(t);
    expect(find.text('Forecast'), findsNothing);
    expect(find.text('Rain check'), findsNothing);
    expect(find.text(RainCredit.label), findsNothing);
  });
}
