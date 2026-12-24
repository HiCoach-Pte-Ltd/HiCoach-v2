import 'dart:async';
import 'dart:convert';

import 'package:airwallex_payment_flutter/types/environment.dart';
import 'package:airwallex_payment_flutter/types/merchant_trigger_reason.dart';
import 'package:airwallex_payment_flutter/types/next_triggered_by.dart';
import 'package:airwallex_payment_flutter/types/payment_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart'
    show JSONMethodCodec, MethodCall, MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/card_form.dart';
import 'package:hi_coach/features/student_side/card_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';

// "Your card" and "Approve your payment" in the app (piece A5), on the API's
// example answers (docs/api/examples/student_card*.json and
// student_payment*.json). Airwallex's card screen is a fake: the tests see
// what it was given and decide how it ends. The app says only the API's
// words and works out no amount.

const _card = '/api/v1/student/card';
const _lessonId = '00000000-0000-4000-8000-000000000310';
const _approval = '/api/v1/student/payments/lessons/$_lessonId';
const _lessonPath = '/api/v1/student/lessons/$_lessonId';
const _payNow = 'Pay S\$80 now';
const _approveLine = 'Approve it with your bank';
const _paid = 'Paid. Thank you.';
const _held =
    'Payment for Sun 27 Dec, 9:00 am approved. S\$80 is held on your card, '
    'not taken.';
const _browserLine =
    "The app can't open the card form in a browser. Add or change your card "
    'on hicoach.app.';
const _approvalBrowserLine =
    "The app can't open your bank's approval in a browser. Approve this "
    'payment on hicoach.app.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// Lisa's card with S$80 owed for a lesson the bank wanted to approve.
Map<String, dynamic> get _owed => _example('card');

/// Lisa's card, nothing owed.
Map<String, dynamic> get _saved => {
  ..._owed,
  'owed': null,
  'last_failed': null,
  'shown_cents': 0,
  'add_button': 'Use a different card',
};

/// No card yet, nothing owed.
Map<String, dynamic> get _none => {
  ..._saved,
  'card': null,
  'none_line':
      'Lessons are paid by card. Add yours once and it is used for every '
      'lesson you book.',
  'add_button': 'Add a card',
};

/// What is owed after a declined card: no bank to ask.
Map<String, dynamic> get _declined => {
  ..._owed,
  'owed': {
    ...(_owed['owed'] as Map<String, dynamic>),
    'lines': [
      {
        'line':
            "S\$80 for your lesson on Thu 10 Dec, 10:00 am isn't paid: your "
            'card was declined.',
        'approve': null,
      },
    ],
  },
};

ResponseBody _refusal(int status, String code, String message) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message},
    });

/// Airwallex's card screen, faked: it records each session it is opened
/// with and ends as [end], or throws [error]. While [hold] is set it stays
/// open.
class FakeCardForm implements CardForm {
  FakeCardForm({this.end = CardFormEnd.finished, this.error});

  CardFormEnd end;
  Object? error;
  Completer<void>? hold;
  final sessions = <CardSession>[];

  @override
  Future<CardFormEnd> open(CardSession session) async {
    sessions.add(session);
    await hold?.future;
    if (error case final e?) throw e;
    return end;
  }
}

/// Apple Pay's or Google Pay's sheet, faked as [FakeCardForm] is.
class FakeWalletForm extends FakeCardForm implements WalletForm {
  FakeWalletForm(this.kind, {super.end, super.error});

  @override
  final String kind;
  final wallets = <Wallet>[];

  @override
  Future<CardFormEnd> open(CardSession session, [Wallet? wallet]) {
    wallets.add(wallet!);
    return super.open(session);
  }
}

/// No card yet, with both wallets switched on at the server.
Map<String, dynamic> get _wallets => _example('card_wallets');

/// Records what the app asked to open.
class _FakeSharing implements Sharing {
  @override
  dynamic noSuchMethod(Invocation _) => throw UnimplementedError();

  final opened = <Uri>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

/// Lisa's phone, signed in, with "Your card" reading [card] until a POST
/// answers otherwise. [reply] answers first; the examples the rest. The
/// card screen is [form] on a phone; the browser build ([web]) has none.
TestApp _app({
  FutureOr<ResponseBody>? Function(RequestOptions)? reply,
  Map<String, dynamic>? card,
  CardForm? form,
  WalletForm? wallet,
  bool web = false,
  Sharing? sharing,
  Map<String, dynamic>? lesson,
}) {
  var current = card ?? _owed;
  return TestApp(
    token: 'tok',
    web: web,
    overrides: [
      if (!web) cardFormProvider.overrideWithValue(form ?? FakeCardForm()),
      if (wallet != null) walletFormProvider.overrideWithValue(wallet),
      if (sharing != null) sharingProvider.overrideWithValue(sharing),
    ],
    reply: (o) {
      final first = reply?.call(o);
      if (first != null) return first;
      return switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
        ('GET', '/api/v1/student/lessons') => jsonReply(
          200,
          _example('lessons'),
        ),
        ('GET', '/api/v1/student/account') => jsonReply(
          200,
          _example('account'),
        ),
        ('GET', _lessonPath) => jsonReply(200, lesson ?? _example('lesson')),
        ('GET', _card) => jsonReply(200, current),
        ('POST', '$_card/setup') => jsonReply(200, _example('card_setup')),
        ('POST', _card) => () {
          current = _saved;
          return jsonReply(200, current);
        }(),
        ('POST', '$_card/pay') => () {
          current = _saved;
          return jsonReply(200, {
            'notice': _paid,
            'approve': null,
            'screen': current,
          });
        }(),
        ('GET', _approval) => jsonReply(200, _example('payment')),
        ('POST', '$_approval/setup') => jsonReply(
          200,
          _example('payment_setup'),
        ),
        ('POST', _approval) => () {
          current = _saved;
          return jsonReply(200, {'done': true, 'notice': _held});
        }(),
        _ => errorReply(404, 'not_found'),
      };
    },
  );
}

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  Size size = const Size(390, 1800),
}) => testWidgets(name, (t) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

String _path(TestApp app) => app.container.read(routerProvider).state.uri.path;

/// "Your card" over Account, as when its row is tapped.
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).go(Routes.studentAccount);
  await t.pumpAndSettle();
  await _tap(t, find.text('Your card'));
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Finder _spinnerIn(Finder button) => find.descendant(
  of: button,
  matching: find.byType(CircularProgressIndicator),
);

/// Pumps frames until [f] shows: a spinner never settles.
Future<void> _pumpUntil(WidgetTester t, Finder f) async {
  for (var i = 0; i < 50 && f.evaluate().isEmpty; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

Finder _outlined(String label) => find.widgetWithText(OutlinedButton, label);

int _count(TestApp app, String method, String path) =>
    app.requestsTo(method, path).length;

void main() {
  group('the Account row', () {
    testPhone('says the saved card and opens Your card', (t) async {
      final app = _app();
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentAccount);
      await t.pumpAndSettle();
      expect(find.text('Visa ending 4242'), findsOneWidget);
      await _tap(t, find.text('Your card'));
      expect(_path(app), Routes.studentCard);
      expect(find.text('S\$80 to pay'), findsOneWidget);

      // Back on Account, the row is read again.
      final before = _count(app, 'GET', '/api/v1/student/account');
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentAccount);
      expect(_count(app, 'GET', '/api/v1/student/account'), before + 1);
    });

    testPhone('is left out while payments are off', (t) async {
      final app = _app(
        reply: (o) => o.path == '/api/v1/student/account'
            ? jsonReply(200, {..._example('account'), 'card': null})
            : null,
      );
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentAccount);
      await t.pumpAndSettle();
      expect(find.text('Your children'), findsOneWidget);
      expect(find.text('Your card'), findsNothing);
    });
  });

  group('Your card', () {
    testPhone('with none saved: the line, Add a card and the facts', (t) async {
      await _open(t, _app(card: _none));
      expect(find.text(_none['none_line'] as String), findsOneWidget);
      expect(_filled('Add a card'), findsOneWidget);
      expect(find.text(_none['facts_line'] as String), findsOneWidget);
      expect(find.text(_payNow), findsNothing);
      expect(find.text(_browserLine), findsNothing);
    });

    testPhone('saved: the card, its expiry and Use a different card', (
      t,
    ) async {
      await _open(t, _app(card: _saved));
      expect(find.text('Visa ending 4242'), findsOneWidget);
      expect(find.text('Expires 12/30'), findsOneWidget);
      expect(_outlined('Use a different card'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testPhone("the last payment that didn't go through: what for, why, and "
        'the way to it', (t) async {
      final failed = _owed['last_failed'] as Map<String, dynamic>;
      final app = _app(card: {..._saved, 'last_failed': failed});
      await _open(t, app);
      expect(find.text(failed['title'] as String), findsOneWidget);
      expect(find.text(failed['line'] as String), findsOneWidget);
      expect(t.takeException(), isNull);
      await _tap(t, find.text('See the lesson'));
      expect(
        app.container.read(routerProvider).state.uri.path,
        failed['address'],
      );
    });

    testPhone('a server that says nothing of a failed payment', (t) async {
      await _open(t, _app(card: {..._saved}..remove('last_failed')));
      expect(find.text('Visa ending 4242'), findsOneWidget);
      expect(find.textContaining("didn't go through"), findsNothing);
    });

    testPhone('an expired card says so', (t) async {
      const expired =
          'This card has expired. Add a new one to keep booking lessons.';
      await _open(
        t,
        _app(
          card: {
            ..._saved,
            'card': {
              ...(_saved['card'] as Map<String, dynamic>),
              'expired': true,
              'expired_line': expired,
            },
          },
        ),
      );
      expect(find.text(expired), findsOneWidget);
    });

    testPhone('an expired card with money owed and no Pay now: replacing '
        'the card is the one Emerald button', (t) async {
      await _open(
        t,
        _app(
          card: {
            ..._owed,
            'card': {
              ...(_owed['card'] as Map<String, dynamic>),
              'expired': true,
              'expired_line':
                  'This card has expired. Add a new one to keep booking '
                  'lessons.',
            },
            'owed': {
              ...(_owed['owed'] as Map<String, dynamic>),
              'pay_button': null,
            },
          },
        ),
      );
      expect(find.text(_payNow), findsNothing);
      expect(_filled('Use a different card'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
    });

    // Another lesson comes to be owed while the screen is open: S$160 now.
    group('the amount changes before the button is pressed:', () {
      const changed =
          'The amount to pay changed. Check the new amount and try again.';

      /// [first] is what the screen says until [path] was refused once.
      TestApp grown(Map<String, dynamic> first, String path) {
        var asked = 0;
        final now = {
          ..._owed,
          'shown_cents': 16000,
          'owed': {
            ...(_owed['owed'] as Map<String, dynamic>),
            'title': 'S\$160 to pay',
            'pay_button': 'Pay S\$160 now',
          },
        };
        return _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _card) => jsonReply(200, asked == 0 ? first : now),
            ('POST', final p) when p == path => () {
              asked++;
              return (o.data as Map)['shown_cents'] == 16000
                  ? null
                  : _refusal(409, 'amount_changed', changed);
            }(),
            _ => null,
          },
        );
      }

      testPhone('Pay now takes nothing, and the new amount shows with why', (
        t,
      ) async {
        final app = await _open(t, grown(_owed, '$_card/pay'));
        await _tap(t, _filled(_payNow));
        expect(app.requestsTo('POST', '$_card/pay').single.data, {
          'shown_cents': 8000,
        });
        expect(find.text(changed), findsOneWidget);
        expect(find.text('S\$160 to pay'), findsOneWidget);
        expect(find.text(_paid), findsNothing);
        await _tap(t, _filled('Pay S\$160 now'));
        expect(app.requestsTo('POST', '$_card/pay').last.data, {
          'shown_cents': 16000,
        });
        expect(find.text(_paid), findsOneWidget);
      });

      testPhone('a card added while nothing was owed pays nothing: it is '
          'shown, with what is owed now', (t) async {
        final app = await _open(t, grown(_none, _card));
        await _tap(t, _filled('Add a card'));
        expect(
          app.requestsTo('POST', _card).single.data,
          containsPair('shown_cents', 0),
        );
        expect(find.text(changed), findsOneWidget);
        expect(find.text('Visa ending 4242'), findsOneWidget);
        expect(_filled('Pay S\$160 now'), findsOneWidget);
      });
    });

    testPhone('owed: the amount, each line, the hint and Pay now', (t) async {
      await _open(t, _app());
      final owed = _owed['owed'] as Map<String, dynamic>;
      expect(find.text('S\$80 to pay'), findsOneWidget);
      expect(
        find.text((owed['lines'] as List).first['line'] as String),
        findsOneWidget,
      );
      expect(find.text(owed['hint'] as String), findsOneWidget);
      expect(_filled(_payNow), findsOneWidget);
      expect(_outlined(_approveLine), findsOneWidget);
      // Pay now is the one Emerald button.
      expect(find.byType(FilledButton), findsOneWidget);
    });

    testPhone('owed without a card that can be tried: no Pay now', (t) async {
      await _open(
        t,
        _app(
          card: {
            ..._none,
            'owed': {
              ...(_owed['owed'] as Map<String, dynamic>),
              'pay_button': null,
            },
          },
        ),
      );
      expect(find.text('S\$80 to pay'), findsOneWidget);
      expect(find.text(_payNow), findsNothing);
    });

    testPhone('owed to HiCoach: Message HiCoach opens its WhatsApp chat', (
      t,
    ) async {
      const chat = 'https://wa.me/6597375966';
      final sharing = _FakeSharing();
      await _open(
        t,
        _app(
          sharing: sharing,
          card: {
            ..._owed,
            'owed': {
              ...(_owed['owed'] as Map<String, dynamic>),
              'pay_button': null,
              'help': {'label': 'Message HiCoach', 'url': chat},
            },
          },
        ),
      );
      await t.tap(_outlined('Message HiCoach'));
      await t.pumpAndSettle();
      expect(sharing.opened, [Uri.parse(chat)]);
    });

    testPhone('while payments are off: the server says so, nothing else', (
      t,
    ) async {
      await _open(
        t,
        _app(
          card: {
            'payments_on': false,
            'title': 'Your card',
            'off_line': "Cards can't be added here yet.",
            for (final key in _owed.keys)
              if (!const {'payments_on', 'title', 'off_line'}.contains(key))
                key: null,
          },
        ),
      );
      expect(find.text("Cards can't be added here yet."), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
    });

    testPhone('failed to load: says so, with Try again', (t) async {
      var fail = true;
      final app = _app(
        reply: (o) =>
            o.path == _card && fail ? errorReply(500, 'server_error') : null,
      );
      await _open(t, app);
      expect(find.text("Couldn't load your card."), findsOneWidget);
      fail = false;
      await _tap(t, find.text('Try again'));
      expect(find.text('S\$80 to pay'), findsOneWidget);
    });
  });

  group('Pay now', () {
    testPhone('pays once, even tapped twice, and says the server\'s notice', (
      t,
    ) async {
      final app = _app(card: _declined);
      await _open(t, app);
      final wait = Completer<void>();
      app.adapter.hold = wait.future;
      await t.ensureVisible(_filled(_payNow));
      await t.tap(_filled(_payNow));
      await t.pump();
      // Paying: the button shows it is busy and is off.
      expect(
        find.descendant(
          of: _filled(_payNow),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(t.widget<FilledButton>(_filled(_payNow)).onPressed, isNull);
      await t.tap(_filled(_payNow), warnIfMissed: false);
      await t.pump();
      app.adapter.hold = null;
      wait.complete();
      await t.pumpAndSettle();

      expect(_count(app, 'POST', '$_card/pay'), 1);
      expect(find.text(_paid), findsOneWidget);
      expect(find.text('S\$80 to pay'), findsNothing);
    });

    testPhone('a payment the bank wants to approve opens its screen at once', (
      t,
    ) async {
      final app = _app(
        card: _declined,
        reply: (o) => o.path == '$_card/pay'
            ? jsonReply(200, _example('card_paid'))
            : null,
      );
      await _open(t, app);
      await _tap(t, _filled(_payNow));
      expect(_path(app), '/my/payments/lessons/$_lessonId');
      expect(find.text('Approve your payment'), findsOneWidget);
    });

    testPhone(
      'declined: the server\'s sentence by the button, and the screen read again',
      (t) async {
        const sentence =
            "That payment didn't go through. Try a different card.";
        final app = _app(
          card: _declined,
          reply: (o) => o.path == '$_card/pay'
              ? _refusal(409, 'payment_not_taken', sentence)
              : null,
        );
        await _open(t, app);
        final reads = _count(app, 'GET', _card);
        await _tap(t, _filled(_payNow));
        expect(find.text(sentence), findsOneWidget);
        expect(_count(app, 'GET', _card), reads + 1);
      },
    );

    for (final (status, code, sentence) in [
      (409, 'cards_off', "Cards can't be added here yet."),
      (
        503,
        'card_hold_unavailable',
        "Your card couldn't be checked right now. Try again in a minute.",
      ),
      (429, 'slow_down', 'Too many tries. Wait a minute and try again.'),
    ]) {
      testPhone('$code: says the server\'s sentence', (t) async {
        final app = _app(
          card: _declined,
          reply: (o) =>
              o.path == '$_card/pay' ? _refusal(status, code, sentence) : null,
        );
        await _open(t, app);
        await _tap(t, _filled(_payNow));
        expect(find.text(sentence), findsOneWidget);
      });
    }
  });

  group('adding or changing a card', () {
    testPhone('opens Airwallex\'s screen with the server\'s session, then '
        'sends the intent back', (t) async {
      final form = FakeCardForm();
      final app = _app(card: _none, form: form);
      await _open(t, app);
      await _tap(t, _filled('Add a card'));

      final setup = _example('card_setup')['session'] as Map<String, dynamic>;
      final sent = form.sessions.single;
      expect(sent.kind, 'save_card');
      expect(sent.environment, Environment.demo);
      expect(sent.intentId, setup['intent_id']);
      expect(sent.clientSecret, setup['client_secret']);
      expect(sent.customerId, setup['customer_id']);
      expect(sent.amount, 0.0);
      final saved = app.requestsTo('POST', _card).single;
      expect(saved.data, {'intent_id': setup['intent_id'], 'shown_cents': 0});
      // The screen as the server answered it.
      expect(find.text('Visa ending 4242'), findsOneWidget);
      expect(find.text(_none['none_line'] as String), findsNothing);
    });

    testPhone('closed halfway: nothing is sent and nothing is said', (t) async {
      final form = FakeCardForm(end: CardFormEnd.closed);
      final app = _app(card: _none, form: form);
      await _open(t, app);
      await _tap(t, _filled('Add a card'));
      expect(form.sessions, hasLength(1));
      expect(_count(app, 'POST', _card), 0);
      expect(find.text(_none['none_line'] as String), findsOneWidget);
      expect(_filled('Add a card'), findsOneWidget);
    });

    testPhone('opening shows the server\'s words, and a double tap opens '
        'one card screen', (t) async {
      final form = FakeCardForm()..hold = Completer<void>();
      final app = _app(card: _none, form: form);
      await _open(t, app);
      await t.ensureVisible(_filled('Add a card'));
      await t.tap(_filled('Add a card'));
      await t.pumpAndSettle();
      expect(_filled('Opening the card form'), findsOneWidget);
      await t.tap(_filled('Opening the card form'), warnIfMissed: false);
      await t.pumpAndSettle();
      form.hold!.complete();
      await t.pumpAndSettle();
      expect(form.sessions, hasLength(1));
      expect(_count(app, 'POST', '$_card/setup'), 1);
      expect(_count(app, 'POST', _card), 1);
    });

    testPhone('once Airwallex\'s screen has closed, the button says its own '
        'words with a spinner while the server keeps the card', (t) async {
      final saving = Completer<void>();
      final app = _app(
        card: _none,
        reply: (o) => o.method == 'POST' && o.path == _card
            ? saving.future.then((_) => jsonReply(200, _saved))
            : null,
      );
      await _open(t, app);
      await t.ensureVisible(_filled('Add a card'));
      await t.tap(_filled('Add a card'));
      await _pumpUntil(t, _spinnerIn(_filled('Add a card')));

      expect(_filled('Opening the card form'), findsNothing);
      expect(_spinnerIn(_filled('Add a card')), findsOneWidget);
      expect(t.widget<FilledButton>(_filled('Add a card')).onPressed, isNull);
      expect(_count(app, 'POST', _card), 1);

      saving.complete();
      await t.pumpAndSettle();
      expect(find.text('Visa ending 4242'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testPhone('Airwallex\'s screen failing says its own sentence', (t) async {
      final form = FakeCardForm(
        error: const CardFormFailed('Your card number is incomplete.'),
      );
      await _open(t, _app(card: _none, form: form));
      await _tap(t, _filled('Add a card'));
      expect(find.text('Your card number is incomplete.'), findsOneWidget);
    });

    testPhone('Airwallex\'s screen failing without a sentence says the '
        'server\'s', (t) async {
      final form = FakeCardForm(error: const CardFormFailed(null));
      final app = _app(card: _none, form: form);
      await _open(t, app);
      await _tap(t, _filled('Add a card'));
      expect(find.text(_none['form_failed_line'] as String), findsOneWidget);
      expect(_count(app, 'POST', _card), 0);
    });

    testPhone('an answer lost after the card was typed in: the next tap sends '
        'that card again, with no second form', (t) async {
      var lost = true;
      final form = FakeCardForm();
      final app = _app(
        card: _none,
        form: form,
        reply: (o) {
          if (o.method != 'POST' || o.path != _card || !lost) return null;
          lost = false;
          return offline(o);
        },
      );
      await _open(t, app);
      await _tap(t, _filled('Add a card'));
      expect(find.textContaining('Could not reach HiCoach.'), findsOneWidget);
      await _tap(t, _filled('Add a card'));
      expect(form.sessions, hasLength(1));
      final sent = app.requestsTo('POST', _card).toList();
      expect(sent, hasLength(2));
      expect(sent.last.data, sent.first.data);
      expect(find.text('Visa ending 4242'), findsOneWidget);
      expect(find.textContaining('Could not reach HiCoach.'), findsNothing);

      // Kept: the button is for another card again.
      await _tap(t, _outlined('Use a different card'));
      expect(form.sessions, hasLength(2));
    });

    testPhone('a card added before whose answer was lost: it shows, and no '
        'form opens', (t) async {
      final form = FakeCardForm();
      final app = _app(
        card: _none,
        form: form,
        reply: (o) => o.path == '$_card/setup'
            ? jsonReply(200, {'session': null, 'screen': _saved})
            : null,
      );
      await _open(t, app);
      await _tap(t, _filled('Add a card'));
      expect(form.sessions, isEmpty);
      expect(_count(app, 'POST', _card), 0);
      expect(find.text('Visa ending 4242'), findsOneWidget);
    });

    testPhone('a card the server turned down is not sent again: the next tap '
        'opens the form', (t) async {
      final form = FakeCardForm();
      final app = _app(
        card: _none,
        form: form,
        reply: (o) => o.method == 'POST' && o.path == _card
            ? _refusal(409, 'card_not_saved', 'Try adding it again.')
            : null,
      );
      await _open(t, app);
      await _tap(t, _filled('Add a card'));
      await _tap(t, _filled('Add a card'));
      expect(form.sessions, hasLength(2));
    });

    testPhone('read again after a lost answer, a card that was saved after all '
        'is not sent again', (t) async {
      var reads = 0;
      final form = FakeCardForm();
      final app = _app(
        form: form,
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', _card) => jsonReply(200, reads++ == 0 ? _none : _saved),
          ('POST', _card) => offline(o),
          _ => null,
        },
      );
      await _open(t, app);
      await _tap(t, _filled('Add a card'));
      await t.fling(
        find.text(_none['none_line'] as String),
        const Offset(0, 400),
        1000,
      );
      await t.pumpAndSettle();
      expect(find.text('Visa ending 4242'), findsOneWidget);
      await _tap(t, _outlined('Use a different card'));
      expect(form.sessions, hasLength(2));
    });

    for (final (status, code, sentence, at) in [
      (
        409,
        'card_not_saved',
        "That card wasn't saved. Try adding it again.",
        _card,
      ),
      (
        409,
        'card_not_singapore',
        'HiCoach only takes cards issued in Singapore. Use a card from a '
            'Singapore bank.',
        _card,
      ),
      (
        503,
        'card_unavailable',
        "Cards can't be added right now. Try again in a minute.",
        '$_card/setup',
      ),
      (409, 'cards_off', "Cards can't be added here yet.", '$_card/setup'),
      (
        429,
        'slow_down',
        'Too many tries. Wait a minute and try again.',
        '$_card/setup',
      ),
    ]) {
      testPhone('$code: says the server\'s sentence under the button', (
        t,
      ) async {
        final app = _app(
          card: _saved,
          reply: (o) => o.method == 'POST' && o.path == at
              ? _refusal(status, code, sentence)
              : null,
        );
        await _open(t, app);
        await _tap(t, _outlined('Use a different card'));
        expect(find.text(sentence), findsOneWidget);
        // The card saved before stays.
        expect(find.text('Visa ending 4242'), findsOneWidget);
      });
    }
  });

  group('approving a payment with the bank', () {
    testPhone('the screen in the server\'s words', (t) async {
      await _open(t, _app());
      await _tap(t, _outlined(_approveLine));
      final page = _example('payment');
      expect(find.text('Approve your payment'), findsOneWidget);
      expect(find.text(page['deadline_line'] as String), findsOneWidget);
      expect(find.text('When'), findsOneWidget);
      expect(find.text('Tue 15 Dec, 10:00 am'), findsOneWidget);
      expect(find.text('S\$80'), findsOneWidget);
      expect(find.text(page['money_line'] as String), findsOneWidget);
      expect(_filled('Approve with your bank'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      expect(find.text(page['facts_line'] as String), findsOneWidget);
    });

    testPhone('done: the payment\'s session goes to Airwallex as sent, then '
        'back to Your card, read again', (t) async {
      final form = FakeCardForm();
      final app = _app(form: form);
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      final reads = _count(app, 'GET', _card);
      final told = browserHistory(t);
      await _tap(t, _filled('Approve with your bank'));
      expect(told.single.$2, isTrue, reason: "takes the form's place");

      final setup =
          _example('payment_setup')['session'] as Map<String, dynamic>;
      final sent = form.sessions.single;
      expect(sent.kind, 'payment');
      expect(sent.autoCapture, isFalse);
      expect(sent.amount, 80.0);
      expect(app.requestsTo('POST', _approval).single.data, {
        'intent_id': setup['intent_id'],
      });
      expect(_path(app), Routes.studentCard);
      expect(_count(app, 'GET', _card), reads + 1);
      expect(find.text('S\$80 to pay'), findsNothing);
      expect(find.text(_held), findsOneWidget);
    });

    testPhone('the amount changed since the screen was read: no payment is '
        'started, and the new amount shows with why', (t) async {
      const changed =
          'The amount to pay changed. Check the new amount and try again.';
      final dearer = {
        ..._example('payment'),
        'shown_cents': 9000,
        'rows': [
          {'label': 'Amount', 'value': 'S\$90'},
        ],
      };
      var asked = 0;
      final form = FakeCardForm();
      final app = _app(
        form: form,
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', _approval) when asked > 0 => jsonReply(200, dearer),
          ('POST', '$_approval/setup') when asked++ == 0 => _refusal(
            409,
            'amount_changed',
            changed,
          ),
          _ => null,
        },
      );
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      await _tap(t, _filled('Approve with your bank'));
      expect(app.requestsTo('POST', '$_approval/setup').single.data, {
        'shown_cents': 8000,
      });
      expect(form.sessions, isEmpty);
      expect(find.text(changed), findsOneWidget);
      expect(find.text('S\$90'), findsOneWidget);
      await _tap(t, _filled('Approve with your bank'));
      expect(app.requestsTo('POST', '$_approval/setup').last.data, {
        'shown_cents': 9000,
      });
      expect(form.sessions, hasLength(1));
    });

    testPhone('a double tap starts one payment', (t) async {
      final form = FakeCardForm()..hold = Completer<void>();
      final app = _app(form: form);
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      await t.ensureVisible(_filled('Approve with your bank'));
      await t.tap(_filled('Approve with your bank'));
      await t.pumpAndSettle();
      expect(_filled('Opening the payment form'), findsOneWidget);
      await t.tap(_filled('Opening the payment form'), warnIfMissed: false);
      await t.pumpAndSettle();
      form.hold!.complete();
      await t.pumpAndSettle();
      expect(_count(app, 'POST', '$_approval/setup'), 1);
      expect(_count(app, 'POST', _approval), 1);
    });

    testPhone('once Airwallex\'s screen has closed, the button says its own '
        'words with a spinner while the server checks the hold', (t) async {
      final checking = Completer<void>();
      final app = _app(
        reply: (o) => o.method == 'POST' && o.path == _approval
            ? checking.future.then((_) => jsonReply(200, {'done': true}))
            : null,
      );
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      await t.ensureVisible(_filled('Approve with your bank'));
      await t.tap(_filled('Approve with your bank'));
      final button = _filled('Approve with your bank');
      await _pumpUntil(t, _spinnerIn(button));

      expect(_filled('Opening the payment form'), findsNothing);
      expect(t.widget<FilledButton>(button).onPressed, isNull);

      checking.complete();
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentCard);
    });

    testPhone('an answer lost after the bank approved: the next tap asks the '
        'server about that approval, and goes back', (t) async {
      var lost = true;
      final form = FakeCardForm();
      final app = _app(
        form: form,
        reply: (o) {
          if (o.method != 'POST' || !lost) return null;
          if (o.path == _approval) {
            lost = false;
            return offline(o);
          }
          return null;
        },
      );
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      await _tap(t, _filled('Approve with your bank'));
      expect(find.textContaining('Could not reach HiCoach.'), findsOneWidget);
      await _tap(t, _filled('Approve with your bank'));
      expect(form.sessions, hasLength(1));
      expect(_count(app, 'POST', '$_approval/setup'), 1);
      final sent = app.requestsTo('POST', _approval).toList();
      expect(sent, hasLength(2));
      expect(sent.last.data, sent.first.data);
      expect(_path(app), Routes.studentCard);
    });

    testPhone('closed halfway: nothing is sent, and the screen stays', (
      t,
    ) async {
      final form = FakeCardForm(end: CardFormEnd.closed);
      final app = _app(form: form);
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      await _tap(t, _filled('Approve with your bank'));
      expect(_count(app, 'POST', _approval), 0);
      expect(_path(app), '/my/payments/lessons/$_lessonId');
    });

    testPhone('left while the form was opening, no form opens over the next '
        'screen; left while it was open, the payment is still finished', (
      t,
    ) async {
      final form = FakeCardForm();
      final app = _app(form: form);
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      final gate = Completer<void>();
      app.adapter.hold = gate.future;
      await t.ensureVisible(_filled('Approve with your bank'));
      await t.tap(_filled('Approve with your bank'));
      await t.pump();
      app.container.read(routerProvider).pop();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(form.sessions, isEmpty);

      form.hold = Completer<void>();
      await _tap(t, _outlined(_approveLine));
      await _tap(t, _filled('Approve with your bank'));
      expect(form.sessions, hasLength(1));
      app.container.read(routerProvider).go(Routes.studentHome);
      await t.pumpAndSettle();
      form.hold!.complete();
      await t.pumpAndSettle();
      expect(_count(app, 'POST', _approval), 1);
    });

    testPhone('Not now goes back with nothing sent', (t) async {
      final app = _app();
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      await _tap(t, find.text('Not now'));
      expect(_path(app), Routes.studentCard);
      expect(_count(app, 'POST', '$_approval/setup'), 0);
    });

    testPhone('Airwallex\'s screen failing without a sentence says the '
        'server\'s', (t) async {
      final form = FakeCardForm(error: const CardFormFailed(''));
      await _open(t, _app(form: form));
      await _tap(t, _outlined(_approveLine));
      await _tap(t, _filled('Approve with your bank'));
      expect(
        find.text(_example('payment')['failed_line'] as String),
        findsOneWidget,
      );
    });

    for (final (status, code, sentence, at) in [
      (
        409,
        'payment_not_approved',
        "The payment wasn't approved. Try again, or use a different card.",
        _approval,
      ),
      (
        409,
        'card_not_singapore',
        'HiCoach only takes cards issued in Singapore. Use a card from a '
            'Singapore bank.',
        _approval,
      ),
      (
        409,
        'class_full',
        "There aren't enough places left for everyone you added.",
        _approval,
      ),
      (409, 'class_closed', "This class can't be joined any more.", _approval),
      (
        409,
        'nothing_to_approve',
        'There is nothing to approve for this lesson.',
        '$_approval/setup',
      ),
      (
        409,
        'money_taken',
        'S\$70 was taken from your card for this class. It was only meant to be '
            'held. HiCoach is sorting it out, so there is nothing to approve here.',
        _approval,
      ),
      (
        409,
        'card_needed',
        'Add a card on Your card first.',
        '$_approval/setup',
      ),
      (
        503,
        'card_hold_unavailable',
        "Your card couldn't be checked right now. Try again in a minute.",
        _approval,
      ),
      (
        429,
        'slow_down',
        'Too many tries. Wait a minute and try again.',
        '$_approval/setup',
      ),
    ]) {
      testPhone('$code: says the server\'s sentence and stays', (t) async {
        final app = _app(
          reply: (o) => o.method == 'POST' && o.path == at
              ? _refusal(status, code, sentence)
              : null,
        );
        await _open(t, app);
        await _tap(t, _outlined(_approveLine));
        final reads = _count(app, 'GET', _approval);
        await _tap(t, _filled('Approve with your bank'));
        expect(find.text(sentence), findsOneWidget);
        expect(_path(app), '/my/payments/lessons/$_lessonId');
        // Nothing (more) to approve: the screen is read again.
        final gone = const {
          'nothing_to_approve',
          'class_full',
          'class_closed',
          'money_taken',
        }.contains(code);
        expect(_count(app, 'GET', _approval), reads + (gone ? 1 : 0));
      });
    }

    testPhone('nothing to approve: the server\'s line and no button', (
      t,
    ) async {
      final app = _app(
        reply: (o) => o.method == 'GET' && o.path == _approval
            ? jsonReply(200, {
                ..._example('payment'),
                'nothing_line': 'There is nothing to approve for this lesson.',
                'money_line': null,
                'button': null,
                'browser_line': null,
              })
            : null,
      );
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      expect(
        find.text('There is nothing to approve for this lesson.'),
        findsOneWidget,
      );
      expect(find.byType(FilledButton), findsNothing);
      expect(find.text('Not now'), findsNothing);
    });

    testPhone('failed to load: says so, with Try again', (t) async {
      final app = _app(
        reply: (o) => o.method == 'GET' && o.path == _approval
            ? errorReply(500, 'server_error')
            : null,
      );
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      expect(find.text("Couldn't load this payment."), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    for (final (what, places, route) in [
      (
        'places joined together',
        '/api/v1/student/payments/class_places',
        Routes.studentClassPlacePayment,
      ),
      (
        'lessons asked for together',
        '/api/v1/student/payments/lessons',
        Routes.studentLessonPayment,
      ),
    ]) {
      testPhone('two $what: approving the first opens the '
          'second\'s screen, and approving that goes back from both', (
        t,
      ) async {
        const first = '00000000-0000-4000-8000-000000000601';
        const second = '00000000-0000-4000-8000-000000000602';
        final form = FakeCardForm();
        final app = _app(
          form: form,
          reply: (o) {
            if (!o.path.startsWith(places)) return null;
            if (o.method == 'GET') return jsonReply(200, _example('payment'));
            if (o.path.endsWith('/setup')) {
              return jsonReply(200, _example('payment_setup'));
            }
            return jsonReply(200, {
              'done': true,
              if (o.path == '$places/$first')
                'next': {'api_path': '$places/$second'},
            });
          },
        );
        await _open(t, app);
        app.container.read(routerProvider).push(route(first));
        await t.pumpAndSettle();
        await _tap(t, _filled('Approve with your bank'));
        expect(_path(app), route(second));
        expect(_count(app, 'POST', '$places/$second'), 0);

        await _tap(t, _filled('Approve with your bank').last);
        expect(_path(app), Routes.studentCard);
        expect(_count(app, 'POST', '$places/$first'), 1);
        expect(_count(app, 'POST', '$places/$second'), 1);
        expect(form.sessions, hasLength(2));
      });
    }

    testPhone('from a lesson\'s alert, and back on the lesson read again', (
      t,
    ) async {
      final app = _app(
        lesson: {
          ..._example('lesson'),
          'alerts': [
            'Your bank wants you to approve the payment for this lesson. '
                'Approve it by Mon 14 Dec, 10:00 am, or the lesson is '
                'cancelled.',
          ],
          'approve': {'label': 'Approve the payment', 'api_path': _approval},
        },
      );
      await app.pump(t);
      app.container.read(routerProvider).push(Routes.studentLesson(_lessonId));
      await t.pumpAndSettle();
      final reads = _count(app, 'GET', _lessonPath);
      await _tap(t, _filled('Approve the payment'));
      expect(find.text('Approve your payment'), findsOneWidget);
      await _tap(t, _filled('Approve with your bank'));
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(_count(app, 'GET', _lessonPath), reads + 1);
    });
  });

  group('in the browser build', () {
    testPhone('Your card shows the server\'s line, opening hicoach.app', (
      t,
    ) async {
      final sharing = _FakeSharing();
      final app = _app(card: _saved, web: true, sharing: sharing);
      await _open(t, app);
      expect(find.text('Visa ending 4242'), findsOneWidget);
      expect(find.text('Use a different card'), findsNothing);
      expect(find.text(_browserLine), findsOneWidget);
      await _tap(t, find.text(_browserLine));
      expect(sharing.opened, [Uri.parse('https://hicoach.app/account/card')]);
      expect(_count(app, 'POST', '$_card/setup'), 0);
    });

    testPhone('Pay now still works there', (t) async {
      final app = _app(card: _declined, web: true);
      await _open(t, app);
      await _tap(t, _filled(_payNow));
      expect(find.text(_paid), findsOneWidget);
    });

    testPhone('approving shows the server\'s line, opening hicoach.app', (
      t,
    ) async {
      final sharing = _FakeSharing();
      final app = _app(web: true, sharing: sharing);
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      expect(find.text('Approve with your bank'), findsNothing);
      expect(find.text(_approvalBrowserLine), findsOneWidget);
      await _tap(t, find.text(_approvalBrowserLine));
      expect(sharing.opened, [
        Uri.parse(_example('payment')['web_url'] as String),
      ]);
      expect(_count(app, 'POST', '$_approval/setup'), 0);
    });
  });

  group('Apple Pay and Google Pay', () {
    const google = 'Pay with Google Pay';
    const apple = 'Pay with Apple Pay';
    final failed = [
      for (final w in _wallets['wallets'] as List) w['failed_line'] as String,
    ];

    testPhone('a phone shows only its own, under the card button', (t) async {
      final form = FakeWalletForm(Wallet.googlePay);
      await _open(t, _app(card: _wallets, wallet: form));
      expect(_outlined(google), findsOneWidget);
      expect(find.text(apple), findsNothing);
      expect(_filled('Add a card'), findsOneWidget);
    });

    testPhone('an iPhone shows Apple Pay', (t) async {
      final form = FakeWalletForm(Wallet.applePay);
      await _open(t, _app(card: _wallets, wallet: form));
      expect(_outlined(apple), findsOneWidget);
      expect(find.text(google), findsNothing);
    });

    testPhone('switched off at the server, there is only the card', (t) async {
      final form = FakeWalletForm(Wallet.googlePay);
      await _open(t, _app(card: _none, wallet: form));
      expect(find.text(google), findsNothing);
      expect(_filled('Add a card'), findsOneWidget);
    });

    testPhone('in a browser there is neither', (t) async {
      await _open(t, _app(card: _wallets, web: true));
      expect(find.text(google), findsNothing);
      expect(find.text(apple), findsNothing);
      expect(find.text(_browserLine), findsOneWidget);
    });

    test('an iPhone build without Apple\'s permission has no sheet to '
        'open', () {
      WalletForm? on({required bool android, bool web = false}) {
        final app = TestApp(
          android: android,
          web: web,
          reply: (o) => errorReply(404, 'not_found'),
        );
        return app.container.read(walletFormProvider);
      }

      expect(on(android: true)?.kind, Wallet.googlePay);
      expect(on(android: false), isNull);
      expect(on(android: true, web: true), isNull);
    });

    testPhone('picking a card in the sheet saves it as a typed one', (t) async {
      final form = FakeWalletForm(Wallet.googlePay);
      final typed = FakeCardForm();
      final app = _app(card: _wallets, form: typed, wallet: form);
      await _open(t, app);
      await _tap(t, _outlined(google));

      final sent = form.sessions.single;
      expect((sent.kind, sent.amount), ('save_card', 0.0));
      expect(form.wallets.single.kind, Wallet.googlePay);
      expect(typed.sessions, isEmpty);
      expect(app.requestsTo('POST', _card).single.data, {
        'intent_id': sent.intentId,
        'shown_cents': 0,
      });
      expect(find.text('Visa ending 4242'), findsOneWidget);
    });

    testPhone('closed: nothing is sent and nothing is said', (t) async {
      final form = FakeWalletForm(Wallet.googlePay, end: CardFormEnd.closed);
      final app = _app(card: _wallets, wallet: form);
      await _open(t, app);
      await _tap(t, _outlined(google));
      expect(_count(app, 'POST', _card), 0);
      expect(find.text(failed.last), findsNothing);
      expect(_outlined(google), findsOneWidget);
    });

    testPhone('a phone without the wallet: it says so, and the card form '
        'still opens', (t) async {
      final form = FakeWalletForm(
        Wallet.googlePay,
        error: const CardFormFailed(null),
      );
      final typed = FakeCardForm();
      final app = _app(card: _wallets, form: typed, wallet: form);
      await _open(t, app);
      await _tap(t, _outlined(google));
      expect(find.text(failed.last), findsOneWidget);
      expect(_count(app, 'POST', _card), 0);
      await _tap(t, _filled('Add a card'));
      expect(typed.sessions, hasLength(1));
      expect(find.text('Visa ending 4242'), findsOneWidget);
    });

    testPhone('a card from outside Singapore: the server\'s sentence', (
      t,
    ) async {
      const sentence =
          'HiCoach only takes cards issued in Singapore. Use a card from a '
          'Singapore bank.';
      final app = _app(
        card: _wallets,
        wallet: FakeWalletForm(Wallet.googlePay),
        reply: (o) => o.method == 'POST' && o.path == _card
            ? _refusal(409, 'card_not_singapore', sentence)
            : null,
      );
      await _open(t, app);
      await _tap(t, _outlined(google));
      expect(find.text(sentence), findsOneWidget);
      expect(find.text(_wallets['none_line'] as String), findsOneWidget);
    });
  });

  group('Airwallex\'s package is given', () {
    CardSession session(String name) =>
        CardSession.fromJson(_example(name)['session'] as Map<String, dynamic>);

    test('saving a card: a recurring session the business charges later', () {
      final sent = AirwallexCardForm.airwallexSession(
        session('card_setup'),
      ) as RecurringWithIntentSession;
      expect(sent.paymentIntentId, 'int_sgpd7k2m9xq4t8');
      expect(sent.clientSecret, 'example-client-secret');
      expect(sent.customerId, 'cus_sgpd4n8w2c6r5');
      expect((sent.currency, sent.countryCode, sent.amount), ('SGD', 'SG', 0));
      expect(sent.nextTriggeredBy, NextTriggeredBy.merchant);
      expect(sent.merchantTriggerReason, MerchantTriggerReason.unscheduled);
      expect(sent.autoCapture, isNull);
    });

    test('a payment: one-off, with auto_capture as the server sent it', () {
      final sent = AirwallexCardForm.airwallexSession(
        session('payment_setup'),
      ) as OneOffSession;
      expect(sent.paymentIntentId, 'int_sgpd9v3b7yh2k6');
      expect(sent.amount, 80.0);
      expect(sent.autoCapture, isFalse);
    });

    test('Airwallex\'s system as the server names it', () {
      CardSession withEnvironment(String environment) => CardSession.fromJson({
        ..._example('card_setup')['session'] as Map<String, dynamic>,
        'environment': environment,
      });
      expect(withEnvironment('demo').environment, Environment.demo);
      expect(withEnvironment('production').environment, Environment.production);
    });
  });

  group('a session with anything missing or unknown is refused, never '
      'guessed', () {
    Map<String, dynamic> payment() => {
      ..._example('payment_setup')['session'] as Map<String, dynamic>,
    };
    Map<String, dynamic> saveCard() => {
      ..._example('card_setup')['session'] as Map<String, dynamic>,
    };

    test('an unknown kind is not taken as a payment', () {
      expect(
        () => CardSession.fromJson({...payment(), 'kind': 'refund'}),
        throwsFormatException,
      );
      expect(
        () => CardSession.fromJson(payment()..remove('kind')),
        throwsFormatException,
      );
    });

    test('a payment without auto_capture, which would take the money at '
        'once', () {
      expect(
        () => CardSession.fromJson(payment()..remove('auto_capture')),
        throwsFormatException,
      );
      expect(
        () => CardSession.fromJson({...payment(), 'auto_capture': null}),
        throwsFormatException,
      );
      expect(
        () => CardSession.fromJson({...payment(), 'auto_capture': 'false'}),
        throwsFormatException,
      );
      // Saving a card takes nothing: the server sends none.
      expect(CardSession.fromJson(saveCard()).autoCapture, isNull);
    });

    test('a missing or unknown environment is not taken as the test '
        'system', () {
      expect(
        () => CardSession.fromJson(payment()..remove('environment')),
        throwsFormatException,
      );
      expect(
        () => CardSession.fromJson({...payment(), 'environment': null}),
        throwsFormatException,
      );
      expect(
        () => CardSession.fromJson({...payment(), 'environment': 'sandbox'}),
        throwsFormatException,
      );
    });

    testPhone('a payment session without auto_capture never opens '
        'Airwallex\'s screen, and nothing is sent back', (t) async {
      final form = FakeCardForm();
      final app = _app(
        form: form,
        reply: (o) => o.method == 'POST' && o.path == '$_approval/setup'
            ? jsonReply(200, {'session': payment()..remove('auto_capture')})
            : null,
      );
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      await _tap(t, _filled('Approve with your bank'));
      expect(form.sessions, isEmpty);
      expect(_count(app, 'POST', _approval), 0);
      expect(_filled('Approve with your bank'), findsOneWidget);
    });
  });

  group('Airwallex\'s package itself, its method channel answering', () {
    const channel = MethodChannel(
      'airwallex_payment_flutter',
      JSONMethodCodec(),
    );
    late List<MethodCall> calls;

    /// The package's channel answers card screens with [answer], or throws
    /// it when it is an exception.
    void answer(Object? answer) {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'initialize') return null;
            if (answer is Exception) throw answer;
            return answer;
          });
    }

    CardSession session(String name, [Map<String, dynamic> extra = const {}]) =>
        CardSession.fromJson({
          ..._example(name)['session'] as Map<String, dynamic>,
          ...extra,
        });

    setUp(TestWidgetsFlutterBinding.ensureInitialized);
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    test('success and in progress both finish; cancelled closes', () async {
      const form = AirwallexCardForm();
      answer({'status': 'success', 'consentId': 'cst_1'});
      expect(await form.open(session('card_setup')), CardFormEnd.finished);
      answer({'status': 'inProgress'});
      expect(await form.open(session('payment_setup')), CardFormEnd.finished);
      answer({'status': 'cancelled'});
      expect(await form.open(session('payment_setup')), CardFormEnd.closed);
    });

    test('initialize is given the server\'s environment, then the card '
        'screen its session', () async {
      answer({'status': 'success'});
      await const AirwallexCardForm().open(
        session('payment_setup', {'environment': 'production'}),
      );
      expect(calls.map((c) => c.method), [
        'initialize',
        'presentCardPaymentFlow',
      ]);
      expect(
        (calls.first.arguments as Map<String, dynamic>)['environment'],
        'production',
      );
      final sent =
          (calls.last.arguments as Map<String, dynamic>)['session']
              as Map<String, dynamic>;
      expect(sent['paymentIntentId'], 'int_sgpd9v3b7yh2k6');
      expect(sent['autoCapture'], isFalse);
    });

    group('a wallet\'s sheet', () {
      Wallet wallet(int i) => Wallet.fromJson(
        (_wallets['wallets'] as List)[i] as Map<String, dynamic>,
      );

      Future<Map<String, dynamic>> given(int i, String method) async {
        answer({'status': 'success'});
        final form = AirwallexWalletForm(wallet(i).kind);
        expect(
          await form.open(session('card_setup'), wallet(i)),
          CardFormEnd.finished,
        );
        expect(calls.map((c) => c.method), ['initialize', method]);
        return jsonDecode(
          jsonEncode((calls.last.arguments as Map<String, dynamic>)['session']),
        ) as Map<String, dynamic>;
      }

      test('Google Pay: the card screen\'s session, saved for HiCoach to '
          'charge later', () async {
        final sent = await given(1, 'startGooglePay');
        expect(sent['type'], 'RecurringWithIntent');
        expect(sent['amount'], 0);
        expect(sent['nextTriggeredBy'], 'merchant');
        expect(sent['merchantTriggerReason'], 'unscheduled');
        expect(
          sent['googlePayOptions'],
          allOf(
            containsPair('merchantName', 'HiCoach'),
            containsPair('totalPriceLabel', 'HiCoach'),
          ),
        );
        expect(sent['applePayOptions'], isNull);
      });

      test('Apple Pay: the same, with the Merchant ID, Singapore cards only '
          'and lessons as pending', () async {
        final sent = await given(0, 'startApplePay');
        expect(sent['type'], 'RecurringWithIntent');
        expect(sent['nextTriggeredBy'], 'merchant');
        final options = sent['applePayOptions'] as Map<String, dynamic>;
        expect(options['merchantIdentifier'], 'merchant.example.hicoach');
        expect(options['supportedCountries'], ['SG']);
        expect(options['totalPriceLabel'], 'HiCoach');
        expect(options['additionalPaymentSummaryItems'], [
          {'label': 'Lessons you book', 'amount': 0, 'type': 'pendingType'},
        ]);
        expect(sent['googlePayOptions'], isNull);
      });

      test('cancelled closes; a failure keeps the package\'s words from the '
          'person', () async {
        final form = AirwallexWalletForm(wallet(1).kind);
        answer({'status': 'cancelled'});
        expect(
          await form.open(session('card_setup'), wallet(1)),
          CardFormEnd.closed,
        );
        answer(
          PlatformException(
            code: 'payment_failure',
            message: 'Google Pay failed with error 10: ',
          ),
        );
        await expectLater(
          form.open(session('card_setup'), wallet(1)),
          throwsA(
            isA<CardFormFailed>().having((e) => e.message, 'message', isNull),
          ),
        );
      });
    });

    test('a PlatformException becomes CardFormFailed with its sentence', () {
      answer(PlatformException(code: 'failed', message: 'Card declined.'));
      expect(
        const AirwallexCardForm().open(session('payment_setup')),
        throwsA(
          isA<CardFormFailed>().having(
            (e) => e.message,
            'message',
            'Card declined.',
          ),
        ),
      );
    });

    test('the package\'s own failures ("Result is null", "Unknown status") '
        'become CardFormFailed without a sentence', () async {
      for (final reply in [
        null,
        {'status': 'somethingNew'},
      ]) {
        answer(reply);
        await expectLater(
          const AirwallexCardForm().open(session('payment_setup')),
          throwsA(
            isA<CardFormFailed>().having((e) => e.message, 'message', isNull),
          ),
        );
      }
    });

    testPhone('an unknown status from the package says the server\'s failed '
        'line', (t) async {
      answer({'status': 'somethingNew'});
      final app = _app(form: const AirwallexCardForm());
      await _open(t, app);
      await _tap(t, _outlined(_approveLine));
      await _tap(t, _filled('Approve with your bank'));
      expect(
        find.text(_example('payment')['failed_line'] as String),
        findsOneWidget,
      );
      expect(_count(app, 'POST', _approval), 0);
    });
  });

  group('approval addresses', () {
    test('an approval address of another shape opens nothing', () {
      ApproveLink link(String path) =>
          ApproveLink.fromJson({'label': 'x', 'api_path': path});
      expect(link(_approval).route, '/my/payments/lessons/$_lessonId');
      expect(
        link('/api/v1/student/payments/class_places/p1').route,
        '/my/payments/class_places/p1',
      );
      expect(link('/api/v1/student/payments/months/m1').route, isNull);
      expect(link('/api/v1/student/card').route, Routes.studentCard);
    });
  });

  testPhone('both screens fit a phone at 200% text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = _app();
    await _open(t, app);
    expect(find.text('S\$80 to pay'), findsOneWidget);
    await _tap(t, _outlined(_approveLine));
    expect(find.text('Approve your payment'), findsOneWidget);
    expect(t.takeException(), isNull);
  }, size: const Size(390, 844));
}
