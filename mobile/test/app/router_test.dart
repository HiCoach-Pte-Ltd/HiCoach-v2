import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';

import '../support/fake_api.dart';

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

  testWidgets('a login with no role lands on the holding screen', (t) async {
    final app = TestApp(token: 'tok', reply: (o) => _meAs(o, []));
    await app.pump(t);
    expect(
      find.text('Coach setup is coming in the next update'),
      findsOneWidget,
    );
    expect(find.text('Home'), findsNothing);
    app.container.read(routerProvider).go(Routes.home);
    await t.pumpAndSettle();
    expect(
      find.text('Coach setup is coming in the next update'),
      findsOneWidget,
    );
  });

  testWidgets('a student or parent login lands on the holding screen', (
    t,
  ) async {
    final app = TestApp(
      token: 'tok',
      reply: (o) => _meAs(o, ['student', 'parent']),
    );
    await app.pump(t);
    expect(
      find.text('Coach setup is coming in the next update'),
      findsOneWidget,
    );
    expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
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
