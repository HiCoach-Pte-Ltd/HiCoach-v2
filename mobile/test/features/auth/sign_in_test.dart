import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart'
    show
        AutofillHints,
        CustomPaint,
        FilledButton,
        Focus,
        Size,
        SizedBox,
        TextField,
        TextInputType;
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/social_sign_in.dart'
    show SignInNotLoaded, SocialSignIn;
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/auth/court_rally.dart';

import '../../support/fake_api.dart';
import '../../support/page_band.dart';

/// The phone's browser: what was opened, and whether it opens anything.
class _Pages implements Sharing {
  _Pages({this.opens = true});

  bool opens;

  /// The phone's own refusal, thrown.
  bool fails = false;
  final opened = <Uri>[];

  @override
  dynamic noSuchMethod(Invocation _) => throw UnimplementedError();

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    if (fails) throw PlatformException(code: 'no_browser');
    return opens;
  }
}

/// The sign-in screen on a phone, signed out, with [pages] for its browser.
Future<void> _signIn(
  WidgetTester t,
  _Pages pages, {
  Size size = const Size(390, 844),
}) async {
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await TestApp(
    reply: (_) => errorReply(401, 'unauthorized'),
    overrides: [sharingProvider.overrideWithValue(pages)],
  ).pump(t);
  // The last line: the test font is wider than the app's.
  await t.ensureVisible(find.text('privacy policy'));
  await t.pumpAndSettle();
}

Future<void> _openEmail(WidgetTester t) async {
  await t.ensureVisible(find.text('Sign in with email'));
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

/// The colour "Sign in with email" is drawn in, on Ink.
Color? _emailWords(WidgetTester t) => t
    .renderObject<RenderParagraph>(find.text('Sign in with email'))
    .text
    .style
    ?.color;

void main() {
  testWidgets('the headline keeps its words whole on a small phone with text '
      'twice the size', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _signIn(t, _Pages(), size: const Size(320, 640));
    for (final line in ['Your lessons.', 'Your business.', 'Full control.']) {
      final paragraph = t.renderObject<RenderParagraph>(find.text(line));
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: line.length),
      );
      expect(boxes.map((b) => b.top).toSet(), hasLength(1), reason: line);
      expect(t.getRect(find.text(line)).right, lessThanOrEqualTo(320 - 24));
    }
    expect(t.takeException(), isNull);
  });

  testOn(TargetPlatform.iOS, 'sign in screen matches the design copy', (
    t,
  ) async {
    final app = TestApp(reply: (_) => errorReply(401, 'unauthorized'));
    await app.pump(t);
    for (final s in [
      'Your lessons.',
      'Your business.',
      'Full control.',
      'Book more lessons, get paid for every one, and grow what you earn.',
      'Sign in or create an account',
      'New student or coach? Start with Google or Apple.',
      'Had the old HiCoach app? Sign in the same way as before.',
      'Continue with Google',
      'Continue with Apple',
      'Already use an email and password?',
      'Sign in with email',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  group('the terms and the privacy policy', () {
    // Legal text: read in order, the pieces are the sentence word for word.
    testOn(
      TargetPlatform.iOS,
      'are links in the sentence, which reads as it '
      'did',
      (t) async {
        final h = t.ensureSemantics();
        await _signIn(t, _Pages());
        const pieces = [
          'By continuing you agree to our',
          'terms',
          'and',
          'privacy policy',
          '.',
        ];
        expect([
          for (final node in t.semantics.simulatedAccessibilityTraversal())
            if (pieces.contains(node.label)) node.label,
        ], pieces);
        for (final link in ['terms', 'privacy policy']) {
          expect(
            t.getSemantics(find.bySemanticsLabel(link)),
            isSemantics(isLink: true, hasTapAction: true),
            reason: link,
          );
        }
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        h.dispose();
      },
    );

    testOn(
      TargetPlatform.iOS,
      'open on hicoach.app, by a tap or the '
      'keyboard',
      (t) async {
        final pages = _Pages();
        await _signIn(t, pages);
        await t.tap(find.text('terms'));
        await t.tap(find.text('privacy policy'));
        await t.pumpAndSettle();
        expect(pages.opened, [
          Uri.parse('https://hicoach.app/terms'),
          Uri.parse('https://hicoach.app/privacy'),
        ]);
        expect(find.textContaining("Couldn't open"), findsNothing);

        // The last two stops on the screen.
        pages.opened.clear();
        final focus = Focus.of(t.element(find.text('Sign in with email')));
        focus.requestFocus();
        for (var i = 0; i < 2; i++) {
          await t.sendKeyEvent(LogicalKeyboardKey.tab);
          await t.sendKeyEvent(LogicalKeyboardKey.enter);
          await t.pumpAndSettle();
        }
        expect(pages.opened, [
          Uri.parse('https://hicoach.app/terms'),
          Uri.parse('https://hicoach.app/privacy'),
        ]);
      },
    );

    testOn(TargetPlatform.iOS, "say so when the page can't be opened", (
      t,
    ) async {
      final pages = _Pages(opens: false);
      await _signIn(t, pages);
      await t.tap(find.text('terms'));
      await t.pumpAndSettle();
      expect(
        find.text(
          "Couldn't open the page. You can read it at hicoach.app/terms.",
        ),
        findsOneWidget,
      );
      // Said again for the other page, and gone once one opens.
      pages.fails = true;
      await t.ensureVisible(find.text('privacy policy'));
      await t.pumpAndSettle();
      await t.tap(find.text('privacy policy'));
      await t.pumpAndSettle();
      expect(
        find.text(
          "Couldn't open the page. You can read it at hicoach.app/privacy.",
        ),
        findsOneWidget,
      );
      pages
        ..fails = false
        ..opens = true;
      await t.tap(find.text('privacy policy'));
      await t.pumpAndSettle();
      expect(find.textContaining("Couldn't open"), findsNothing);
    });
  });

  testOn(
    TargetPlatform.iOS,
    'the welcome ball plays its rally, rests, and leaves the screen as it was',
    (t) async {
      final app = TestApp(
        reply: (_) => errorReply(401, 'unauthorized'),
        welcomeMotion: true,
      );
      // Opening the app waits for the screen to settle. With a ball that
      // looped for ever this never returned; now the rally ends by itself.
      await app.pump(t);
      CourtRallyPainter painter() => t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<CourtRallyPainter>()
          .single;

      expect(painter().rally.isCompleted, isTrue);
      expect(painter().rally.isAnimating, isFalse);
      expect(rallyBallAt(painter().rally.value), rallyBallAt(1));
      for (final s in [
        'Your lessons.',
        'Your business.',
        'Full control.',
        'Continue with Google',
        'Continue with Apple',
        'Sign in with email',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }

      // Going to the email form and back leaves the ball at rest.
      await _openEmail(t);
      expectPageBand('Sign in with email');
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(painter().rally.isAnimating, isFalse);
      expect(rallyBallAt(painter().rally.value), rallyBallAt(1));
    },
  );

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

      expect(
        find.text(
          "That email and password don't match. If you joined with Google or "
          'Apple, go back and sign in with that.',
        ),
        findsOneWidget,
      );
      expect(find.text('Sign in with email'), findsOneWidget); // app bar title
      expect(await app.tokens.read(), isNull);
      expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
    });

    testOn(
      TargetPlatform.iOS,
      'an account that has been switched off is told so, in the API\'s words',
      (t) async {
        final app = TestApp(
          reply: (_) => errorReply(403, 'account_switched_off'),
        );
        await app.pump(t);
        await _openEmail(t);
        await _fillEmail(t, 'mei@example.com', 'secret-pw');
        await t.tap(find.text('Sign in'));
        await t.pumpAndSettle();

        expect(
          find.text('test message for account_switched_off'),
          findsOneWidget,
        );
        expect(await app.tokens.read(), isNull);
        expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
      },
    );

    testOn(
      TargetPlatform.iOS,
      'after too many tries it says to wait, in the API\'s words',
      (t) async {
        final app = TestApp(reply: (_) => errorReply(429, 'too_many_tries'));
        await app.pump(t);
        await _openEmail(t);
        await _fillEmail(t, 'mei@example.com', 'secret-pw');
        await t.tap(find.text('Sign in'));
        await t.pumpAndSettle();

        expect(find.text('test message for too_many_tries'), findsOneWidget);
        expect(await app.tokens.read(), isNull);
      },
    );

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
        'adult': false,
      });
      expect(await app.tokens.read(), 'new-token');
      expect(find.text('Home'), findsOneWidget);
    });

    testOn(
      TargetPlatform.iOS,
      'Google or Apple for an account that has been switched off says so',
      (t) async {
        final app = TestApp(
          reply: (_) => errorReply(403, 'account_switched_off'),
        );
        await app.pump(t);
        await t.tap(find.text('Continue with Google'));
        await t.pumpAndSettle();
        expect(
          find.text('test message for account_switched_off'),
          findsOneWidget,
        );

        await t.tap(find.text('Continue with Apple'));
        await t.pumpAndSettle();
        expect(
          find.text('test message for account_switched_off'),
          findsOneWidget,
        );
        expect(await app.tokens.read(), isNull);
      },
    );

    testOn(TargetPlatform.iOS, 'Apple posts the identity token and name', (
      t,
    ) async {
      final app = TestApp(
        reply: (o) => o.path == '/api/v1/sessions/apple'
            ? jsonReply(201, sessionJson(sides: []))
            : errorReply(404, 'not_found'),
      );
      await app.pump(t);
      await t.tap(find.text('Continue with Apple'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/sessions/apple').single.data, {
        'identity_token': 'apple-identity-token',
        'name': 'Mei Tan',
        'authorization_code': 'apple-code',
        'adult': false,
      });
      // A new login is asked first, and made a coach only if they say so.
      expect(find.text('How will you use HiCoach?'), findsOneWidget);
      // Somebody from the old app who came in with another email.
      expect(find.textContaining("They aren't in this account."), findsOne);
      expect(app.requestsTo('POST', '/api/v1/coach/profile'), isEmpty);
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

  group('Google linking to an existing account', () {
    const neededMessage =
        'This email already has a HiCoach account. Enter its password once '
        'to sign in with Google from now on.';

    /// Google answers password_needed without a password, else [withPassword].
    FutureOr<ResponseBody> Function(RequestOptions) googleReply(
      FutureOr<ResponseBody> Function() withPassword,
    ) => (o) {
      if (o.path != '/api/v1/sessions/google') {
        return errorReply(404, 'not_found');
      }
      final body = o.data as Map<String, dynamic>;
      if (!body.containsKey('password')) {
        return jsonReply(409, {
          'error': {
            'code': 'password_needed',
            'message': neededMessage,
            'email': 'daniel@example.sg',
          },
        });
      }
      return withPassword();
    };

    Future<void> openPasswordScreen(WidgetTester t, TestApp app) async {
      await app.pump(t);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
    }

    Future<void> enterPassword(WidgetTester t, String password) async {
      await t.enterText(find.byType(TextField), password);
      await t.pump();
    }

    FilledButton continueButton(WidgetTester t) =>
        t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'));

    testOn(
      TargetPlatform.iOS,
      'password_needed opens the password screen with the email',
      (t) async {
        final app = TestApp(
          reply: googleReply(() => jsonReply(201, sessionJson())),
        );
        await openPasswordScreen(t, app);
        expect(find.text('Enter your HiCoach password'), findsOneWidget);
        expect(
          find.text(
            'daniel@example.sg already has a HiCoach account. Enter its '
            'password once to sign in with Google from now on.',
          ),
          findsOneWidget,
        );
        expect(find.text('Password'), findsOneWidget);
        expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
        expect(continueButton(t).onPressed, isNull, reason: 'no password yet');
        expect(await app.tokens.read(), isNull);
      },
    );

    testOn(
      TargetPlatform.iOS,
      'Continue sends the same token with the password and signs in',
      (t) async {
        final app = TestApp(
          reply: googleReply(() => jsonReply(201, sessionJson())),
        );
        await openPasswordScreen(t, app);
        await enterPassword(t, 'correct-horse');
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();

        final sent = app.requestsTo('POST', '/api/v1/sessions/google').toList();
        expect(sent.length, 2);
        expect(sent.first.data, {
          'id_token': 'google-id-token',
          'adult': false,
        });
        expect(sent.last.data, {
          'id_token': 'google-id-token',
          'password': 'correct-horse',
          'adult': false,
        });
        expect(await app.tokens.read(), 'new-token');
        expect(find.text('Home'), findsOneWidget);
      },
    );

    testOn(
      TargetPlatform.iOS,
      'a wrong password shows the email sign-in message and stays',
      (t) async {
        final app = TestApp(
          reply: googleReply(() => errorReply(401, 'invalid_login')),
        );
        await openPasswordScreen(t, app);
        await enterPassword(t, 'nope');
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();

        expect(
          find.text("That email and password don't match."),
          findsOneWidget,
        );
        expect(find.text('Enter your HiCoach password'), findsOneWidget);
        expect(continueButton(t).onPressed, isNotNull);
        expect(await app.tokens.read(), isNull);
        expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
      },
    );

    testOn(
      TargetPlatform.iOS,
      'after too many passwords it says to wait, in the API\'s words',
      (t) async {
        final app = TestApp(
          reply: googleReply(() => errorReply(429, 'too_many_tries')),
        );
        await openPasswordScreen(t, app);
        await enterPassword(t, 'nope');
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();

        expect(find.text('test message for too_many_tries'), findsOneWidget);
        expect(await app.tokens.read(), isNull);
      },
    );

    testOn(
      TargetPlatform.iOS,
      'the right password for an account that has been switched off says so',
      (t) async {
        final app = TestApp(
          reply: googleReply(() => errorReply(403, 'account_switched_off')),
        );
        await openPasswordScreen(t, app);
        await enterPassword(t, 'pw');
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();
        expect(
          find.text('test message for account_switched_off'),
          findsOneWidget,
        );
        expect(await app.tokens.read(), isNull);
      },
    );

    testOn(
      TargetPlatform.iOS,
      "a refusal the app doesn't know is said in the server's words",
      (t) async {
        final app = TestApp(
          reply: googleReply(() => errorReply(429, 'new_code')),
        );
        await openPasswordScreen(t, app);
        await enterPassword(t, 'pw');
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();
        expect(find.text('test message for new_code'), findsOneWidget);
      },
    );

    testOn(
      TargetPlatform.iOS,
      'an expired Google token goes back to Sign in with the Google message',
      (t) async {
        final app = TestApp(
          reply: googleReply(() => errorReply(401, 'invalid_token')),
        );
        await openPasswordScreen(t, app);
        await enterPassword(t, 'correct-horse');
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();

        expect(find.text('Enter your HiCoach password'), findsNothing);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(
          find.text("Google sign-in didn't work. Try again."),
          findsOneWidget,
        );
        expect(await app.tokens.read(), isNull);
      },
    );

    testOn(
      TargetPlatform.iOS,
      'the email button can be read while Google signs in',
      (t) async {
        final app = TestApp(
          reply: googleReply(() => jsonReply(201, sessionJson())),
        );
        await app.pump(t);
        await t.pumpAndSettle();
        expect(_emailWords(t), HiCoachColors.brand.emerald400);
        final answer = Completer<void>();
        app.adapter.hold = answer.future;
        await t.tap(find.text('Continue with Google'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(_emailWords(t), HiCoachColors.brand.greyOnDark);
        answer.complete();
        await t.pumpAndSettle();
      },
    );

    testOn(TargetPlatform.iOS, 'Continue is disabled while sending', (t) async {
      final answer = Completer<ResponseBody>();
      final app = TestApp(reply: googleReply(() => answer.future));
      await openPasswordScreen(t, app);
      await enterPassword(t, 'correct-horse');
      await t.tap(find.text('Continue'));
      await t.pump();

      expect(continueButton(t).onPressed, isNull);
      expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      await t.tap(find.text('Continue'));
      await t.pump();

      answer.complete(jsonReply(201, sessionJson()));
      await t.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      // The first Google try, then one send with the password: the tap while
      // sending sent nothing.
      expect(app.requestsTo('POST', '/api/v1/sessions/google').length, 2);
    });

    testOn(
      TargetPlatform.iOS,
      "who doesn't know the password can set one "
      'with a code to that email',
      (t) async {
        final app = TestApp(
          reply: googleReply(() => jsonReply(201, sessionJson())),
        );
        await openPasswordScreen(t, app);
        await t.tap(find.text('Forgot password?'));
        await t.pumpAndSettle();
        expect(find.text('Email me a code'), findsOneWidget);
        expect(find.text('daniel@example.sg'), findsOneWidget);
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        expect(find.text('Enter your HiCoach password'), findsOneWidget);
      },
    );

    testOn(TargetPlatform.iOS, 'back returns to Sign in', (t) async {
      final app = TestApp(
        reply: googleReply(() => jsonReply(201, sessionJson())),
      );
      await openPasswordScreen(t, app);
      expectPageBand('Enter your HiCoach password');
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Enter your HiCoach password'), findsNothing);
    });

    testOn(
      TargetPlatform.iOS,
      'sign_in_another_way shows the API message on Sign in',
      (t) async {
        const message =
            'This email already has a HiCoach account. Sign in the way you '
            'did before.';
        final app = TestApp(
          reply: (_) => jsonReply(409, {
            'error': {'code': 'sign_in_another_way', 'message': message},
          }),
        );
        await app.pump(t);
        await t.tap(find.text('Continue with Google'));
        await t.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        expect(find.text('Enter your HiCoach password'), findsNothing);
        expect(await app.tokens.read(), isNull);
      },
    );
  });

  group('in the browser', () {
    const google = "Google's button";
    const apple = 'Continue with Apple';

    Future<TestApp> open(
      WidgetTester t, {
      SocialSignIn? social,
      ResponseBody Function(RequestOptions)? reply,
    }) async {
      final app = TestApp(
        reply:
            reply ??
            (o) => o.path.startsWith('/api/v1/sessions/')
                ? jsonReply(200, sessionJson())
                : errorReply(404, 'not_found'),
        web: true,
        social: social ?? FakeSocialSignIn(),
      );
      await app.pump(t);
      return app;
    }

    Future<void> press(WidgetTester t, String label) async {
      await t.ensureVisible(find.text(label));
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }

    for (final (g, a, start, joined) in [
      (true, true, 'Google or Apple', null),
      (true, false, 'Google', 'Apple'),
      (false, true, 'Apple', 'Google'),
      (false, false, null, 'Google or Apple'),
    ]) {
      testWidgets('Google set: $g, Apple set: $a', (t) async {
        await open(
          t,
          social: FakeSocialSignIn(googleConfigured: g, appleConfigured: a),
        );
        expect(find.text(google), g ? findsOneWidget : findsNothing);
        expect(find.text(apple), a ? findsOneWidget : findsNothing);
        expect(
          find.textContaining('New student or coach?'),
          start == null ? findsNothing : findsOneWidget,
        );
        if (start != null) {
          expect(
            find.text('New student or coach? Start with $start.'),
            findsOneWidget,
          );
        }
        expect(
          find.textContaining('hello@hicoach.app'),
          joined == null ? findsNothing : findsOneWidget,
        );
        if (joined != null) {
          expect(
            find.text(
              'Joined with $joined? Write to hello@hicoach.app to sign in here.',
            ),
            findsOneWidget,
          );
        }
        expect(find.textContaining('coming to the browser'), findsNothing);
        expect(find.textContaining('Had the old HiCoach app?'), findsNothing);
        await press(t, 'Sign in with email');
        expect(find.text('Password'), findsOneWidget, reason: 'email screen');
      });
    }

    testWidgets("Google's answer goes to the phone app's address", (t) async {
      final app = await open(t);
      await press(t, google);
      final sent = app.requestsTo('POST', '/api/v1/sessions/google').single;
      expect(sent.data, {'id_token': 'google-id-token', 'adult': false});
      expect(await app.tokens.read(), 'new-token');
    });

    testWidgets("Apple's answer goes to the phone app's address", (t) async {
      final app = await open(t);
      await press(t, apple);
      final sent = app.requestsTo('POST', '/api/v1/sessions/apple').single;
      expect(sent.data, {
        'identity_token': 'apple-identity-token',
        'name': 'Mei Tan',
        'authorization_code': 'apple-code',
        'adult': false,
      });
      expect(await app.tokens.read(), 'new-token');
    });

    testWidgets("an answer that isn't this page's is not sent", (t) async {
      final app = await open(t, social: FakeSocialSignIn(googleToken: null));
      await press(t, google);
      expect(
        find.text("Google sign-in didn't work. Try again."),
        findsOneWidget,
      );
      expect(app.requestsTo('POST', '/api/v1/sessions/google'), isEmpty);
    });

    testWidgets('a second answer while the first is checked is dropped', (
      t,
    ) async {
      final app = await open(t);
      final answer = Completer<void>();
      app.adapter.hold = answer.future;
      await t.ensureVisible(find.text(google));
      await t.tap(find.text(google));
      await t.pump();
      await t.tap(find.text(google));
      await t.pump();
      answer.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '/api/v1/sessions/google'), hasLength(1));
    });

    testWidgets('the email button can be read while Google is checked', (
      t,
    ) async {
      final app = await open(t);
      expect(_emailWords(t), HiCoachColors.brand.emerald400);
      final answer = Completer<void>();
      app.adapter.hold = answer.future;
      await t.ensureVisible(find.text(google));
      await t.tap(find.text(google));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(_emailWords(t), HiCoachColors.brand.greyOnDark);
      answer.complete();
      await t.pumpAndSettle();
    });

    testWidgets('an email with a password asks for it once', (t) async {
      final app = await open(
        t,
        reply: (o) => (o.data as Map?)?['password'] == null
            ? jsonReply(409, {
                'error': {
                  'code': 'password_needed',
                  'message': 'Enter its password once.',
                  'email': 'mei@example.sg',
                },
              })
            : jsonReply(200, sessionJson()),
      );
      await press(t, google);
      expect(find.text('Enter your HiCoach password'), findsOneWidget);
      expect(await app.tokens.read(), isNull);
    });

    testWidgets('a switched-off coach reads the usual words', (t) async {
      const words = 'Your HiCoach account is switched off.';
      for (final button in [google, apple]) {
        final app = await open(
          t,
          reply: (_) => jsonReply(403, {
            'error': {'code': 'account_switched_off', 'message': words},
          }),
        );
        await press(t, button);
        expect(find.text(words), findsOneWidget);
        expect(await app.tokens.read(), isNull);
        await t.pumpWidget(const SizedBox());
      }
    });

    for (final (blocked, words) in [
      (
        false,
        "Apple's sign-in is still loading. Try again in a moment. If it stays like this, turn off your ad blocker for this page.",
      ),
      (true, SignInNotLoaded.sentence('Apple')),
    ]) {
      testWidgets("Apple's script isn't there, blocked: $blocked", (t) async {
        await open(
          t,
          social: FakeSocialSignIn(
            appleFails: SignInNotLoaded(blocked: blocked),
          ),
        );
        await press(t, apple);
        expect(find.text(words), findsOneWidget);
      });
    }

    testWidgets('320 px at twice the text size: nothing is cut', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await open(t, social: FakeSocialSignIn(appleConfigured: false));
      expect(t.takeException(), isNull);
    });
  });
}
