import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:dio/dio.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';

void main() {
  group('restoring a saved session', () {
    testWidgets('200 signs in and opens Home', (t) async {
      final app = TestApp(
        token: 'saved',
        reply: (_) => jsonReply(200, {'user': userJson()}),
      );
      await app.pump(t);
      expect(find.text('Home'), findsOneWidget);
      final me = app.requestsTo('GET', '/api/v1/me').single;
      expect(me.headers['Authorization'], 'Bearer saved');
    });

    testWidgets('401 clears the token and shows Sign in', (t) async {
      final app = TestApp(
        token: 'stale',
        reply: (_) => errorReply(401, 'unauthorized'),
      );
      await app.pump(t);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(await app.tokens.read(), isNull);
    });

    testWidgets('no connection keeps the token and offers a retry', (t) async {
      var online = false;
      final app = TestApp(
        token: 'saved',
        reply: (o) =>
            online ? jsonReply(200, {'user': userJson()}) : offline(o),
      );
      await app.pump(t);
      expect(find.text("Can't reach HiCoach right now."), findsOneWidget);
      expect(find.text('Continue with Google'), findsNothing);
      expect(await app.tokens.read(), 'saved');

      online = true;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a server error also keeps the token', (t) async {
      final app = TestApp(
        token: 'saved',
        reply: (_) => errorReply(500, 'server_error'),
      );
      await app.pump(t);
      expect(find.text('Try again'), findsOneWidget);
      expect(await app.tokens.read(), 'saved');
    });
  });

  testWidgets(
    'a /me answer the app cannot read keeps the token and offers retry',
    (t) async {
      final app = TestApp(
        token: 'saved',
        reply: (_) => jsonReply(200, {
          'user': {'id': 1},
        }),
      );
      await app.pump(t);
      expect(find.text('Try again'), findsOneWidget);
      expect(await app.tokens.read(), 'saved');
    },
  );

  testWidgets('unreadable token storage is cleared and shows Sign in', (
    t,
  ) async {
    final store = RecordingTokenStore(failReads: true);
    final app = TestApp(store: store, reply: (_) => errorReply(500, 'x'));
    await app.pump(t);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(store.clears, 1);
    expect(app.adapter.requests, isEmpty);
  });

  // The old app had this app's id, so its storage is still on the phone.
  group('something else kept under the names the app reads:', () {
    for (final junk in [
      '',
      '{"a":1}',
      '[1]',
      'null',
      'old\nvalue',
      '\u4ee4\u724c',
    ]) {
      Future<TestApp> start(
        WidgetTester t,
        ResponseBody Function(RequestOptions) reply, {
        String? token,
      }) async {
        final app = TestApp(
          token: token ?? junk,
          android: true,
          appVersion: '2.0.0',
          reply: reply,
        );
        for (final store in [
          app.lastSide,
          app.lastArea,
          app.lastLogin,
          app.lastHome,
          app.lastSchedule,
          app.referrerRead,
          app.fullScreenAsked,
          app.waitingLink,
          app.picking,
        ]) {
          await store.write(junk);
        }
        await app.pump(t);
        return app;
      }

      testWidgets('${jsonEncode(junk)} shows Sign in, once', (t) async {
        final app = await start(t, (_) => errorReply(401, 'unauthorized'));
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(await app.tokens.read(), isNull);
      });

      testWidgets('${jsonEncode(junk)} beside a good sign-in opens Home, and '
          'with no signal offers a retry', (t) async {
        var online = false;
        await start(
          t,
          token: 'saved',
          (o) => online ? jsonReply(200, {'user': userJson()}) : offline(o),
        );
        expect(find.text("Can't reach HiCoach right now."), findsOneWidget);
        online = true;
        await t.tap(find.text('Try again'));
        await t.pumpAndSettle();
        expect(find.text('Home'), findsOneWidget);
      });
    }

    testWidgets(
      "a token no request can carry isn't kept, and nothing is sent",
      (t) async {
        final app = TestApp(token: 'old\ntoken', reply: offline);
        await app.pump(t);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(await app.tokens.read(), isNull);
        expect(app.adapter.requests, isEmpty);
      },
    );
  });

  testWidgets('a 401 while restoring clears the token once', (t) async {
    final store = RecordingTokenStore();
    final app = TestApp(
      token: 'stale',
      store: store,
      reply: (_) => errorReply(401, 'unauthorized'),
    );
    await store.write('stale');
    await app.pump(t);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(store.clears, 1);
  });

  // Every sign-in has just been ended, and a check of the requests that was on
  // its way comes back refused in the same moment.
  for (final first in ['the answer', 'the refusal']) {
    testWidgets('the sign-in screen says why, also when another request is '
        'refused in the same moment ($first comes first)', (t) async {
      const notice = 'You are signed out on every phone and in every browser.';
      final app = TestApp(
        token: 'tok',
        reply: (_) => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
      );
      await app.pump(t);
      final session = app.container.read(sessionControllerProvider.notifier);
      void refused() => session.onUnauthorized(
        'tok',
        const ApiError('unauthorized', 'Sign in to continue.', 401),
      );
      if (first == 'the refusal') refused();
      final closing = session.closed(notice);
      if (first == 'the answer') refused();
      await closing;
      await t.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);
      expect(await app.tokens.read(), isNull);
    });
  }

  testWidgets('a late 401 for an old token does not sign out a newer session', (
    t,
  ) async {
    final held = Completer<ResponseBody>();
    final app = TestApp(
      token: 'old',
      reply: (o) {
        if (o.path == '/api/v1/me') return jsonReply(200, {'user': userJson()});
        if (o.path == '/api/v1/sessions') return jsonReply(201, sessionJson());
        // Home loads fine; only the call under test is held.
        if (o.path == '/api/v1/coach/home') {
          return jsonReply(200, readExample('coach_home'));
        }
        if (o.path == '/api/v1/coach/earnings_trend') {
          return jsonReply(200, readExample('coach_earnings_trend'));
        }
        return held.future;
      },
    );
    await app.pump(t);
    final late = app.container
        .read(apiClientProvider)
        .get('/api/v1/coach/schedule')
        .then<Object?>((_) => null, onError: (Object e) => e);
    await t.pump();

    // The person signs in again (new token) while the old request is open.
    unawaited(
      app.container
          .read(sessionControllerProvider.notifier)
          .signInWithEmail('a@b.c', 'pw'),
    );
    await t.pumpAndSettle();
    expect(await app.tokens.read(), 'new-token');

    held.complete(errorReply(401, 'unauthorized'));
    await t.pumpAndSettle();
    expect(await late, isA<ApiError>());
    expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
    expect(await app.tokens.read(), 'new-token');
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('expired token returns to sign in', (t) async {
    final app = TestApp(
      token: 'tok',
      reply: (o) => switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': userJson()}),
        // Home loads fine; the call under test is the one that gets a 401.
        '/api/v1/coach/home' => jsonReply(200, readExample('coach_home')),
        // Home also shows the requests waiting.
        '/api/v1/coach/requests' => jsonReply(
          200,
          readExample('coach_requests'),
        ),
        // And the earnings graph.
        '/api/v1/coach/earnings_trend' => jsonReply(
          200,
          readExample('coach_earnings_trend'),
        ),
        // And the bell's number.
        '/api/v1/notifications/unread' => jsonReply(200, {'unread': 0}),
        _ => errorReply(401, 'unauthorized'),
      },
    );
    await app.pump(t);
    expect(find.text('Home'), findsOneWidget);

    // Any authenticated call that now answers 401.
    final call = app.container
        .read(apiClientProvider)
        .get('/api/v1/coach/schedule')
        .then<Object?>((_) => null, onError: (Object e) => e);
    await t.pumpAndSettle();

    expect(await call, isA<ApiError>());
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    expect(find.textContaining('test message'), findsNothing);
    expect(await app.tokens.read(), isNull);
    expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
  });

  group('an account that has been switched off', () {
    const said = 'test message for account_switched_off';

    testWidgets('is signed out at launch and told why on Sign in', (t) async {
      final app = TestApp(
        token: 'saved',
        reply: (_) => errorReply(401, 'account_switched_off'),
      );
      await app.pump(t);

      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text(said), findsOneWidget);
      expect(await app.tokens.read(), isNull);
      expect(app.requestsTo('GET', '/api/v1/me'), hasLength(1));
    });

    testWidgets('is signed out in the middle of using the app and told why', (
      t,
    ) async {
      var off = false;
      final app = TestApp(
        token: 'tok',
        reply: (o) => off
            ? errorReply(401, 'account_switched_off')
            : switch (o.path) {
                '/api/v1/me' => jsonReply(200, {'user': userJson()}),
                '/api/v1/coach/home' => jsonReply(
                  200,
                  readExample('coach_home'),
                ),
                '/api/v1/coach/requests' => jsonReply(
                  200,
                  readExample('coach_requests'),
                ),
                '/api/v1/coach/earnings_trend' => jsonReply(
                  200,
                  readExample('coach_earnings_trend'),
                ),
                _ => errorReply(404, 'not_found'),
              },
      );
      await app.pump(t);
      expect(find.text('Home'), findsOneWidget);

      off = true;
      final call = app.container
          .read(apiClientProvider)
          .get('/api/v1/coach/schedule')
          .then<Object?>((_) => null, onError: (Object e) => e);
      await t.pumpAndSettle();

      expect(await call, isA<ApiError>());
      expect(find.text('Home'), findsNothing);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text(said), findsOneWidget);
      expect(await app.tokens.read(), isNull);
    });

    testWidgets('is told why in the browser too', (t) async {
      final app = TestApp(
        token: 'saved',
        reply: (_) => errorReply(401, 'account_switched_off'),
        web: true,
      );
      await app.pump(t);

      expect(find.text('Sign in with email'), findsOneWidget);
      expect(find.text(said), findsOneWidget);
    });
  });

  group('a sign-in that ran out', () {
    const said = 'test message for sign_in_ran_out';

    testWidgets('is said at launch', (t) async {
      final app = TestApp(
        token: 'saved',
        reply: (_) => errorReply(401, 'sign_in_ran_out'),
      );
      await app.pump(t);

      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text(said), findsOneWidget);
      expect(await app.tokens.read(), isNull);
    });

    // Signed in on a lesson's page, opened over Home or gone to, then the
    // 30 days run out and [login] signs in.
    Future<TestApp> signInAgain(
      WidgetTester t, {
      required String login,
      bool opened = true,
      bool web = false,
    }) async {
      var over = false;
      final app = TestApp(
        token: 'tok',
        web: web,
        reply: (o) => over && o.path != '/api/v1/sessions'
            ? errorReply(401, 'sign_in_ran_out')
            : switch (o.path) {
                '/api/v1/me' => jsonReply(200, {'user': userJson()}),
                '/api/v1/sessions' => jsonReply(201, {
                  'token': 'new',
                  'user': {...userJson(), 'id': login},
                }),
                '/api/v1/coach/lessons/7' => jsonReply(
                  200,
                  readExample('coach_lesson'),
                ),
                _ => errorReply(404, 'not_found'),
              },
      );
      await app.pump(t);
      final router = app.container.read(routerProvider);
      if (opened) {
        router.push(Routes.lesson('7')).ignore();
      } else {
        router.go(Routes.lesson('7'));
      }
      await t.pumpAndSettle();

      over = true;
      final call = app.container
          .read(apiClientProvider)
          .get('/api/v1/coach/schedule')
          .then<Object?>((_) => null, onError: (Object e) => e);
      await t.pumpAndSettle();
      expect(await call, isA<ApiError>());
      expect(find.text(said), findsOneWidget);

      over = false;
      final signIn = app.container
          .read(sessionControllerProvider.notifier)
          .signInWithEmail('daniel@example.sg', 'secret');
      await t.pumpAndSettle();
      await signIn;
      await t.pumpAndSettle();
      return app;
    }

    String at(TestApp app) =>
        app.container.read(routerProvider).state.uri.toString();

    for (final opened in [true, false]) {
      testWidgets('goes back to the screen that was open '
          '(${opened ? 'over Home' : 'by its address'})', (t) async {
        final app = await signInAgain(
          t,
          login: userJson()['id']! as String,
          opened: opened,
        );
        expect(at(app), Routes.lesson('7'));
        expect(find.text(said), findsNothing);
      });
    }

    testWidgets('goes back in a browser that was refreshed before', (t) async {
      t.platformDispatcher.defaultRouteNameTestValue = Routes.schedule;
      addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
      final app = await signInAgain(
        t,
        login: userJson()['id']! as String,
        web: true,
      );
      expect(at(app), Routes.lesson('7'));
    });

    testWidgets('opens Home for somebody else who signs in', (t) async {
      final app = await signInAgain(t, login: 'somebody-else');
      expect(at(app), Routes.home);
    });
  });

  group('sign out', () {
    testWidgets('from Account calls DELETE and clears the token', (t) async {
      final app = TestApp(
        token: 'tok',
        reply: (o) => o.method == 'DELETE'
            ? ResponseBody.fromString('', 204)
            : jsonReply(200, {
                'user': userJson(sides: ['student']),
              }),
      );
      await app.pump(t);
      await t.tap(find.text('Account'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Sign out'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));
      expect(await app.tokens.read(), isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testWidgets('says it is working while the server is slow, and asks once', (
      t,
    ) async {
      final answer = Completer<ResponseBody>();
      final app = TestApp(
        token: 'tok',
        reply: (o) => o.method == 'DELETE'
            ? answer.future
            : jsonReply(200, {
                'user': userJson(sides: ['student']),
              }),
      );
      await app.pump(t);
      await t.tap(find.text('Account'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Sign out'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(find.text('Sign out'), findsNothing);
      await t.tap(find.text('Signing out…'));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));

      answer.complete(ResponseBody.fromString('', 204));
      await t.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testWidgets('still signs out when the call fails', (t) async {
      final app = TestApp(
        token: 'tok',
        reply: (o) => o.method == 'DELETE'
            ? offline(o)
            : jsonReply(200, {
                'user': userJson(sides: ['student']),
              }),
      );
      await app.pump(t);
      await t.tap(find.text('Account'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Sign out'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(await app.tokens.read(), isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
    });
  });
}
