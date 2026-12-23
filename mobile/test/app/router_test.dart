import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show RouteInformation, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';

import '../support/fake_api.dart';

ResponseBody _meAs(RequestOptions o, List<String> sides) =>
    jsonReply(200, {'user': userJson(sides: sides)});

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

  // What the browser does when the page is read again: the app starts at the
  // address it was on, before it knows who is signed in.
  testWidgets('a page read again stays on its screen, and one that only a tap '
      'opens goes Home', (t) async {
    for (final (from, to) in [
      ('/lessons/lesson-1', '/lessons/lesson-1'),
      ('/schedule?show=requests', '/schedule?show=requests'),
      (Routes.signIn, Routes.home),
      (Routes.holding, Routes.home),
    ]) {
      t.platformDispatcher.defaultRouteNameTestValue = from;
      addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
      final app = TestApp(token: 'tok', reply: (o) => _meAs(o, ['coach']));
      await app.pump(t);
      expect('${app.container.read(routerProvider).state.uri}', to);
      await t.pumpWidget(const SizedBox());
    }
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

  testWidgets('the code screen handed back by the browser without its '
      'pending sign-in shows Sign in', (t) async {
    final app = TestApp(reply: (o) => _meAs(o, ['coach']));
    await app.pump(t);
    unawaited(
      app.container
          .read(routerProvider)
          .push(
            Routes.signInCode,
            extra: const EmailCodeNeeded(
              provider: 'google',
              confirmation: 'sealed-note',
              rules: (
                sentTo: 't•••@o•••.example',
                codeDigits: 8,
                codeLastsMinutes: 15,
              ),
            ),
          ),
    );
    await t.pumpAndSettle();
    expect(find.text('Enter your code'), findsOneWidget);

    await _handedBackByTheBrowser(t, app);
    expect(t.takeException(), isNull);
    expect(find.text('Enter your code'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('the Google password screen handed back by the browser '
      'without its pending sign-in shows Sign in', (t) async {
    final app = TestApp(reply: (o) => _meAs(o, ['coach']));
    await app.pump(t);
    unawaited(
      app.container
          .read(routerProvider)
          .push(
            Routes.signInGooglePassword,
            extra: const GooglePasswordNeeded(
              email: 'daniel@example.sg',
              idToken: 'google-id-token',
            ),
          ),
    );
    await t.pumpAndSettle();
    expect(find.text('Enter your HiCoach password'), findsOneWidget);

    await _handedBackByTheBrowser(t, app);
    expect(t.takeException(), isNull);
    expect(find.text('Enter your HiCoach password'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
  });
}

// The browser hands a pushed screen back without what travelled beside it
// (going forward again after Back, or a window resize).
Future<void> _handedBackByTheBrowser(WidgetTester t, TestApp app) async {
  final router = app.container.read(routerProvider);
  final now = router.routeInformationProvider.value;
  await router.routeInformationProvider.didPushRouteInformation(
    RouteInformation(uri: now.uri, state: now.state),
  );
  await t.pumpAndSettle();
}
