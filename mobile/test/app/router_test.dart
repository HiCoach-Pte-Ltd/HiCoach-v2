import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show RouteInformation, Size, SizedBox;
import 'package:flutter/services.dart' show SystemChannels;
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

  testWidgets('a browser refreshed on a screen opens that screen again', (
    t,
  ) async {
    t.platformDispatcher.defaultRouteNameTestValue = Routes.schedule;
    addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    // A phone, and a computer, where the menu comes once signed in.
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      t.view.physicalSize = size;
      await t.pumpWidget(const SizedBox());
      final app = TestApp(
        token: 'tok',
        web: true,
        reply: (o) => _meAs(o, ['coach']),
      );
      await app.pump(t);
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.schedule,
        reason: '$size',
      );
    }
  });

  // What the browser is told of each move: the address, and whether it takes
  // the place of the entry before it.
  List<(String, bool)> browserHistory(WidgetTester t) {
    final told = <(String, bool)>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        if (call.method == 'routeInformationUpdated') {
          final args = call.arguments as Map<Object?, Object?>;
          told.add((args['uri']! as String, args['replace']! as bool));
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
    return told;
  }

  testWidgets(
    "a refresh adds nothing to the browser's history, so Back goes to "
    'the screen before',
    (t) async {
      t.platformDispatcher.defaultRouteNameTestValue = Routes.schedule;
      addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
      final told = browserHistory(t);
      final app = TestApp(
        token: 'tok',
        web: true,
        reply: (o) => _meAs(o, ['coach']),
      );
      await app.pump(t);
      expect(told.last, (Routes.schedule, true));
      expect(told.where((move) => !move.$2), isEmpty);
    },
  );

  testWidgets("signing in leaves no sign-in page in the browser's history", (
    t,
  ) async {
    final told = browserHistory(t);
    final app = TestApp(
      web: true,
      reply: (o) => o.path == '/api/v1/sessions'
          ? jsonReply(201, sessionJson())
          : _meAs(o, ['coach']),
    );
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.signInEmail).ignore();
    await t.pumpAndSettle();
    expect(told.last, (Routes.signInEmail, false));
    unawaited(
      app.container
          .read(sessionControllerProvider.notifier)
          .signInWithEmail('daniel@example.sg', 'password'),
    );
    await t.pumpAndSettle();
    expect(told.last, (Routes.home, true));
  });

  testWidgets(
    'in a browser the address is the screen opened over another, so a '
    'refresh opens it',
    (t) async {
      final told = browserHistory(t);
      final app = TestApp(
        token: 'tok',
        web: true,
        reply: (o) => _meAs(o, ['coach']),
      );
      await app.pump(t);
      app.container.read(routerProvider).push(Routes.settings).ignore();
      await t.pumpAndSettle();
      expect(told.last, (Routes.settings, false));
    },
  );

  testWidgets("Back from a lesson's chat goes to the lesson, not to the page "
      'that opens the chat', (t) async {
    final told = browserHistory(t);
    final app = TestApp(
      token: 'tok',
      web: true,
      reply: (o) => o.path == '/api/v1/coach/conversations'
          ? jsonReply(200, {
              'conversation': {'id': 'c1'},
            })
          : _meAs(o, ['coach']),
    );
    await app.pump(t);
    app.container
        .read(routerProvider)
        .push(Routes.chatFromLesson('l1'))
        .ignore();
    await t.pumpAndSettle();
    expect(told.last, (Routes.chat('c1'), true));
  });

  testWidgets(
    "a refresh while HiCoach can't be reached still knows the screen",
    (t) async {
      addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
      final told = browserHistory(t);
      var down = true;
      TestApp open(String at) {
        t.platformDispatcher.defaultRouteNameTestValue = at;
        return TestApp(
          token: 'tok',
          web: true,
          reply: (o) => down ? errorReply(503, 'down') : _meAs(o, ['coach']),
        );
      }

      await open('/wallet?show=stats').pump(t);
      expect(find.text('Try again'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      down = false;
      final app = open(told.last.$1);
      await app.pump(t);
      expect(
        '${app.container.read(routerProvider).state.uri}',
        '/wallet?show=stats',
      );
    },
  );

  testWidgets('a refresh that finds nobody signed in keeps no screen for the '
      'next person', (t) async {
    t.platformDispatcher.defaultRouteNameTestValue = Routes.schedule;
    addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
    final app = TestApp(
      web: true,
      reply: (o) => o.path == '/api/v1/sessions'
          ? jsonReply(201, sessionJson())
          : _meAs(o, ['coach']),
    );
    await app.pump(t);
    unawaited(
      app.container
          .read(sessionControllerProvider.notifier)
          .signInWithEmail('daniel@example.sg', 'password'),
    );
    await t.pumpAndSettle();
    expect(app.container.read(routerProvider).state.uri.path, Routes.home);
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
