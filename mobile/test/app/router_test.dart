import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart';

ResponseBody _meAs(RequestOptions o, List<String> roles) =>
    jsonReply(200, {'user': userJson(roles: roles)});

void main() {
  testWidgets('a signed-in coach can move between Home and Schedule', (
    t,
  ) async {
    final app = TestApp(token: 'tok', reply: (o) => _meAs(o, ['coach']));
    await app.pump(t);
    expect(find.text('Home'), findsOneWidget);
    app.container.read(routerProvider).go(Routes.schedule);
    await t.pumpAndSettle();
    // The screen's title and its tab.
    expect(find.text('Schedule'), findsNWidgets(2));
    expect(find.text('Home'), findsOneWidget); // the tab
  });

  testWidgets('signed out, /home sends the person to Sign in', (t) async {
    final app = TestApp(reply: (o) => _meAs(o, ['coach']));
    await app.pump(t);
    expect(find.text('Continue with Google'), findsOneWidget);
    app.container.read(routerProvider).go(Routes.home);
    await t.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
  });

  /// /me answers with [roles]; becoming a coach adds `coach` (or answers
  /// [profileReply]); the set-up path is the example.
  TestApp notCoachYet(
    List<String> roles, {
    ResponseBody Function(RequestOptions)? profileReply,
  }) => TestApp(
    token: 'tok',
    reply: (o) => switch ((o.method, o.path)) {
      (_, '/api/v1/me') => _meAs(o, roles),
      ('POST', '/api/v1/coach/profile') =>
        profileReply?.call(o) ??
            jsonReply(201, {
              'user': userJson(roles: [...roles, 'coach']),
              'setup': readExample('coach_setup'),
            }),
      ('GET', '/api/v1/coach/setup') => jsonReply(
        200,
        readExample('coach_setup'),
      ),
      _ => errorReply(404, 'not_found'),
    },
  );

  testWidgets('a login with no role is made a coach and opens the set-up '
      'path', (t) async {
    final app = notCoachYet([]);
    await app.pump(t);
    expect(app.requestsTo('POST', '/api/v1/coach/profile'), hasLength(1));
    expect(find.text('Welcome, Mei'), findsOneWidget);
    expect(find.text('2 of 6 done'), findsOneWidget);
    final session = app.container.read(sessionControllerProvider);
    expect((session as SignedIn).user.isCoach, isTrue);
  });

  testWidgets('a student or parent login is made a coach too', (t) async {
    final app = notCoachYet(['student', 'parent']);
    await app.pump(t);
    expect(find.text('Welcome, Mei'), findsOneWidget);
    final session = app.container.read(sessionControllerProvider);
    expect((session as SignedIn).user.roles, ['student', 'parent', 'coach']);
  });

  testWidgets('when becoming a coach fails, Try again asks again', (t) async {
    var calls = 0;
    final app = notCoachYet(
      [],
      profileReply: (_) => ++calls == 1
          ? errorReply(503, 'server_error')
          : jsonReply(201, {
              'user': userJson(),
              'setup': readExample('coach_setup'),
            }),
    );
    await app.pump(t);
    expect(find.text("Couldn't set up your coach account"), findsOneWidget);
    expect(find.text('test message for server_error'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Welcome, Mei'), findsOneWidget);
  });

  testWidgets(
    'the Google password screen with no pending sign-in shows Sign in',
    (t) async {
      final app = TestApp(reply: (o) => _meAs(o, ['coach']));
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.signInGooglePassword);
      await t.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Enter your HiCoach password'), findsNothing);
    },
  );

  testWidgets(
    'a signed-in person sent to the Google password screen goes Home',
    (t) async {
      final app = TestApp(token: 'tok', reply: (o) => _meAs(o, ['coach']));
      await app.pump(t);
      app.container
          .read(routerProvider)
          .go(
            Routes.signInGooglePassword,
            extra: const GooglePasswordNeeded(
              email: 'daniel@example.sg',
              idToken: 'google-id-token',
            ),
          );
      await t.pumpAndSettle();
      expect(find.text('Enter your HiCoach password'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(app.container.read(routerProvider).state.uri.path, Routes.home);
    },
  );
}
