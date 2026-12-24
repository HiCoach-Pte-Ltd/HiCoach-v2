import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/page_band.dart';

const _google = '/api/v1/sessions/google';
const _apple = '/api/v1/sessions/apple';
const _ask = '/api/v1/sign_in_codes';
const _finish = '/api/v1/sign_in_codes/finish';
const _rules = {
  'sent_to': 't•••@o•••.example',
  'code_digits': 8,
  'code_lasts_minutes': 15,
};

ResponseBody _codeNeeded() => jsonReply(409, {
  'error': {
    'code': 'email_code_needed',
    'message': 'test message for email_code_needed',
    'confirmation': 'sealed-note',
  },
});

/// Google and Apple both answer that a code is needed; [ask] and [finish]
/// answer the two calls that follow.
FutureOr<ResponseBody> Function(RequestOptions) _api({
  FutureOr<ResponseBody> Function(RequestOptions)? ask,
  FutureOr<ResponseBody> Function(RequestOptions)? finish,
}) =>
    (o) => switch (o.path) {
      _google || _apple => _codeNeeded(),
      _ask => ask?.call(o) ?? jsonReply(202, _rules),
      _finish => finish?.call(o) ?? jsonReply(201, sessionJson()),
      _ => errorReply(404, 'not_found'),
    };

Future<void> _open(
  WidgetTester t,
  TestApp app, {
  String provider = 'Google',
}) async {
  await app.pump(t);
  final button = find.text('Continue with $provider');
  await t.ensureVisible(button);
  await t.tap(button);
  await t.pumpAndSettle();
}

Future<void> _type(WidgetTester t, String code) async {
  await t.enterText(find.byType(TextField), code);
  await t.pump();
}

FilledButton _signIn(WidgetTester t) =>
    t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'));

/// A widget test run as if on an iPhone, which always offers Apple.
void _onIos(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await body(t);
  });
}

void main() {
  _onIos('a Google sign-in that needs a code asks for one and opens the '
      'screen, with nobody signed in', (t) async {
    final app = TestApp(reply: _api());
    await _open(t, app);

    expect(app.requestsTo('POST', _ask).single.data, {
      'confirmation': 'sealed-note',
    });
    expect(find.text('Enter your code'), findsOneWidget);
    expect(
      find.text(
        'Your Google account is linked to a HiCoach account under another '
        'email address. HiCoach emails a code to t•••@o•••.example. Each code '
        'lasts 15 minutes.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'You do this once. After that, Google signs you in straight away. '
        "Can't open that inbox? Go back and sign in with your email and "
        'password, or write to hello@hicoach.app.',
      ),
      findsOneWidget,
    );
    // The way on for someone new, in words.
    expect(
      find.text(
        "New to HiCoach, and that address isn't yours? Go back and start "
        'with a different Google or Apple account.',
      ),
      findsOneWidget,
    );
    expect(find.text('Code from the email'), findsOneWidget);
    expect(
      find.text(
        '8 digits. The email can take a few minutes. Look in your spam folder '
        'too.',
      ),
      findsOneWidget,
    );
    expect(_signIn(t).onPressed, isNull, reason: 'no code yet');
    expect(await app.tokens.read(), isNull);
    expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
  });

  _onIos('an Apple sign-in names Apple', (t) async {
    final app = TestApp(reply: _api());
    await _open(t, app, provider: 'Apple');

    expect(
      find.textContaining('Your Apple account is linked to a HiCoach account'),
      findsOneWidget,
    );
    expect(
      find.textContaining('After that, Apple signs you in straight away.'),
      findsOneWidget,
    );
  });

  _onIos('the code signs in and opens Home', (t) async {
    final app = TestApp(reply: _api());
    await _open(t, app);
    await _type(t, '12 34-56x7890');
    await t.tap(find.text('Sign in'));
    await t.pumpAndSettle();

    // Digits only, and no more than the code has.
    expect(app.requestsTo('POST', _finish).single.data, {
      'confirmation': 'sealed-note',
      'code': '12345678',
    });
    expect(await app.tokens.read(), 'new-token');
    expect(find.text('Home'), findsOneWidget);
  });

  for (final code in ['invalid_code', 'too_many_tries']) {
    _onIos('$code shows what the API says and keeps the screen', (t) async {
      final app = TestApp(
        reply: _api(
          finish: (_) => errorReply(code == 'invalid_code' ? 422 : 429, code),
        ),
      );
      await _open(t, app);
      await _type(t, '00000000');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();

      expect(find.text('test message for $code'), findsOneWidget);
      expect(find.text('Enter your code'), findsOneWidget);
      expect(_signIn(t).onPressed, isNotNull);
      expect(await app.tokens.read(), isNull);
    });
  }

  _onIos(
    'a lost connection says so, and a refusal the app doesn\'t know is said in the server\'s words',
    (t) async {
      final answers = [
        offline,
        (RequestOptions _) => errorReply(429, 'new_code'),
      ];
      final app = TestApp(reply: _api(finish: (o) => answers.removeAt(0)(o)));
      await _open(t, app);
      await _type(t, '12345678');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Could not reach HiCoach. Check your connection and try again.',
        ),
        findsOneWidget,
      );

      await t.ensureVisible(find.text('Sign in'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(find.text('test message for new_code'), findsOneWidget);
      expect(find.text('Enter your code', skipOffstage: false), findsOneWidget);
    },
  );

  _onIos('Sign in waits while the code is sent, and a second tap sends '
      'nothing', (t) async {
    final answer = Completer<ResponseBody>();
    final app = TestApp(reply: _api(finish: (_) => answer.future));
    await _open(t, app);
    await _type(t, '12345678');
    await t.tap(find.text('Sign in'));
    await t.pump();

    final waiting = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Signing in…'),
    );
    expect(waiting.onPressed, isNull);
    expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    await t.tap(find.text('Signing in…'));
    await t.pump();

    answer.complete(jsonReply(201, sessionJson()));
    await t.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(app.requestsTo('POST', _finish), hasLength(1));
  });

  _onIos('Send a new code asks again, says so and empties the code', (t) async {
    final app = TestApp(reply: _api());
    await _open(t, app);
    await _type(t, '123');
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
    expect(find.text('Sign in'), findsOneWidget);
  });

  _onIos('a sign-in that has run out goes back to Sign in with what the '
      'API says', (t) async {
    final app = TestApp(
      reply: _api(finish: (_) => errorReply(422, 'sign_in_again')),
    );
    await _open(t, app);
    await _type(t, '12345678');
    await t.tap(find.text('Sign in'));
    await t.pumpAndSettle();

    expect(find.text('Enter your code'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('test message for sign_in_again'), findsOneWidget);
    expect(await app.tokens.read(), isNull);
  });

  _onIos('when the code can\'t be asked for, Sign in stays and says why', (
    t,
  ) async {
    final app = TestApp(
      reply: _api(ask: (_) => errorReply(429, 'too_many_tries')),
    );
    await _open(t, app);

    expect(find.text('Enter your code'), findsNothing);
    expect(find.text('test message for too_many_tries'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  _onIos('back returns to Sign in', (t) async {
    final app = TestApp(reply: _api());
    await _open(t, app);
    expectPageBand('Enter your code');
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();

    expect(find.text('Continue with Google'), findsOneWidget);
    expect(await app.tokens.read(), isNull);
  });

  _onIos('leaving the screen drops the sign-in it held: the next one uses '
      'its own', (t) async {
    var signIns = 0;
    final api = _api();
    final app = TestApp(
      reply: (o) => o.path == _google
          ? jsonReply(409, {
              'error': {
                'code': 'email_code_needed',
                'message': 'test message for email_code_needed',
                'confirmation': 'note-${++signIns}',
              },
            })
          : api(o),
    );
    await _open(t, app);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Continue with Google'));
    await t.tap(find.text('Continue with Google'));
    await t.pumpAndSettle();
    await _type(t, '12345678');
    await t.tap(find.text('Sign in'));
    await t.pumpAndSettle();

    expect(app.requestsTo('POST', _ask).map((r) => r.data), [
      {'confirmation': 'note-1'},
      {'confirmation': 'note-2'},
    ]);
    expect(app.requestsTo('POST', _finish).single.data, {
      'confirmation': 'note-2',
      'code': '12345678',
    });
  });

  _onIos('the code box asks for a number pad and the emailed code, and '
      'the screen holds at twice the text size', (t) async {
    final handle = t.ensureSemantics();
    final app = TestApp(reply: _api());
    await _open(t, app);
    // A small phone with the text at twice its size.
    await t.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();

    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.keyboardType, TextInputType.number);
    expect(field.autofillHints, [AutofillHints.oneTimeCode]);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    expect(t.takeException(), isNull);

    // With an error showing too.
    await _type(t, '1');
    await t.ensureVisible(find.text('Send a new code'));
    await t.tap(find.text('Send a new code'));
    await t.pumpAndSettle();
    await expectLater(t, meetsGuideline(textContrastGuideline));
    expect(t.takeException(), isNull);
    handle.dispose();
  });
}
