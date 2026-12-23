import 'dart:async';
import 'dart:ui' show AppLifecycleState, Offset, Size;

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/push/firebase_push_phone.dart';
import 'package:hi_coach/core/push/push_devices.dart';
import 'package:hi_coach/core/push/push_phone.dart';

import '../../support/fake_api.dart';
import '../../support/fake_push.dart';
import '../../support/parse_example.dart';

// Firebase in the app (slice 8, piece 2): the first Home asks once for
// notifications, and the server hears which phone this sign-in uses, for
// push. Firebase itself is never reached: the phone is FakePushPhone.

const _coachLine =
    'Hear about lesson requests and changes as they come in, even with the '
    'app closed.';
const _studentLine =
    'Hear about changes to your lessons and anything waiting for your '
    'answer, even with the app closed.';

/// The test server. [devices] answers `POST /api/v1/devices`.
ResponseBody Function(RequestOptions) _server({
  List<String> sides = const ['coach'],
  ResponseBody Function(RequestOptions)? devices,
}) =>
    (o) => switch ((o.method, o.path)) {
      ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson(sides: sides)}),
      ('POST', '/api/v1/sessions') => jsonReply(201, sessionJson(sides: sides)),
      ('DELETE', '/api/v1/session') => ResponseBody.fromString('', 204),
      ('POST', '/api/v1/devices') =>
        devices?.call(o) ??
            jsonReply(200, {
              'device': {'platform': 'android'},
            }),
      ('DELETE', '/api/v1/devices') => ResponseBody.fromString('', 204),
      ('GET', '/api/v1/coach/home') => jsonReply(
        200,
        readExample('coach_home'),
      ),
      ('GET', '/api/v1/coach/requests') => jsonReply(
        200,
        readExample('coach_requests'),
      ),
      ('GET', '/api/v1/coach/earnings_trend') => jsonReply(
        200,
        readExample('coach_earnings_trend'),
      ),
      ('GET', '/api/v1/student/home') => jsonReply(
        200,
        readExample('student_home'),
      ),
      _ => errorReply(404, 'not_found'),
    };

TestApp _app(
  FakePushPhone phone, {
  String? token,
  List<String> sides = const ['coach'],
  ResponseBody Function(RequestOptions)? devices,
}) => TestApp(
  token: token,
  reply: _server(sides: sides, devices: devices),
  overrides: [pushPhoneProvider.overrideWithValue(phone)],
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

Future<void> _signIn(WidgetTester t, TestApp app) async {
  // Not awaited here: the request finishes as the test pumps frames.
  unawaited(
    app.container
        .read(sessionControllerProvider.notifier)
        .signInWithEmail('mei@example.com', 'a password'),
  );
  await t.pumpAndSettle();
}

Future<void> _signOut(WidgetTester t, TestApp app) async {
  unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
  await t.pumpAndSettle();
}

Future<void> _backToTheFront(WidgetTester t) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpAndSettle();
}

/// What the server was sent at `POST /api/v1/devices`, in order.
List<Map<String, dynamic>> _sent(TestApp app) => [
  for (final r in app.requestsTo('POST', '/api/v1/devices'))
    r.data as Map<String, dynamic>,
];

void main() {
  group('asking for notifications', () {
    testPhone(
      "the first Home asks once, with one line, and Continue opens the phone's question",
      (t) async {
        final phone = FakePushPhone();
        final app = _app(phone);
        await app.pump(t);
        expect(find.text('Turn on notifications'), findsNothing);

        await _signIn(t, app);
        expect(find.text('Turn on notifications'), findsOneWidget);
        expect(find.text(_coachLine), findsOneWidget);
        expect(phone.asks, 0);

        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();
        expect(phone.asks, 1);
        expect(find.text('Turn on notifications'), findsNothing);

        // Not on the second Home.
        app.container.read(routerProvider).go(Routes.schedule);
        await t.pumpAndSettle();
        app.container.read(routerProvider).go(Routes.home);
        await t.pumpAndSettle();
        expect(find.text('Turn on notifications'), findsNothing);

        // Nor after signing in again.
        await _signOut(t, app);
        await _signIn(t, app);
        expect(find.text('Home'), findsWidgets);
        expect(find.text('Turn on notifications'), findsNothing);
        expect(phone.asks, 1);
      },
    );

    testPhone('at twice the text size the sheet still fits and works', (
      t,
    ) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.view.physicalSize = const Size(390, 844);
      final phone = FakePushPhone();
      final app = _app(phone, token: 'saved', sides: ['student']);
      await app.pump(t);
      expect(find.text(_studentLine), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(
        find.bySemanticsLabel('Turn on notifications'),
        findsOneWidget,
        reason: 'the title is read out',
      );
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(phone.asks, 1);
    });

    testPhone('a student is told why in their own words', (t) async {
      final phone = FakePushPhone();
      final app = _app(phone, sides: ['student']);
      await app.pump(t);
      await _signIn(t, app);
      expect(find.text(_studentLine), findsOneWidget);
      expect(find.text(_coachLine), findsNothing);
    });

    testPhone(
      "closing the sheet another way still opens the phone's question",
      (t) async {
        final phone = FakePushPhone();
        final app = _app(phone);
        await app.pump(t);
        await _signIn(t, app);
        await t.tapAt(const Offset(195, 10)); // the dimmed Home above it
        await t.pumpAndSettle();
        expect(find.text('Turn on notifications'), findsNothing);
        expect(phone.asks, 1);
      },
    );

    testPhone(
      'a phone that has answered already (the app opened again, or an older '
      'Android that never asks) is not asked',
      (t) async {
        final phone = FakePushPhone(asked: true, notifications: true);
        final app = _app(phone, token: 'saved');
        await app.pump(t);
        expect(find.text('Home'), findsWidgets);
        expect(find.text('Turn on notifications'), findsNothing);
        expect(phone.asks, 0);
      },
    );
  });

  group(
    'asking a coach to allow full-screen notices (Android 14 and later)',
    () {
      const title = 'Show requests over the lock screen';

      testPhone(
        "after notifications, once, with a button to the phone's setting; the "
        'server hears the alarm can show',
        (t) async {
          final phone = FakePushPhone(fullScreen: false);
          final app = _app(phone);
          await app.pump(t);
          await _signIn(t, app);
          expect(find.text(title), findsNothing, reason: 'notifications first');

          await t.tap(find.text('Continue'));
          await t.pumpAndSettle();
          expect(find.text(title), findsOneWidget);
          expect(
            find.bySemanticsLabel(title),
            findsOneWidget,
            reason: 'the title is read out',
          );
          expect(phone.fullScreenAsks, 0);

          await t.tap(find.text('Open settings'));
          await t.pumpAndSettle();
          expect(phone.fullScreenAsks, 1);
          expect(find.text(title), findsNothing);
          expect(_sent(app).last['allows_alarm'], isTrue);

          // Not on the next Home, nor after signing in again.
          app.container.read(routerProvider).go(Routes.schedule);
          await t.pumpAndSettle();
          app.container.read(routerProvider).go(Routes.home);
          await t.pumpAndSettle();
          await _signOut(t, app);
          await _signIn(t, app);
          expect(find.text('Home'), findsWidgets);
          expect(find.text(title), findsNothing);
          expect(phone.fullScreenAsks, 1);
        },
      );

      testPhone(
        '"Not now" closes it, and it is not asked again on this phone',
        (t) async {
          final phone = FakePushPhone(
            asked: true,
            notifications: true,
            fullScreen: false,
          );
          final asked = InMemoryTokenStore();
          var app = TestApp(
            token: 'saved',
            reply: _server(),
            fullScreenAsked: asked,
            overrides: [pushPhoneProvider.overrideWithValue(phone)],
          );
          await app.pump(t);
          expect(find.text(title), findsOneWidget);
          await t.tap(find.text('Not now'));
          await t.pumpAndSettle();
          expect(find.text(title), findsNothing);
          expect(phone.fullScreenAsks, 0);
          expect(_sent(app).last['allows_alarm'], isFalse);

          // The app opened again later: the phone remembers it asked.
          app = TestApp(
            token: 'saved',
            reply: _server(),
            fullScreenAsked: asked,
            overrides: [pushPhoneProvider.overrideWithValue(phone)],
          );
          await app.pump(t);
          expect(find.text('Home'), findsWidgets);
          expect(find.text(title), findsNothing);
        },
      );

      testPhone(
        "what the coach chose in the phone's setting reaches the server when "
        'the app comes back to the front',
        (t) async {
          final phone = FakePushPhone(
            asked: true,
            notifications: true,
            fullScreen: false,
          );
          final app = _app(phone, token: 'saved');
          await app.pump(t);
          await t.tap(find.text('Not now'));
          await t.pumpAndSettle();
          expect(_sent(app).last['allows_alarm'], isFalse);

          // Switched on in the phone's settings later, with the app away.
          phone.fullScreen = true;
          await _backToTheFront(t);
          expect(_sent(app).last['allows_alarm'], isTrue);
        },
      );

      testPhone('at twice the text size the sheet still fits and works', (
        t,
      ) async {
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        t.view.physicalSize = const Size(390, 844);
        final phone = FakePushPhone(
          asked: true,
          notifications: true,
          fullScreen: false,
        );
        await _app(phone, token: 'saved').pump(t);
        expect(find.text(title), findsOneWidget);
        // The coach's Home under it overflows at twice the text size already
        // (its money band); only the sheet is checked here: all of it can be
        // reached on the screen.
        t.takeException();
        for (final words in ['Not now', 'Open settings']) {
          await t.ensureVisible(find.text(words));
          await t.pumpAndSettle();
          expect(
            (Offset.zero & t.view.physicalSize).contains(
              t.getRect(find.text(words)).center,
            ),
            isTrue,
            reason: words,
          );
        }
        await t.tap(find.text('Open settings'));
        await t.pumpAndSettle();
        expect(phone.fullScreenAsks, 1);
      });

      final notAsked = <String, (FakePushPhone, List<String>)>{
        'a student': (
          FakePushPhone(asked: true, notifications: true, fullScreen: false),
          ['student'],
        ),
        'a coach on an iPhone': (
          FakePushPhone(
            asked: true,
            notifications: true,
            fullScreen: false,
            platform: 'ios',
          ),
          ['coach'],
        ),
        'a coach whose phone allows it already (or is older than Android 14)': (
          FakePushPhone(asked: true, notifications: true),
          ['coach'],
        ),
        'a coach with notifications off': (
          FakePushPhone(asked: true, fullScreen: false),
          ['coach'],
        ),
      };
      for (final MapEntry(key: who, value: (phone, sides))
          in notAsked.entries) {
        testPhone('$who is not asked', (t) async {
          final app = _app(phone, token: 'saved', sides: sides);
          await app.pump(t);
          expect(find.text('Home'), findsWidgets);
          expect(find.text(title), findsNothing);
          expect(phone.fullScreenAsks, 0);
        });
      }
    },
  );

  group('telling the server about the phone', () {
    testPhone(
      'after signing in, with the token, the platform, what it allows and the '
      "app's version; again with the answer to the phone's question",
      (t) async {
        final phone = FakePushPhone();
        final app = _app(phone);
        await app.pump(t);
        expect(_sent(app), isEmpty);

        await _signIn(t, app);
        expect(_sent(app), [
          {
            'token': 'push-token-1',
            'platform': 'android',
            'allows_notifications': false,
            'allows_alarm': false,
            'app_version': appVersion,
          },
        ]);
        expect(
          app.requestsTo('POST', '/api/v1/devices').single.uri.toString(),
          isNot(contains('push-token-1')),
        );

        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();
        expect(_sent(app).last['allows_notifications'], isTrue);
      },
    );

    testPhone('when Firebase changes the token', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, token: 'saved');
      await app.pump(t);
      phone.changeToken('push-token-2');
      await t.pumpAndSettle();
      expect(_sent(app).last['token'], 'push-token-2');
    });

    testPhone(
      'when the app opens signed in, and each time it comes to the front',
      (t) async {
        final phone = FakePushPhone(asked: true);
        final app = _app(phone, token: 'saved');
        await app.pump(t);
        expect(_sent(app), hasLength(1));

        await _backToTheFront(t);
        expect(_sent(app), hasLength(2));
      },
    );

    testPhone('nothing while signed out', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      phone.changeToken('push-token-2');
      await _backToTheFront(t);
      expect(app.requestsTo('POST', '/api/v1/devices'), isEmpty);
    });

    for (final failure in <String, ResponseBody Function(RequestOptions)>{
      'no connection': offline,
      'a server error': (_) => errorReply(500, 'server_error'),
    }.entries) {
      testPhone(
        'a send that fails (${failure.key}) is silent and goes again next time',
        (t) async {
          var failing = true;
          final phone = FakePushPhone(asked: true);
          final app = _app(
            phone,
            token: 'saved',
            devices: (o) => failing
                ? failure.value(o)
                : jsonReply(200, {
                    'device': {'platform': 'android'},
                  }),
          );
          await app.pump(t);
          expect(_sent(app), hasLength(1));
          expect(find.text('Home'), findsWidgets);
          expect(find.textContaining('test message'), findsNothing);
          expect(find.textContaining('Could not reach HiCoach'), findsNothing);

          failing = false;
          await _backToTheFront(t);
          expect(_sent(app), hasLength(2));
          expect(_sent(app).last['token'], 'push-token-1');
        },
      );
    }
  });

  group('signing out', () {
    testPhone(
      'removes the phone, with the token in the body, before the session '
      'ends, then throws the token away on the phone',
      (t) async {
        final phone = FakePushPhone(asked: true);
        final app = _app(phone, token: 'saved');
        await app.pump(t);
        await _signOut(t, app);

        final removal = app.requestsTo('DELETE', '/api/v1/devices').single;
        expect(removal.data, {'token': 'push-token-1'});
        expect(removal.uri.toString(), isNot(contains('push-token-1')));
        expect(removal.headers['Authorization'], 'Bearer saved');
        final order = [
          for (final r in app.adapter.requests)
            if (r.method == 'DELETE') r.path,
        ];
        expect(order, ['/api/v1/devices', '/api/v1/session']);
        expect(phone.deletes, 1);
        expect(find.text('Continue with Google'), findsOneWidget);

        // The new token Firebase makes is not sent while signed out.
        phone.changeToken('push-token-3');
        await _backToTheFront(t);
        expect(_sent(app), hasLength(1));

        // Signing in again sends the new token.
        await _signIn(t, app);
        expect(_sent(app).last['token'], 'push-token-3');
      },
    );

    testPhone('a token on its way when signing out starts is not sent', (
      t,
    ) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, token: 'saved');
      await app.pump(t);
      expect(_sent(app), hasLength(1));

      final answer = phone.permissionWaits = Completer<void>();
      phone.changeToken('push-token-2');
      await t.pump();
      await _signOut(t, app);
      answer.complete();
      await t.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(_sent(app), hasLength(1));
    });

    testPhone('a signed-out phone coming to the front leaves Firebase '
        'alone', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      await _backToTheFront(t);
      expect(phone.starts, 0);
      expect(_sent(app), isEmpty);
    });

    testPhone('a phone that never answers holds signing out up for 8 seconds '
        'at most', (t) async {
      final phone = FakePushPhone(asked: true)..stuck = true;
      final app = _app(phone, token: 'saved');
      await app.pump(t);
      unawaited(
        app.container.read(sessionControllerProvider.notifier).signOut(),
      );
      await t.pump(const Duration(seconds: 7));
      expect(app.requestsTo('DELETE', '/api/v1/session'), isEmpty);
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testPhone('still signs out when removing the phone fails', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = TestApp(
        token: 'saved',
        reply: (o) => o.path == '/api/v1/devices' && o.method == 'DELETE'
            ? offline(o)
            : _server()(o),
        overrides: [pushPhoneProvider.overrideWithValue(phone)],
      );
      await app.pump(t);
      await _signOut(t, app);
      expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));
      expect(phone.deletes, 1);
      expect(await app.tokens.read(), isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
    });
  });

  group('builds without push', () {
    const six = FirebaseSettings(
      projectId: 'hicoach-test',
      senderId: '123',
      androidApiKey: 'android-key',
      androidAppId: '1:123:android:abc',
      iosApiKey: 'ios-key',
      iosAppId: '1:123:ios:abc',
    );

    test('Firebase is used only on a phone build with all six values', () {
      expect(
        pushPhoneFor(web: false, platform: TargetPlatform.android),
        isA<NoPushPhone>(),
        reason: 'the tests are built without the values',
      );
      expect(
        pushPhoneFor(
          web: false,
          platform: TargetPlatform.android,
          settings: const FirebaseSettings(
            projectId: 'hicoach-test',
            senderId: '123',
            androidApiKey: 'android-key',
            androidAppId: '1:123:android:abc',
            iosApiKey: 'ios-key',
          ),
        ),
        isA<NoPushPhone>(),
      );
      expect(
        pushPhoneFor(
          web: true,
          platform: TargetPlatform.android,
          settings: six,
        ),
        isA<NoPushPhone>(),
        reason: 'the browser build has no push',
      );
      expect(
        pushPhoneFor(web: false, platform: TargetPlatform.macOS, settings: six),
        isA<NoPushPhone>(),
      );
      expect(
        pushPhoneFor(
          web: false,
          platform: TargetPlatform.android,
          settings: six,
        ).platform,
        'android',
      );
      expect(
        pushPhoneFor(web: false, platform: TargetPlatform.iOS, settings: six),
        isA<FirebasePushPhone>().having((p) => p.platform, 'platform', 'ios'),
      );
    });

    test("each phone gets its own app's settings", () {
      final android = six.optionsFor(TargetPlatform.android)!;
      expect(android.apiKey, 'android-key');
      expect(android.appId, '1:123:android:abc');
      expect(android.messagingSenderId, '123');
      expect(android.projectId, 'hicoach-test');
      final ios = six.optionsFor(TargetPlatform.iOS)!;
      expect(ios.apiKey, 'ios-key');
      expect(ios.appId, '1:123:ios:abc');
      expect(ios.iosBundleId, 'com.app.hiCoach');
    });

    testPhone('nothing is asked or sent, and signing out works as before', (
      t,
    ) async {
      // No override: the phone the app picks for itself, without the values.
      final app = TestApp(reply: _server());
      await app.pump(t);
      await _signIn(t, app);
      expect(find.text('Home'), findsWidgets);
      expect(find.text('Turn on notifications'), findsNothing);
      await _backToTheFront(t);
      await _signOut(t, app);
      expect(
        app.adapter.requests.where((r) => r.path == '/api/v1/devices'),
        isEmpty,
      );
      expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));
    });

    testPhone('the browser build asks nothing and sends nothing', (t) async {
      final app = TestApp(web: true, reply: _server());
      await app.pump(t);
      await _signIn(t, app);
      expect(find.text('Turn on notifications'), findsNothing);
      await _backToTheFront(t);
      expect(
        app.adapter.requests.where((r) => r.path == '/api/v1/devices'),
        isEmpty,
      );
    });
  });
}
