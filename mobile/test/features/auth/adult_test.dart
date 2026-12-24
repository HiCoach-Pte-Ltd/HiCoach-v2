import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';

const _google = '/api/v1/sessions/google';
const _apple = '/api/v1/sessions/apple';

/// Nobody has this Google or Apple account: [ticked] answers the sign-in sent
/// again with the tick.
TestApp _new({FutureOr<ResponseBody> Function(RequestOptions)? ticked}) =>
    TestApp(
      reply: (o) => (o.data as Map?)?['adult'] == true
          ? (ticked?.call(o) ?? jsonReply(201, sessionJson()))
          : errorReply(409, 'adult_needed'),
    );

Future<void> _open(WidgetTester t, TestApp app, String provider) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  await app.pump(t);
  final button = find.text('Continue with $provider');
  await t.ensureVisible(button);
  await t.tap(button);
  await t.pumpAndSettle();
}

FilledButton _button(WidgetTester t) => t.widget<FilledButton>(
  find.widgetWithText(FilledButton, 'Make my account'),
);

void main() {
  testWidgets('someone new ticks that they are 18 or over, and the same '
      'sign-in goes again with it', (t) async {
    final app = _new();
    await _open(t, app, 'Google');

    expect(app.requestsTo('POST', _google).single.data, {
      'id_token': 'google-id-token',
      'adult': false,
    });
    expect(
      find.text('Only people of 18 and over have their own sign-in.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Under 18? A parent makes the account and adds you as their child.',
      ),
      findsOneWidget,
    );
    expect(_button(t).onPressed, isNull, reason: 'not ticked yet');
    expect(app.container.read(sessionControllerProvider), isA<SignedOut>());

    await t.tap(find.text("I'm 18 or over"));
    await t.pump();
    await t.tap(find.text('Make my account'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _google).last.data, {
      'id_token': 'google-id-token',
      'adult': true,
    });
    expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Apple: everything Apple gave goes again, and going back sends '
      'nothing', (t) async {
    final app = _new();
    await _open(t, app, 'Apple');
    final first = app.requestsTo('POST', _apple).single.data as Map;

    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Continue with Apple'), findsOneWidget);
    expect(app.requestsTo('POST', _apple), hasLength(1));

    await t.ensureVisible(find.text('Continue with Apple'));
    await t.tap(find.text('Continue with Apple'));
    await t.pumpAndSettle();
    await t.tap(find.text("I'm 18 or over"));
    await t.pump();
    await t.tap(find.text('Make my account'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _apple).last.data, {...first, 'adult': true});
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a sign-in that ran out goes back to Sign in, which says so; no '
      'signal stays', (t) async {
    var online = false;
    final app = _new(
      ticked: (o) => online ? errorReply(401, 'invalid_token') : offline(o),
    );
    await _open(t, app, 'Google');
    await t.tap(find.text("I'm 18 or over"));
    await t.pump();
    await t.tap(find.text('Make my account'));
    await t.pumpAndSettle();
    expect(find.text('Make my account'), findsOneWidget);
    expect(_button(t).onPressed, isNotNull);

    online = true;
    await t.tap(find.text('Make my account'));
    await t.pumpAndSettle();
    expect(find.text("Google sign-in didn't work. Try again."), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('its address alone shows Sign in', (t) async {
    final app = _new();
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.signInAdult);
    await t.pumpAndSettle();
    expect(find.text('Make my account'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
  });
}
