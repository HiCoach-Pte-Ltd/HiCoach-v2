import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart'
    show AutofillHints, FilledButton, TextField, TextInputType;
import 'package:hi_coach/core/auth/session_controller.dart';

import '../../support/fake_api.dart';

Future<void> _openEmail(WidgetTester t) async {
  await t.tap(find.text('Sign in with email'));
  await t.pumpAndSettle();
}

Future<void> _fillEmail(WidgetTester t, String email, String password) async {
  await t.enterText(find.byType(TextField).at(0), email);
  await t.enterText(find.byType(TextField).at(1), password);
  await t.pump();
}

/// A widget test run as if on [platform].
void testOn(
  TargetPlatform platform,
  String name,
  Future<void> Function(WidgetTester) body,
) {
  testWidgets(name, (t) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await body(t);
  });
}

void main() {
  testOn(TargetPlatform.iOS, 'sign in screen matches the design copy', (
    t,
  ) async {
    final app = TestApp(reply: (_) => errorReply(401, 'unauthorized'));
    await app.pump(t);
    for (final s in [
      'Coach more.',
      'Chase less.',
      'Your lessons, students and payments in one place.',
      'Sign in or create an account',
      'New to HiCoach? Start with Google or Apple.',
      'Continue with Google',
      'Continue with Apple',
      'Already use an email and password?',
      'Sign in with email',
      'By continuing you agree to our terms and privacy policy.',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  group('email', () {
    testOn(TargetPlatform.iOS, 'sign-in stores the token and opens Home', (
      t,
    ) async {
      final app = TestApp(
        reply: (o) => o.path == '/api/v1/sessions'
            ? jsonReply(201, sessionJson())
            : errorReply(404, 'not_found'),
      );
      await app.pump(t);
      await _openEmail(t);
      await _fillEmail(t, '  Mei@Example.com ', 'secret-pw');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();

      expect(await app.tokens.read(), 'new-token');
      expect(find.text('Home'), findsOneWidget);
      final sent = app.requestsTo('POST', '/api/v1/sessions').single;
      expect(sent.data, {'email': 'Mei@Example.com', 'password': 'secret-pw'});
    });

    testOn(TargetPlatform.iOS, 'a wrong password shows the message and stays', (
      t,
    ) async {
      final app = TestApp(reply: (_) => errorReply(401, 'invalid_login'));
      await app.pump(t);
      await _openEmail(t);
      await _fillEmail(t, 'mei@example.com', 'wrong');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();

      expect(find.text("That email and password don't match."), findsOneWidget);
      expect(find.text('Sign in with email'), findsOneWidget); // app bar title
      expect(await app.tokens.read(), isNull);
      expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
    });

    testOn(
      TargetPlatform.iOS,
      'Sign in is disabled until both fields are filled',
      (t) async {
        final app = TestApp(reply: (_) => errorReply(401, 'invalid_login'));
        await app.pump(t);
        await _openEmail(t);
        await t.tap(find.text('Sign in'));
        await t.pump();
        expect(app.adapter.requests, isEmpty);
      },
    );

    testOn(
      TargetPlatform.iOS,
      'fields ask for an email keyboard, autofill and a hidden password',
      (t) async {
        final app = TestApp(reply: (_) => errorReply(401, 'invalid_login'));
        await app.pump(t);
        await _openEmail(t);
        final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
        expect(fields[0].keyboardType, TextInputType.emailAddress);
        expect(fields[0].autofillHints, [AutofillHints.email]);
        expect(fields[1].obscureText, isTrue);
        expect(fields[1].autofillHints, [AutofillHints.password]);
      },
    );

    testOn(TargetPlatform.iOS, 'a lost connection says so and keeps the form', (
      t,
    ) async {
      final app = TestApp(reply: offline);
      await app.pump(t);
      await _openEmail(t);
      await _fillEmail(t, 'mei@example.com', 'pw');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Could not reach HiCoach. Check your connection and try again.',
        ),
        findsOneWidget,
      );
    });
  });

  testOn(TargetPlatform.android, 'Android offers Apple when it is configured', (
    t,
  ) async {
    final app = TestApp(reply: (_) => errorReply(401, 'unauthorized'));
    await app.pump(t);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Apple'), findsOneWidget);
  });

  testOn(
    TargetPlatform.android,
    'Android hides Apple when it is not configured',
    (t) async {
      final app = TestApp(
        reply: (_) => errorReply(401, 'unauthorized'),
        social: FakeSocialSignIn(appleConfigured: false),
      );
      await app.pump(t);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with Apple'), findsNothing);
    },
  );

  testOn(TargetPlatform.android, 'Apple sign-in on Android posts the token', (
    t,
  ) async {
    final app = TestApp(
      reply: (o) => o.path == '/api/v1/sessions/apple'
          ? jsonReply(201, sessionJson())
          : errorReply(401, 'unauthorized'),
    );
    await app.pump(t);
    await t.tap(find.text('Continue with Apple'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '/api/v1/sessions/apple').single.data,
      containsPair('identity_token', 'apple-identity-token'),
    );
  });

  testOn(
    TargetPlatform.iOS,
    'an answer the app cannot read re-enables the form',
    (t) async {
      final app = TestApp(
        reply: (o) => o.path == '/api/v1/sessions'
            ? jsonReply(201, {'token': 'x'}) // no user
            : errorReply(404, 'not_found'),
      );
      await app.pump(t);
      await _openEmail(t);
      await _fillEmail(t, 'mei@example.com', 'pw');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(find.text('Something went wrong. Try again.'), findsOneWidget);
      expect(await app.tokens.read(), isNull);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
            .onPressed,
        isNotNull,
      );
      expect(t.widget<TextField>(find.byType(TextField).at(0)).enabled, isTrue);
    },
  );

  group('Google and Apple', () {
    testOn(TargetPlatform.iOS, 'not set up without a client id', (t) async {
      final app = TestApp(
        reply: (_) => errorReply(401, 'unauthorized'),
        social: FakeSocialSignIn(
          googleConfigured: false,
          appleConfigured: false,
        ),
      );
      await app.pump(t);
      await t.tap(find.text('Continue with Google'));
      await t.pump();
      expect(
        find.text("Google sign-in isn't set up in this build yet."),
        findsOneWidget,
      );
      await t.tap(find.text('Continue with Apple'));
      await t.pump();
      expect(
        find.text("Apple sign-in isn't set up in this build yet."),
        findsOneWidget,
      );
      expect(app.adapter.requests, isEmpty);
    });

    testOn(TargetPlatform.iOS, 'Google posts the ID token and signs in', (
      t,
    ) async {
      final app = TestApp(
        reply: (o) => o.path == '/api/v1/sessions/google'
            ? jsonReply(201, sessionJson())
            : errorReply(404, 'not_found'),
      );
      await app.pump(t);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/sessions/google').single.data, {
        'id_token': 'google-id-token',
      });
      expect(await app.tokens.read(), 'new-token');
      expect(find.text('Home'), findsOneWidget);
    });

    testOn(TargetPlatform.iOS, 'Apple posts the identity token and name', (
      t,
    ) async {
      final app = TestApp(
        reply: (o) => o.path == '/api/v1/sessions/apple'
            ? jsonReply(201, sessionJson(roles: []))
            : errorReply(404, 'not_found'),
      );
      await app.pump(t);
      await t.tap(find.text('Continue with Apple'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/sessions/apple').single.data, {
        'identity_token': 'apple-identity-token',
        'name': 'Mei Tan',
      });
      expect(
        find.text('Coach setup is coming in the next update'),
        findsOneWidget,
      );
    });

    testOn(TargetPlatform.iOS, 'a 503 says the provider is unavailable', (
      t,
    ) async {
      final app = TestApp(
        reply: (_) => errorReply(503, 'provider_unavailable'),
      );
      await app.pump(t);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(
        find.text(
          "Google sign-in isn't available right now. Try again in a minute.",
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Continue with Apple'));
      await t.pumpAndSettle();
      expect(
        find.text(
          "Apple sign-in isn't available right now. Try again in a minute.",
        ),
        findsOneWidget,
      );
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testOn(TargetPlatform.iOS, 'cancelling the sheet does nothing', (t) async {
      final app = TestApp(
        reply: (_) => errorReply(500, 'x'),
        social: FakeSocialSignIn(googleToken: null),
      );
      await app.pump(t);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(app.adapter.requests, isEmpty);
      expect(find.text('Continue with Google'), findsOneWidget);
    });
  });
}
