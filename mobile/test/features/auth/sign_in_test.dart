import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show TextField, TextInputType, AutofillHints;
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

void main() {
  testWidgets('sign in screen matches the design copy', (t) async {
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
    testWidgets('sign-in stores the token and opens Home', (t) async {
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

    testWidgets('a wrong password shows the message and stays', (t) async {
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

    testWidgets('Sign in is disabled until both fields are filled', (t) async {
      final app = TestApp(reply: (_) => errorReply(401, 'invalid_login'));
      await app.pump(t);
      await _openEmail(t);
      await t.tap(find.text('Sign in'));
      await t.pump();
      expect(app.adapter.requests, isEmpty);
    });

    testWidgets(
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

    testWidgets('a lost connection says so and keeps the form', (t) async {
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

  group('Google and Apple', () {
    testWidgets('not set up without a client id', (t) async {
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

    testWidgets('Google posts the ID token and signs in', (t) async {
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

    testWidgets('Apple posts the identity token and name', (t) async {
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

    testWidgets('a 503 says the provider is unavailable', (t) async {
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

    testWidgets('cancelling the sheet does nothing', (t) async {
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
