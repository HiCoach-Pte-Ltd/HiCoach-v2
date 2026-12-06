import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        AutofillHints,
        BackButton,
        FilledButton,
        TextButton,
        TextField,
        TextInputType;
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';

import '../../support/fake_api.dart';

const _codePath = '/api/v1/passwords/code';
const _resetPath = '/api/v1/passwords/reset';
const _invalidCode = "That code didn't work. Ask for a new one.";

/// The code endpoint answers 202 {}, the reset endpoint [reset].
FutureOr<ResponseBody> Function(RequestOptions) _api({
  FutureOr<ResponseBody> Function()? code,
  FutureOr<ResponseBody> Function()? reset,
}) =>
    (o) => switch (o.path) {
      _codePath => code?.call() ?? jsonReply(202, <String, dynamic>{}),
      _resetPath => reset?.call() ?? jsonReply(201, sessionJson()),
      _ => errorReply(404, 'not_found'),
    };

FilledButton _primary(WidgetTester t, String label) =>
    t.widget<FilledButton>(find.widgetWithText(FilledButton, label));

/// "Send a new code", the code screen's only text button.
TextButton _resend(WidgetTester t) =>
    t.widget<TextButton>(find.byType(TextButton));

/// A widget test run as if on iOS (Sign in shows Google and Apple).
void _test(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await body(t);
  });
}

/// Sign in > Sign in with email > (email typed) > Forgot password?
Future<void> _openFromEmailSignIn(WidgetTester t, {String email = ''}) async {
  await t.tap(find.text('Sign in with email'));
  await t.pumpAndSettle();
  if (email.isNotEmpty) {
    await t.enterText(find.byType(TextField).at(0), email);
    await t.pump();
  }
  await t.tap(find.text('Forgot password?'));
  await t.pumpAndSettle();
}

/// Opens the code screen for daniel@example.sg.
Future<void> _openCodeScreen(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await _openFromEmailSignIn(t, email: 'daniel@example.sg');
  await t.tap(find.text('Send code'));
  await t.pumpAndSettle();
}

Future<void> _fillCode(WidgetTester t, String code, String password) async {
  await t.enterText(find.byType(TextField).at(0), code);
  await t.enterText(find.byType(TextField).at(1), password);
  await t.pump();
}

void main() {
  group('Reset your password', () {
    _test('opens from email sign-in with the email filled in', (t) async {
      final app = TestApp(reply: _api());
      await app.pump(t);
      await _openFromEmailSignIn(t, email: 'daniel@example.sg');

      expect(find.text('Reset your password'), findsOneWidget);
      expect(
        find.text("Enter your email and we'll send you a code."),
        findsOneWidget,
      );
      expect(find.text('Email'), findsOneWidget);
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'daniel@example.sg');
      expect(field.keyboardType, TextInputType.emailAddress);
      expect(_primary(t, 'Send code').onPressed, isNotNull);
    });

    _test('Send code is disabled while the email is empty', (t) async {
      final app = TestApp(reply: _api());
      await app.pump(t);
      await _openFromEmailSignIn(t);
      expect(_primary(t, 'Send code').onPressed, isNull);
      await t.enterText(find.byType(TextField), '   ');
      await t.pump();
      expect(_primary(t, 'Send code').onPressed, isNull);
    });

    _test('Send code posts the email and opens the code screen', (t) async {
      final app = TestApp(reply: _api());
      await app.pump(t);
      await _openFromEmailSignIn(t);
      await t.enterText(find.byType(TextField), '  Daniel@Example.sg ');
      await t.pump();
      await t.tap(find.text('Send code'));
      await t.pumpAndSettle();

      expect(app.requestsTo('POST', _codePath).single.data, {
        'email': 'Daniel@Example.sg',
      });
      expect(find.text('Enter your code'), findsOneWidget);
      expect(
        find.text(
          'We sent a 6-digit code to Daniel@Example.sg. '
          'It works for 15 minutes.',
        ),
        findsOneWidget,
      );
    });

    _test('Send code is disabled while sending', (t) async {
      final answer = Completer<ResponseBody>();
      final app = TestApp(reply: _api(code: () => answer.future));
      await app.pump(t);
      await _openFromEmailSignIn(t, email: 'daniel@example.sg');
      await t.tap(find.text('Send code'));
      await t.pump();

      expect(_primary(t, 'Send code').onPressed, isNull);
      expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      await t.tap(find.text('Send code'));
      await t.pump();

      answer.complete(jsonReply(202, <String, dynamic>{}));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', _codePath).length, 1);
      expect(find.text('Enter your code'), findsOneWidget);
    });

    _test('a lost connection says so and stays', (t) async {
      final app = TestApp(
        reply: (o) => o.path == _codePath ? offline(o) : _api()(o),
      );
      await app.pump(t);
      await _openFromEmailSignIn(t, email: 'daniel@example.sg');
      await t.tap(find.text('Send code'));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Could not reach HiCoach. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Reset your password'), findsOneWidget);
      expect(_primary(t, 'Send code').onPressed, isNotNull);
    });

    _test('back returns to email sign-in', (t) async {
      final app = TestApp(reply: _api());
      await app.pump(t);
      await _openFromEmailSignIn(t);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('Sign in with email'), findsOneWidget);
      expect(find.text('Reset your password'), findsNothing);
    });

    _test('Forgot password? is a text button, not a second primary', (t) async {
      final app = TestApp(reply: _api());
      await app.pump(t);
      await t.tap(find.text('Sign in with email'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextButton, 'Forgot password?'), findsOne);
      expect(find.byType(FilledButton), findsOneWidget);
    });
  });

  group('Enter your code', () {
    _test('shows its copy and fields', (t) async {
      final app = TestApp(reply: _api());
      await _openCodeScreen(t, app);

      expect(find.text('Enter your code'), findsOneWidget);
      expect(
        find.text(
          'We sent a 6-digit code to daniel@example.sg. '
          'It works for 15 minutes.',
        ),
        findsOneWidget,
      );
      expect(find.text('Code'), findsOneWidget);
      expect(find.text('New password'), findsOneWidget);
      expect(
        find.widgetWithText(TextButton, 'Send a new code in 1:00'),
        findsOne,
      );
      final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields[0].keyboardType, TextInputType.number);
      expect(fields[0].autofillHints, [AutofillHints.oneTimeCode]);
      expect(fields[1].obscureText, isTrue);
      expect(fields[1].autofillHints, [AutofillHints.newPassword]);
    });

    _test('the code field takes 6 digits only', (t) async {
      final app = TestApp(reply: _api());
      await _openCodeScreen(t, app);
      await t.enterText(find.byType(TextField).at(0), '12a34 5678');
      await t.pump();
      expect(
        t.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
        '123456',
      );
    });

    _test('Save and sign in is disabled until the code and password are in', (
      t,
    ) async {
      final app = TestApp(reply: _api());
      await _openCodeScreen(t, app);
      expect(_primary(t, 'Save and sign in').onPressed, isNull);
      await _fillCode(t, '12345', 'new-secret-1');
      expect(_primary(t, 'Save and sign in').onPressed, isNull);
      await _fillCode(t, '123456', '');
      expect(_primary(t, 'Save and sign in').onPressed, isNull);
      await _fillCode(t, '123456', 'new-secret-1');
      expect(_primary(t, 'Save and sign in').onPressed, isNotNull);
    });

    _test('Save posts the email, code and password and signs in to Home', (
      t,
    ) async {
      final app = TestApp(reply: _api());
      await _openCodeScreen(t, app);
      await _fillCode(t, '123456', 'new-secret-1');
      await t.tap(find.text('Save and sign in'));
      await t.pumpAndSettle();

      expect(app.requestsTo('POST', _resetPath).single.data, {
        'email': 'daniel@example.sg',
        'code': '123456',
        'password': 'new-secret-1',
      });
      expect(await app.tokens.read(), 'new-token');
      expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
      expect(find.text('Home'), findsOneWidget);
      expect(app.container.read(routerProvider).state.uri.path, Routes.home);
    });

    _test('invalid_code shows the API message and clears the code', (t) async {
      final app = TestApp(
        reply: _api(
          reset: () => jsonReply(422, {
            'error': {'code': 'invalid_code', 'message': _invalidCode},
          }),
        ),
      );
      await _openCodeScreen(t, app);
      await _fillCode(t, '000000', 'new-secret-1');
      await t.tap(find.text('Save and sign in'));
      await t.pumpAndSettle();

      expect(find.text(_invalidCode), findsOneWidget);
      expect(find.text('Enter your code'), findsOneWidget);
      final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields[0].controller!.text, isEmpty);
      expect(fields[1].controller!.text, 'new-secret-1');
      expect(_primary(t, 'Save and sign in').onPressed, isNull);
      expect(await app.tokens.read(), isNull);

      await t.enterText(find.byType(TextField).at(0), '123456');
      await t.pump();
      expect(_primary(t, 'Save and sign in').onPressed, isNotNull);
    });

    _test('too many tries shows the API message on both screens', (t) async {
      const message = 'Too many tries. Try again in 15 minutes.';
      ResponseBody tooMany() => jsonReply(429, {
        'error': {'code': 'too_many_requests', 'message': message},
      });
      final app = TestApp(reply: _api(reset: tooMany));
      await _openCodeScreen(t, app);
      await _fillCode(t, '123456', 'new-secret-1');
      await t.tap(find.text('Save and sign in'));
      await t.pumpAndSettle();
      expect(find.text(message), findsOneWidget);

      final app2 = TestApp(reply: _api(code: tooMany));
      await app2.pump(t);
      await _openFromEmailSignIn(t, email: 'daniel@example.sg');
      await t.tap(find.text('Send code'));
      await t.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(find.text('Reset your password'), findsOneWidget);
    });

    _test('a password the API refuses shows its message', (t) async {
      const message = 'Use a password of 6 to 128 characters.';
      final app = TestApp(
        reply: _api(
          reset: () => jsonReply(422, {
            'error': {'code': 'invalid_password', 'message': message},
          }),
        ),
      );
      await _openCodeScreen(t, app);
      await _fillCode(t, '123456', 'abc');
      await t.tap(find.text('Save and sign in'));
      await t.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
        '123456',
        reason: 'the code is still good',
      );
    });

    _test('other errors show the generic message', (t) async {
      final app = TestApp(reply: _api(reset: () => errorReply(500, 'boom')));
      await _openCodeScreen(t, app);
      await _fillCode(t, '123456', 'new-secret-1');
      await t.tap(find.text('Save and sign in'));
      await t.pumpAndSettle();
      expect(find.text('Something went wrong. Try again.'), findsOneWidget);
    });

    _test('buttons are disabled while sending', (t) async {
      final answer = Completer<ResponseBody>();
      final app = TestApp(reply: _api(reset: () => answer.future));
      await _openCodeScreen(t, app);
      await t.pump(const Duration(seconds: 60)); // past the resend wait
      expect(_resend(t).onPressed, isNotNull);
      await _fillCode(t, '123456', 'new-secret-1');
      await t.tap(find.text('Save and sign in'));
      await t.pump();

      expect(_primary(t, 'Save and sign in').onPressed, isNull);
      expect(_resend(t).onPressed, isNull);
      expect(t.widget<TextField>(find.byType(TextField).at(0)).enabled, false);
      await t.tap(find.text('Save and sign in'));
      await t.pump();

      answer.complete(jsonReply(201, sessionJson()));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', _resetPath).length, 1);
      expect(find.text('Home'), findsOneWidget);
    });

    _test('Send a new code waits 60 seconds after the code was sent', (
      t,
    ) async {
      final app = TestApp(reply: _api());
      await _openCodeScreen(t, app);
      expect(_resend(t).onPressed, isNull);
      expect(find.text('Send a new code in 1:00'), findsOneWidget);

      await t.pump(const Duration(seconds: 18));
      expect(find.text('Send a new code in 0:42'), findsOneWidget);
      expect(_resend(t).onPressed, isNull);
      await t.tap(find.byType(TextButton));
      await t.pump();
      expect(app.requestsTo('POST', _codePath).length, 1);

      await t.pump(const Duration(seconds: 41));
      expect(find.text('Send a new code in 0:01'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Send a new code'), findsOneWidget);
      expect(_resend(t).onPressed, isNotNull);
    });

    _test('Send a new code posts the email again, says so and waits again', (
      t,
    ) async {
      final app = TestApp(reply: _api());
      await _openCodeScreen(t, app);
      await t.pump(const Duration(seconds: 60));
      await t.tap(find.text('Send a new code'));
      await t.pumpAndSettle();
      expect(find.text('Send a new code in 1:00'), findsOneWidget);
      expect(_resend(t).onPressed, isNull);

      final sent = app.requestsTo('POST', _codePath).toList();
      expect(sent.length, 2);
      expect(sent.last.data, {'email': 'daniel@example.sg'});
      expect(find.text('We sent a new code.'), findsOneWidget);
      expect(find.text('Enter your code'), findsOneWidget);
    });

    _test('back returns to Reset your password', (t) async {
      final app = TestApp(reply: _api());
      await _openCodeScreen(t, app);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('Reset your password'), findsOneWidget);
      expect(find.text('Enter your code'), findsNothing);
    });
  });

  group('from the Google password screen', () {
    FutureOr<ResponseBody> googleNeedsPassword(RequestOptions o) {
      if (o.path == '/api/v1/sessions/google') {
        return jsonReply(409, {
          'error': {
            'code': 'password_needed',
            'message': 'x',
            'email': 'daniel@example.sg',
          },
        });
      }
      return _api()(o);
    }

    _test('Forgot password? opens the reset with the account email', (t) async {
      final app = TestApp(reply: googleNeedsPassword);
      await app.pump(t);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(find.text('Enter your HiCoach password'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Forgot password?'), findsOne);
      expect(find.byType(FilledButton), findsOneWidget);

      await t.tap(find.text('Forgot password?'));
      await t.pumpAndSettle();
      expect(find.text('Reset your password'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'daniel@example.sg',
      );

      await t.tap(find.text('Send code'));
      await t.pumpAndSettle();
      await _fillCode(t, '123456', 'new-secret-1');
      await t.tap(find.text('Save and sign in'));
      await t.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
    });
  });

  group('routes', () {
    ResponseBody me(RequestOptions o) => jsonReply(200, {
      'user': userJson(roles: ['coach']),
    });

    _test('signed-in people are sent Home from both reset screens', (t) async {
      final app = TestApp(token: 'tok', reply: me);
      await app.pump(t);
      final router = app.container.read(routerProvider);
      router.go(Routes.signInReset);
      await t.pumpAndSettle();
      expect(router.state.uri.path, Routes.home);
      router.go(Routes.signInResetCode, extra: 'daniel@example.sg');
      await t.pumpAndSettle();
      expect(router.state.uri.path, Routes.home);
      expect(find.text('Enter your code'), findsNothing);
    });

    _test('signed out, the code screen without an email shows the reset', (
      t,
    ) async {
      final app = TestApp(reply: _api());
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.signInResetCode);
      await t.pumpAndSettle();
      expect(find.text('Reset your password'), findsOneWidget);
      expect(find.text('Enter your code'), findsNothing);
    });

    _test('signed out, the reset screen opens with an empty email', (t) async {
      final app = TestApp(reply: _api());
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.signInReset);
      await t.pumpAndSettle();
      expect(find.text('Reset your password'), findsOneWidget);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '');
    });
  });
}
