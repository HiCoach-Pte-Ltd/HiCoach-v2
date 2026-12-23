import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/push/push_phone.dart';

import '../support/fake_api.dart';
import '../support/fake_push.dart';
import '../support/parse_example.dart';

// The lessons on screen are read again when the app comes back from the
// background: someone may have answered meanwhile (docs/requirements.md,
// Notifications).

const _request = '00000000-0000-4000-8000-000000000002';
const _requestPath = '/api/v1/student/weekly_requests/$_request';
const _childrenPath = '/api/v1/student/children';
const _coachLesson = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';
const _coachLessonPath = '/api/v1/coach/lessons/$_coachLesson';

void main() {
  late String status;
  late bool offline;
  late String number;

  setUp(() {
    status = 'Waiting for Daniel';
    offline = false;
    number = '+6591234567';
  });

  TestApp app(String side, {FakePushPhone? phone}) => TestApp(
    token: 'saved',
    lastSide: InMemoryTokenStore()..write(side),
    reply: (o) => switch ((o.method, o.path)) {
      ('GET', '/api/v1/me') => jsonReply(200, {
        'user': userJson(sides: [side], whatsappNumber: number),
      }),
      ('GET', _requestPath) when offline => errorReply(503, 'unavailable'),
      ('GET', _requestPath) => jsonReply(200, {
        ...readExample('student_weekly_request')! as Map<String, Object?>,
        'status': status,
      }),
      ('GET', _coachLessonPath) => jsonReply(200, readExample('coach_lesson')),
      ('GET', _childrenPath) => jsonReply(200, readExample('student_children')),
      ('GET', '/api/v1/student/home') => jsonReply(
        200,
        readExample('student_home'),
      ),
      ('GET', '/api/v1/coach/settings') => jsonReply(
        200,
        readExample('coach_settings'),
      ),
      ('GET', '/api/v1/coach/weekly_hours') => jsonReply(
        200,
        readExample('coach_weekly_hours'),
      ),
      ('GET', '/api/v1/me/notifications') => jsonReply(200, {
        'coach': true,
        'daily_briefing': true,
        'review_notices': true,
      }),
      ('GET', '/api/v1/coach/home') => jsonReply(
        200,
        readExample('coach_home'),
      ),
      _ => errorReply(404, 'not_found'),
    },
    overrides: [if (phone != null) pushPhoneProvider.overrideWithValue(phone)],
  );

  Future<void> open(WidgetTester t, TestApp app, String address) async {
    await app.pump(t);
    app.container.read(routerProvider).go(address);
    await t.pumpAndSettle();
  }

  Future<void> through(WidgetTester t, List<AppLifecycleState> states) async {
    states.forEach(t.binding.handleAppLifecycleStateChanged);
    await t.pumpAndSettle();
  }

  Future<void> awayAndBack(WidgetTester t) => through(t, const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]);

  int asked(TestApp app, String path) => app.requestsTo('GET', path).length;

  testWidgets('a request answered meanwhile shows the answer', (t) async {
    await open(t, app('student'), Routes.studentWeeklyRequest(_request));
    expect(find.text('Waiting for Daniel'), findsOneWidget);

    status = 'Booked';
    await awayAndBack(t);
    expect(find.text('Booked'), findsOneWidget);
    expect(find.text('Waiting for Daniel'), findsNothing);
  });

  testWidgets('with no connection the page stays as it was', (t) async {
    await open(t, app('student'), Routes.studentWeeklyRequest(_request));
    offline = true;
    await awayAndBack(t);
    expect(find.text('Waiting for Daniel'), findsOneWidget);
    expect(find.text("Couldn't load this request."), findsNothing);
  });

  testWidgets('something over the app for a moment reads nothing', (t) async {
    final a = app('student');
    await open(t, a, Routes.studentWeeklyRequest(_request));
    final before = asked(a, _requestPath);
    await through(t, const [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(asked(a, _requestPath), before);
  });

  testWidgets("a push shows the answer on the weekly request's page", (
    t,
  ) async {
    final phone = FakePushPhone(asked: true);
    await open(
      t,
      app('student', phone: phone),
      Routes.studentWeeklyRequest(_request),
    );
    status = 'Booked';
    phone.arrive(
      PushNotice(
        kind: 'series_accepted',
        address: Routes.studentWeeklyRequest(_request),
        channel: 'other',
        login: 'u1',
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Booked'), findsOneWidget);
  });

  testWidgets('"Your children" is read again', (t) async {
    final a = app('student');
    await open(t, a, Routes.studentChildren);
    expect(asked(a, _childrenPath), 1);
    await awayAndBack(t);
    expect(asked(a, _childrenPath), 2);
  });

  testWidgets("a coach's number changed on another phone shows in Settings", (
    t,
  ) async {
    final a = app('coach');
    await open(t, a, Routes.settings);
    expect(find.text('+65 9123 4567'), findsOneWidget);
    number = '+6587654321';
    await awayAndBack(t);
    expect(find.text('+65 8765 4321'), findsOneWidget);
    expect(a.container.read(routerProvider).state.uri.path, Routes.settings);
  });

  for (final (what, address, path) in [
    ('settings', Routes.settings, '/api/v1/coach/settings'),
    ('weekly hours', Routes.setupHours, '/api/v1/coach/weekly_hours'),
    (
      'notification switches',
      Routes.settingsNotifications,
      '/api/v1/me/notifications',
    ),
  ]) {
    testWidgets("the coach's $what are read again", (t) async {
      final a = app('coach');
      await open(t, a, address);
      final before = asked(a, path);
      await awayAndBack(t);
      expect(asked(a, path), before + 1);
    });
  }

  testWidgets("the coach's lesson is read again", (t) async {
    final a = app('coach');
    await open(t, a, Routes.lesson(_coachLesson));
    final before = asked(a, _coachLessonPath);
    await awayAndBack(t);
    expect(asked(a, _coachLessonPath), before + 1);
  });
}
