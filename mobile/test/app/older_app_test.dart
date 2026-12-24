import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/features/student_side/card_form.dart';
import 'package:material_ui/material_ui.dart';

import '../features/lesson/lesson_support.dart' show deepCopy;
import '../features/student_side/student_card_test.dart' show FakeCardForm;
import '../support/fake_api.dart';
import '../support/parse_example.dart';
import 'student_screens_follow_test.dart' show awayAndBack;
import 'update_required_test.dart' show updateRequiredJson;

// An app that is older than the server: what a person reads when an answer
// lost something the app needs, and that "Update HiCoach" never takes away
// what they were in the middle of.

const _title = 'Update HiCoach';
const _chat = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a01';

Map<String, dynamic> _example(String name) =>
    deepCopy(readExample(name)) as Map<String, dynamic>;

/// The app of the last release, signed in on [side], where [answers] come
/// from the server of today. [old] turns on "must update".
TestApp _app(
  String side,
  Map<String, Object> answers, {
  bool Function()? old,
  CardForm? form,
}) => TestApp(
  token: 'tok',
  appVersion: '2.0.0',
  lastSide: InMemoryTokenStore()..write(side),
  overrides: [cardFormProvider.overrideWithValue(form ?? FakeCardForm())],
  reply: (o) => switch (o.path) {
    '/api/v1/app_version' => jsonReply(
      200,
      old?.call() ?? false ? updateRequiredJson : {'update_required': false},
    ),
    '/api/v1/me' => jsonReply(200, {
      'user': userJson(sides: [side]),
    }),
    _ => switch (answers['${o.method} ${o.path}']) {
      final answer? => jsonReply(200, answer),
      null => errorReply(404, 'not_found'),
    },
  },
);

Future<void> _open(WidgetTester t, TestApp app, String address) async {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await app.pump(t);
  app.container.read(routerProvider).go(address);
  await t.pumpAndSettle();
}

void main() {
  for (final (side, address, path, example, needs) in [
    ('coach', Routes.home, 'coach/home', 'coach_home', 'today'),
    ('coach', Routes.schedule, 'coach/schedule', 'coach_schedule', 'lessons'),
    (
      'coach',
      Routes.students,
      'coach/students/overview',
      'coach_students_overview',
      'students',
    ),
    ('student', Routes.studentHome, 'student/home', 'student_home', 'coaches'),
    ('student', Routes.studentCard, 'student/card', 'student_card', 'card'),
  ]) {
    testWidgets('$address says to look for an update when the answer lost '
        '"$needs"', (t) async {
      final answer = _example(example);
      expect(answer.remove(needs), isNotNull);
      final app = _app(side, {'GET /api/v1/$path': answer});
      await _open(t, app, address);
      expect(find.text(unreadableAnswer), findsOneWidget);
      // Asking again would bring the same answer.
      final asked = app.requestsTo('GET', '/api/v1/$path').length;
      await t.pump(const Duration(seconds: 30));
      expect(app.requestsTo('GET', '/api/v1/$path'), hasLength(asked));
    });
  }

  testWidgets('something new in an answer changes nothing', (t) async {
    final app = _app('coach', {
      'GET /api/v1/coach/home': {..._example('coach_home'), 'new_key': 1},
    });
    await _open(t, app, Routes.home);
    expect(find.text(unreadableAnswer), findsNothing);
    expect(find.textContaining("Couldn't load your day"), findsNothing);
  });

  testWidgets('no connection is not called an old app', (t) async {
    final app = _app('coach', {});
    await _open(t, app, Routes.home);
    expect(find.text(unreadableAnswer), findsNothing);
  });

  testWidgets('"Update HiCoach" waits while a chat message is unsent', (
    t,
  ) async {
    var old = false;
    final app = _app('coach', {
      'GET /api/v1/coach/conversations/$_chat': _example('coach_conversation'),
    }, old: () => old);
    await _open(t, app, Routes.chat(_chat));
    final box = find.byKey(const ValueKey('chat-text'));
    await t.enterText(box, 'See you at court 4');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();

    old = true;
    await awayAndBack(t);
    await t.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('See you at court 4'), findsOneWidget);

    // Nothing waits any more: the next return asks.
    await t.enterText(box, '');
    await awayAndBack(t);
    await t.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('"Update HiCoach" waits while a form holds something typed', (
    t,
  ) async {
    var old = false;
    final app = _app('coach', {
      'GET /api/v1/coach/promo_codes': _example('coach_promo_codes'),
    }, old: () => old);
    await _open(t, app, Routes.settingsPromoCodeNew);
    final box = find.byType(EditableText);
    if (box.evaluate().isEmpty) fail('no box on the page');
    await t.enterText(box.first, 'SUMMER10');
    old = true;
    await awayAndBack(t);
    await t.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('SUMMER10'), findsOneWidget);
  });

  testWidgets('"Update HiCoach" waits until the bank has answered and the '
      'person has read it', (t) async {
    var old = false;
    final form = FakeCardForm()..hold = Completer<void>();
    final app = _app(
      'student',
      {
        'GET /api/v1/student/card': _example('student_card'),
        'POST /api/v1/student/card/setup': _example('student_card_setup'),
        'POST /api/v1/student/card': {
          ..._example('student_card'),
          'owed': null,
          'notice': 'Your card is saved.',
        },
      },
      old: () => old,
      form: form,
    );
    await _open(t, app, Routes.studentCard);
    await t.tap(find.text(_example('student_card')['add_button'] as String));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(form.sessions, hasLength(1));

    // The bank's own app opens over HiCoach, and the person comes back.
    old = true;
    await awayAndBack(t);
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text(_title), findsNothing);
    form.hold!.complete();
    await t.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(app.requestsTo('POST', '/api/v1/student/card'), hasLength(1));

    await awayAndBack(t);
    await t.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
  });
}
