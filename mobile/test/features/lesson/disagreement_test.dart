import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/slow_sheet.dart';
import '../schedule/schedule_support.dart' show scheduleApp;
import 'lesson_support.dart';

// Lisa disagrees about Chloe's lesson and Daniel sends his side, or Daniel
// disagrees himself: on the lesson, and from the Requests tab.

const lisaLine =
    'Lisa disagrees about this lesson. Send your side, then HiCoach decides. '
    'Your pay for it waits until then.';
const lisaWords = 'Daniel left at 11:30.';

const disagreeForm = {
  'label': 'Report',
  'title': 'Report a problem with this lesson',
  'lines': [
    'Lisa sees what you write and can answer.',
    'You can send this once, until Mon 14 Dec, 12:00 pm.',
  ],
  'field': 'What happened?',
  'max_length': 1000,
};

final section = find.byKey(const ValueKey('disagreement'));

String get lessonId => (example('coach_lesson')['lesson'] as Map)['id'];
String get path => '/api/v1/coach/lessons/$lessonId/disagreement';

/// A lesson that is over. [fromLisa]: she disagrees and waits for Daniel's
/// side; [sent]: Daniel has written.
Map<String, dynamic> lesson({bool fromLisa = false, bool sent = false}) {
  final body = example('coach_lesson')..['actions'] = ['waive'];
  if (fromLisa || sent) {
    body['disagreement'] = {
      'title': 'Disagreement',
      'line': sent ? 'HiCoach has both sides and decides next.' : lisaLine,
      'messages': [
        if (fromLisa) {'label': 'Lisa wrote', 'text': lisaWords},
        if (sent) {'label': 'You wrote', 'text': 'We finished at 12.'},
      ],
    };
  }
  if (!sent) {
    body['disagree'] = fromLisa
        ? {...disagreeForm, 'label': 'Send your side', 'title': 'Your side'}
        : disagreeForm;
  }
  return body;
}

TestApp app({
  bool fromLisa = false,
  bool alarm = false,
  ResponseBody Function()? refused,
}) {
  var sent = false;
  return TestApp(
    token: 'tok',
    alarm: alarm,
    now: saturdayMorning,
    reply: (o) {
      if (o.method == 'POST' && o.path == path) {
        if (refused != null) return refused();
        sent = true;
        return jsonReply(200, lesson(fromLisa: fromLisa, sent: true));
      }
      return switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': userJson()}),
        '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
        '/api/v1/coach/schedule' => jsonReply(200, example('coach_schedule')),
        '/api/v1/coach/requests' => jsonReply(
          200,
          example('coach_requests')
            ..['requests'] = <dynamic>[]
            ..['disagreements'] = [
              if (fromLisa && !sent)
                {
                  'id': 'disagreement-1',
                  'lesson': example('coach_lesson')['lesson'],
                  'learner_photo_url': null,
                  'line': 'Lisa disagrees about this lesson.',
                  'text': lisaWords,
                },
            ],
        ),
        final p when p == '/api/v1/coach/lessons/$lessonId' => jsonReply(
          200,
          lesson(fromLisa: fromLisa, sent: sent),
        ),
        _ => errorReply(404, 'not_found'),
      };
    },
  );
}

Future<void> open(WidgetTester t, TestApp a, String route) async {
  await a.pump(t);
  a.container.read(routerProvider).go(route);
  await t.pumpAndSettle();
}

void main() {
  testPhone('Daniel disagrees from the lesson, once he has typed why', (
    t,
  ) async {
    final a = app();
    await open(t, a, Routes.lesson(lessonId));
    expect(section, findsNothing);
    await t.tap(find.text('Report'));
    await t.pumpAndSettle();
    expect(find.text('Report a problem with this lesson'), findsOneWidget);
    expect(
      find.text('You can send this once, until Mon 14 Dec, 12:00 pm.'),
      findsOneWidget,
    );

    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(find.text('Say what happened.'), findsOneWidget);
    expect(a.requestsTo('POST', path), isEmpty);

    await t.enterText(find.byType(TextField), '  We finished at 12. ');
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(a.requestsTo('POST', path).single.data, {
      'text': 'We finished at 12.',
    });
    expect(find.text('Report a problem with this lesson'), findsNothing);
    expect(section, findsOneWidget);
    expect(find.text('We finished at 12.'), findsOneWidget);
    expect(find.text('Report'), findsNothing);
  });

  testPhone('what the API refuses is said on the form, and the words stay', (
    t,
  ) async {
    final a = app(refused: () => errorReply(409, 'cant_disagree'));
    await open(t, a, Routes.lesson(lessonId));
    await t.tap(find.text('Report'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'We finished at 12.');
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(find.text('test message for cant_disagree'), findsOneWidget);
    expect(find.text('We finished at 12.'), findsOneWidget);
  });

  testPhone('a refusal is said on the lesson once the form is closed', (
    t,
  ) async {
    final a = app(refused: () => errorReply(409, 'cant_disagree'));
    await open(t, a, Routes.lesson(lessonId));
    await t.tap(find.text('Report'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'We finished at 12.');
    await closeSheetBeforeAnswer(t, a, find.text('Send'));
    expect(find.text('test message for cant_disagree'), findsOneWidget);
    expect(find.text('Report'), findsOneWidget);
  });

  testPhone('Lisa disagrees: Requests lists it, and Daniel sends his side on '
      'the lesson', (t) async {
    final a = app(fromLisa: true);
    await open(t, a, Routes.scheduleRequests);
    expect(find.text('Lisa disagrees about this lesson.'), findsOneWidget);
    expect(find.text(lisaWords), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
    await t.tap(find.text('Open the lesson'));
    await t.pumpAndSettle();

    expect(find.text(lisaLine), findsOneWidget);
    expect(find.text('Lisa wrote'), findsOneWidget);
    expect(find.text('Report'), findsNothing);
    await t.tap(find.text('Send your side'));
    await t.pumpAndSettle();
    expect(find.text('Your side'), findsOneWidget);
    final readAgain = await holdPages(t, a);
    await t.enterText(find.byType(TextField), 'We finished at 12.');
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(
      find.text('HiCoach has both sides and decides next.'),
      findsOneWidget,
    );
    expect(find.text('Send your side'), findsNothing);
    // It no longer waits for Daniel there either.
    expect(readAgain(), ['home', 'schedule', 'requests']);
  });

  testPhone('a disagreement does not bring the alarm up', (t) async {
    await app(fromLisa: true, alarm: true).pump(t);
    expect(find.byKey(const ValueKey('requests-alarm')), findsNothing);
  });

  testPhone('a backend from before disagreements still lists requests', (
    t,
  ) async {
    final a = scheduleApp(
      requests: example('coach_requests')..remove('disagreements'),
    );
    await open(t, a, Routes.scheduleRequests);
    expect(find.text('James Wu'), findsOneWidget);
  });
}
