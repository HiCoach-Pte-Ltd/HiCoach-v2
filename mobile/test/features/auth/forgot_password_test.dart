import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/page_band.dart';

const _ask = '/api/v1/password_resets';
const _finish = '/api/v1/password_resets/finish';
const _rules = {
  'code_digits': 8,
  'code_lasts_minutes': 15,
  'password_min_length': 8,
};

/// The API when all goes well: a code is "sent", and any code signs in.
ResponseBody _ok(RequestOptions o) => switch (o.path) {
  _ask => jsonReply(202, _rules),
  _finish => jsonReply(201, sessionJson()),
  _ => errorReply(404, 'not_found'),
};

/// Sign in, "Sign in with email", "Forgot password?" with [email] typed.
Future<void> _open(WidgetTester t, {String email = ''}) async {
  await t.ensureVisible(find.text('Sign in with email'));
  await t.tap(find.text('Sign in with email'));
  await t.pumpAndSettle();
  await t.enterText(find.byType(TextField).first, email);
  await t.tap(find.text('Forgot password?'));
  await t.pumpAndSettle();
}

Future<void> _askForCode(WidgetTester t) async {
  // With large text the button is further down the page.
  await t.ensureVisible(find.text('Email me a code', skipOffstage: false));
  await t.pumpAndSettle();
  await t.tap(find.text('Email me a code'));
  await t.pumpAndSettle();
}

Future<void> _fill(WidgetTester t, String code, String password) async {
  await t.enterText(find.byType(TextField).at(0), code);
  await t.enterText(find.byType(TextField).at(1), password);
  await t.pump();
}

void main() {
  testWidgets('who signed up with Google or Apple is sent on: back, and from '
      'a browser to the phone app for what it has not', (t) async {
    const phone = 'sign in on the HiCoach app on your phone.';
    for (final (web, google, apple, way) in [
      (false, false, false, 'Go back and continue with Google or Apple.'),
      (true, true, true, 'Go back and continue with Google or Apple.'),
      (
        true,
        true,
        false,
        'Go back and continue with Google. With Apple, $phone',
      ),
      (
        true,
        false,
        true,
        'Go back and continue with Apple. With Google, $phone',
      ),
      (true, false, false, 'Sign in on the HiCoach app on your phone.'),
    ]) {
      await t.pumpWidget(const SizedBox());
      await TestApp(
        reply: _ok,
        web: web,
        social: FakeSocialSignIn(
          googleConfigured: google,
          appleConfigured: apple,
        ),
      ).pump(t);
      await _open(t, email: 'mei@example.com');
      await _askForCode(t);
      expect(
        find.text(
          'Signed up with Google or Apple? There is no password to set. $way',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          "Closed your account? No code is sent, because it can't be opened "
          'again.',
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('the email typed at sign-in is carried over and asked about', (
    t,
  ) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    await _open(t, email: ' Mei@Example.com ');

    expect(find.text('Forgot password'), findsOneWidget);
    expect(find.text('Mei@Example.com'), findsOneWidget);
    await _askForCode(t);

    expect(app.requestsTo('POST', _ask).single.data, {
      'email': 'Mei@Example.com',
    });
    expect(find.text('Set a new password'), findsOneWidget);
    expect(
      find.text(
        'If Mei@Example.com has a HiCoach password, HiCoach emails a code to '
        'it. Each code lasts 15 minutes.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        '8 digits. The email can take a few minutes. Look in your spam folder '
        'too.',
      ),
      findsOneWidget,
    );
    expect(find.text('8 characters or more.'), findsOneWidget);
    // Said for every email alike: a typo, or an account that didn't move.
    expect(find.textContaining('write to hello@hicoach.app.'), findsOneWidget);
  });

  testWidgets('opened by its own address, Back goes to the email sign-in and '
      'then to Sign in', (t) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    final router = app.container.read(routerProvider);
    router.go(Routes.signInForgot);
    await t.pumpAndSettle();
    expectPageBand('Forgot password');
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(router.state.uri.toString(), Routes.signInEmail);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(router.state.uri.toString(), Routes.signIn);
  });

  testWidgets('what is not a full email is said at once, and no code is '
      'waited for', (t) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    await _open(t);
    for (final typed in [
      'mei',
      '@example.com',
      'mei@',
      'mei tan@example.com',
    ]) {
      await t.enterText(find.byType(TextField), typed);
      await t.pump();
      await _askForCode(t);
      expect(
        find.text('Enter a full email, like name@example.com.'),
        findsOneWidget,
        reason: typed,
      );
    }
    expect(app.adapter.requests, isEmpty);

    await t.enterText(find.byType(TextField), 'mei@example.com');
    await t.pump();
    await _askForCode(t);
    expect(find.text('Set a new password'), findsOneWidget);
  });

  testWidgets('nothing is sent without an email, and the button waits while '
      'the code is asked for', (t) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    await _open(t);
    await t.tap(find.text('Email me a code'));
    await t.pump();
    expect(app.adapter.requests, isEmpty);

    await t.enterText(find.byType(TextField), 'mei@example.com');
    await t.pump();
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(find.text('Email me a code'));
    await t.pump();
    final button = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Sending…'),
    );
    expect(button.onPressed, isNull);

    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('Set a new password'), findsOneWidget);
  });

  testWidgets('asking too often shows what the API says and stays', (t) async {
    final app = TestApp(reply: (_) => errorReply(429, 'too_many_tries'));
    await app.pump(t);
    await _open(t, email: 'mei@example.com');
    await _askForCode(t);

    expect(find.text('test message for too_many_tries'), findsOneWidget);
    expect(find.text('Forgot password'), findsOneWidget);
    expect(find.text('Email me a code'), findsOneWidget);
  });

  testWidgets('a lost connection says so and keeps the form', (t) async {
    final app = TestApp(reply: offline);
    await app.pump(t);
    await _open(t, email: 'mei@example.com');
    await _askForCode(t);

    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Email me a code'), findsOneWidget);
  });

  testWidgets('the code and a new password sign in and open Home', (t) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    await _open(t, email: 'mei@example.com');
    await _askForCode(t);
    await _fill(t, '12345678', 'new-secret-pw');
    await t.tap(find.text('Set password and sign in'));
    await t.pumpAndSettle();

    expect(app.requestsTo('POST', _finish).single.data, {
      'email': 'mei@example.com',
      'code': '12345678',
      'password': 'new-secret-pw',
    });
    expect(await app.tokens.read(), 'new-token');
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('the code box takes digits only, and no more than the code has', (
    t,
  ) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    await _open(t, email: 'mei@example.com');
    await _askForCode(t);
    await _fill(t, '12 34-56x7890', 'new-secret-pw');
    await t.tap(find.text('Set password and sign in'));
    await t.pumpAndSettle();

    expect(app.requestsTo('POST', _finish).single.data['code'], '12345678');
  });

  for (final (code, status) in [
    ('invalid_code', 422),
    ('invalid_password', 422),
    ('too_many_tries', 429),
    ('account_switched_off', 403),
  ]) {
    testWidgets('$code shows what the API says and keeps the form', (t) async {
      final app = TestApp(
        reply: (o) =>
            o.path == _ask ? jsonReply(202, _rules) : errorReply(status, code),
      );
      await app.pump(t);
      await _open(t, email: 'mei@example.com');
      await _askForCode(t);
      await _fill(t, '00000000', 'new-secret-pw');
      await t.tap(find.text('Set password and sign in'));
      await t.pumpAndSettle();

      expect(find.text('test message for $code'), findsOneWidget);
      expect(find.text('Set a new password'), findsOneWidget);
      expect(await app.tokens.read(), isNull);
      expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
    });
  }

  testWidgets('Send a new code asks again, says so and empties the code', (
    t,
  ) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    await _open(t, email: 'mei@example.com');
    await _askForCode(t);
    await _fill(t, '123', '');
    await t.ensureVisible(find.text('Send a new code'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send a new code'));
    await t.pumpAndSettle();

    expect(app.requestsTo('POST', _ask), hasLength(2));
    expect(
      find.text('Asked for a new code. It replaces the one before.'),
      findsOneWidget,
    );
    expect(find.text('123'), findsNothing);
  });

  testWidgets('back from the code goes to the email, then to sign-in', (
    t,
  ) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    await _open(t, email: 'mei@example.com');
    await _askForCode(t);

    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Email me a code'), findsOneWidget);
    expect(find.text('mei@example.com'), findsOneWidget);

    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Sign in with email'), findsOneWidget);
  });

  testWidgets('who left the screen comes back to the box for the code, with no '
      'second code asked for', (t) async {
    final app = TestApp(reply: _ok);
    await app.pump(t);
    final router = app.container.read(routerProvider);
    await _open(t, email: 'mei@example.com');
    expect(find.text('I have a code already'), findsNothing);
    await _askForCode(t);
    // The whole screen, as the phone's own back does.
    router.go(Routes.signIn);
    await t.pumpAndSettle();
    await _open(t, email: 'mei@');

    await t.tap(find.text('I have a code already'));
    await t.pumpAndSettle();
    expect(find.text('Set a new password'), findsOneWidget);
    await _fill(t, '12345678', 'new-secret-pw');
    await t.tap(find.text('Set password and sign in'));
    await t.pumpAndSettle();

    expect(app.requestsTo('POST', _ask), hasLength(1));
    expect(
      app.requestsTo('POST', _finish).single.data['email'],
      'mei@example.com',
    );
    final session = app.container.read(sessionControllerProvider.notifier);
    expect(session.passwordCodeAsked, isNull);
  });

  testWidgets('the fields ask for a number pad, the emailed code and a new '
      'password, and the screen holds at twice the text size', (t) async {
    final handle = t.ensureSemantics();
    final app = TestApp(reply: _ok);
    await app.pump(t);
    await _open(t, email: 'mei@example.com');
    // A small phone with the text at twice its size, from here on.
    await t.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await _askForCode(t);

    final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields[0].keyboardType, TextInputType.number);
    expect(fields[0].autofillHints, [AutofillHints.oneTimeCode]);
    expect(fields[1].obscureText, isTrue);
    expect(fields[1].autofillHints, [AutofillHints.newPassword]);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    expect(t.takeException(), isNull);
    handle.dispose();
  });
}
