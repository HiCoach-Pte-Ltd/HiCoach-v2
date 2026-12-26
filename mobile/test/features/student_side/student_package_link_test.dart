import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/card_form.dart';
import 'package:hi_coach/features/student_side/follows_others.dart';
import 'package:hi_coach/features/student_side/student_page.dart'
    show openOnTheWebsite;
import 'package:hi_coach/features/student_side/student_providers.dart'
    show packageLinkProvider;
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/read_aloud.dart';
import '../../support/slow_answer.dart';
import '../home/large_text_test.dart' show testAt;
import '../links/links_test.dart' show FakeSharing, field, typeIn;
import '../places/place_field_test.dart' show pause;
import '../students/students_screen_test.dart' show loadAppFonts;
import 'student_card_test.dart' show FakeCardForm;
import '../../support/find_words.dart';

// A package the coach sent (piece A7), on the API's example answer
// (docs/api/examples/student_package_link.json): Daniel sent Lisa 10 hours of
// tennis. The app says only the API's words.

const _code = 'K7QM4-XP2RD';
const _path = '/api/v1/student/package_links/$_code';
const _buyPath = '$_path/buy';
const _homePath = '/api/v1/student/home';
const _packagesPath = '/api/v1/student/packages';
const _notice =
    'Daniel has been told. You now have 10 h of tennis credit. It expires on '
    '11 Dec 2027.';
const _cardUrl = 'https://hicoach.app/account/card?return_to=/p/K7QM4-XP2RD';
const _hint =
    "When your last hour is booked, we buy this package again, if Daniel's "
    'price is the same or lower. If it has gone up, or the credit then lasts shorter, we ask you first. We tell you when '
    'you have 1 hour left. You can turn this off '
    'in Your packages.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

Map<String, dynamic> _link([Map<String, dynamic> changes = const {}]) => {
  ..._example('package_link'),
  ...changes,
};

Map<String, dynamic> get _buy =>
    _example('package_link')['buy'] as Map<String, dynamic>;

/// The open link, with what stops Lisa buying for now.
Map<String, dynamic> _blocked(String line, {String? button, String? url}) =>
    _link({
      'buy': {
        ..._buy,
        'api_path': null,
        'blocked': {'line': line, 'button': button, 'web_url': url},
        'paying_with': null,
        'card_url': null,
      },
    });

Map<String, dynamic> get _bought => _link({
  'state': 'bought',
  'title': 'Your package is bought',
  'intro': _notice,
  'terms': null,
  'buy': null,
  'book_button': 'Book a lesson with Daniel',
});

Map<String, dynamic> get _closed => _link({
  'state': 'closed',
  'title': 'This link has closed',
  'intro': "Ask Daniel for a new link if you'd like to buy a package.",
  'rows': <Object>[],
  'terms': null,
  'buy': null,
});

ResponseBody _refusal(int status, String code, String message, [String? url]) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message, 'web_url': ?url},
    });

/// Lisa's phone, signed in, with Daniel's package link. [reply] answers
/// first; Pay buys it.
TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  Sharing? sharing,
  CardForm? form,
}) => TestApp(
  token: 'tok',
  overrides: [
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
    // Null is the app in a browser, which can't open Airwallex's screen.
    cardFormProvider.overrideWithValue(form),
  ],
  reply: (o) =>
      reply?.call(o) ??
      switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', _homePath) => jsonReply(200, _example('home')),
        ('GET', _packagesPath) => jsonReply(200, _example('packages')),
        ('GET', '/api/v1/student/coaches/daniel-reyes/booking') => jsonReply(
          200,
          _example('booking'),
        ),
        ('GET', _path) => jsonReply(200, _link()),
        ('POST', _buyPath) => jsonReply(200, {
          'notice': _notice,
          'package_link': _bought,
        }),
        _ => errorReply(404, 'not_found'),
      },
);

/// [reply] for GET of the link only.
ResponseBody? Function(RequestOptions) _page(Map<String, dynamic> json) =>
    (o) => o.method == 'GET' && o.path == _path ? jsonReply(200, json) : null;

/// [reply] for Pay only.
ResponseBody? Function(RequestOptions) _paying(ResponseBody Function() r) =>
    (o) => o.method == 'POST' && o.path == _buyPath ? r() : null;

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  Size size = const Size(390, 1600),
}) => testWidgets(name, (t) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

/// Opens the link over Home and "Your packages", as from a coach's card.
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  final router = app.container.read(routerProvider);
  unawaited(router.push(Routes.studentPackages));
  await t.pumpAndSettle();
  unawaited(router.push(Routes.studentPackageLink(_code)));
  await t.pumpAndSettle();
  return app;
}

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

Finder get _pay => find.widgetWithText(FilledButton, r'Pay S$955');
Finder get _box => find.byType(CheckboxListTile);

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _pullDown(WidgetTester t) async {
  await t.drag(find.byType(Scrollable).first, const Offset(0, 400));
  await t.pumpAndSettle();
}

Map<String, dynamic> _sent(TestApp app) =>
    app.requestsTo('POST', _buyPath).single.data as Map<String, dynamic>;

void main() {
  testPhone("shows what Daniel sent, in the API's words", (t) async {
    await _open(t, _app());
    for (final text in [
      '10 hours of tennis',
      'Daniel Reyes',
      r'S$955 · S$95.50 an hour',
      'Use it by',
      '11 Dec 2027',
      "It pays for your tennis lessons in person with Daniel, of any length, "
          "until it is used up. It can't be used for group classes. Credit you haven't used "
          "or booked by 11 Dec 2027 is lost, and it can't be refunded.",
      'Renew automatically',
      _hint,
      r'S$955 is taken from your card now for 10 hours of tennis with Daniel.',
      'Paying with Visa ending 4242',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(t.widget<CheckboxListTile>(_box).value, isTrue);
    expect(_pay, findsOneWidget);
    expect(find.text(openOnTheWebsite), findsNothing);
    expect(t.takeException(), isNull);
  });

  // Joshua, 20 Dec 2026: a package priced as a discount shows the rate's
  // price crossed out, the price and the saving.
  testPhone('a package priced as a discount shows the deal, crossed out', (
    t,
  ) async {
    await _open(
      t,
      _app(
        reply: (o) => o.path == _path
            ? jsonReply(
                200,
                _link({
                  'rows': [
                    {'label': 'Package', 'value': '10 hours of tennis'},
                    {'label': 'Use it by', 'value': '11 Dec 2027'},
                  ],
                  'deal': {
                    'was': r'S$800',
                    'now': r'S$720',
                    'badge': '10% off',
                    'an_hour': r'S$72 an hour',
                    'line': r"You save S$80 on Daniel's S$80 hourly rate.",
                  },
                }),
              )
            : null,
      ),
    );
    final was = t.widget<Text>(find.text(r'S$800'));
    expect(was.style?.decoration, TextDecoration.lineThrough);
    for (final text in [
      '10% off',
      r'S$720',
      r'S$72 an hour',
      r"You save S$80 on Daniel's S$80 hourly rate.",
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Price'), findsNothing);
    expect(
      find.bySemanticsLabel(
        r"10% off. Usually S$800, now S$720, S$72 an hour. You save S$80 on "
        r"Daniel's S$80 hourly rate.",
      ),
      findsOneWidget,
    );
  });

  testPhone('a package with a typed price has no deal', (t) async {
    await _open(t, _app());
    expect(find.byKey(const ValueKey('package-deal')), findsNothing);
  });

  testPhone('"Change" opens "Your card" in the app, and the link is read '
      'again on the way back', (t) async {
    final sharing = FakeSharing();
    final app = await _open(t, _app(sharing: sharing));
    await _tap(t, find.widgetWithText(TextButton, 'Change'));
    expect(_at(app), Routes.studentCard);
    expect(sharing.opened, isEmpty);
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _path), hasLength(2));
  });

  group('Pay', () {
    testPhone('sends once, says the notice, shows it bought and reads Home '
        'and "Your packages" again', (t) async {
      final gate = Completer<void>();
      final app = await _open(t, _app());
      expect(app.requestsTo('GET', _homePath), hasLength(1));
      expect(app.requestsTo('GET', _packagesPath), hasLength(1));
      await t.ensureVisible(_pay);
      await t.pumpAndSettle();
      app.adapter.hold = gate.future;
      await t.tap(_pay);
      await t.pump();
      // On its way: a second tap sends nothing, and the box waits too.
      final paying = find.widgetWithText(FilledButton, r'Pay S$955');
      await t.tap(paying, warnIfMissed: false);
      await t.pump();
      expect(t.widget<FilledButton>(paying).onPressed, isNull);
      expect(t.widget<CheckboxListTile>(_box).onChanged, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();

      expect(app.requestsTo('POST', _buyPath), hasLength(1));
      // The price the button was drawn with goes back as it came.
      expect(_sent(app), {
        'auto_renew': true,
        'shown_cents': 95500,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
      expect(find.words(_notice), findsOneWidget);
      expect(find.text('Your package is bought'), findsOneWidget);
      // And told: the button pressed is gone.
      expect(readAloud(t), contains('(told) Your package is bought, heading'));
      expect(_pay, findsNothing);
      expect(_at(app), Routes.studentPackageLink(_code));
      // Back on each, it reads again.
      await _tap(t, find.byTooltip('Back'));
      expect(app.requestsTo('GET', _packagesPath), hasLength(2));
      await _tap(t, find.byTooltip('Back'));
      expect(app.requestsTo('GET', _homePath), hasLength(2));
    });

    testPhone('with the box unticked, it is bought without renewing', (
      t,
    ) async {
      final app = await _open(t, _app());
      await _tap(t, _box);
      expect(t.widget<CheckboxListTile>(_box).value, isFalse);
      await _tap(t, _pay);
      expect(_sent(app), {
        'auto_renew': false,
        'shown_cents': 95500,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
    });

    testPhone('while HiCoach has automatic renewal off there is no box and '
        'no word of it, and it is bought without renewing', (t) async {
      final off = _link({
        'buy': {
          ..._buy,
          'auto_renew': {
            'label': 'Renew automatically',
            'hint': "Packages don't renew automatically at the moment.",
            'checked': false,
            'offered': false,
          },
        },
      });
      final app = await _open(t, _app(reply: _page(off)));
      expect(_box, findsNothing);
      expect(find.textContaining('enew'), findsNothing);
      await _tap(t, _pay);
      expect(_sent(app)['auto_renew'], isFalse);
    });

    testPhone('bought, "Book a lesson with Daniel" opens his booking screen', (
      t,
    ) async {
      final app = await _open(t, _app(reply: _page(_bought)));
      await _tap(t, find.text('Book a lesson with Daniel'));
      expect(_at(app), Routes.studentBook('daniel-reyes'));
    });

    // The card in the app; in a browser, a package's bank approval on
    // hicoach.app.
    for (final (code, message, url, button) in [
      ('card_needed', 'Add a card before you buy.', _cardUrl, 'Your card'),
      (
        'payment_owed',
        "A lesson you've had isn't paid for yet. Pay for it on Your card "
            'before you buy a package.',
        _cardUrl,
        'Your card',
      ),
      (
        'card_needs_approval',
        'Your bank wants you to approve this payment.',
        'https://hicoach.app/p/K7QM4-XP2RD?approve=1&auto_renew=1',
        openOnTheWebsite,
      ),
    ]) {
      testPhone('$code says the sentence, with a button to fix it', (t) async {
        final sharing = FakeSharing();
        final app = await _open(
          t,
          _app(
            sharing: sharing,
            reply: _paying(() => _refusal(409, code, message, url)),
          ),
        );
        await _tap(t, _pay);
        expect(find.text(message), findsOneWidget);
        // Still open, to pay again once it is fixed there.
        expect(_pay, findsOneWidget);
        expect(app.requestsTo('GET', _path), hasLength(1));
        await _tap(t, find.widgetWithText(FilledButton, button));
        if (button == openOnTheWebsite) {
          expect(sharing.opened, [Uri.parse(url)]);
        } else {
          expect(_at(app), Routes.studentCard);
          expect(sharing.opened, isEmpty);
          app.container.read(routerProvider).pop();
          await t.pumpAndSettle();
        }
        // Fixed there or not, the page starts afresh.
        expect(find.text(message), findsNothing);
      });
    }

    testPhone('a link closed meanwhile says so, and how it stands now', (
      t,
    ) async {
      const message =
          "This package can't be bought through this link any more.";
      var closed = false;
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) when closed => jsonReply(200, _closed),
            ('POST', _buyPath) => () {
              closed = true;
              return _refusal(409, 'package_link_closed', message);
            }(),
            _ => null,
          },
        ),
      );
      await _tap(t, _pay);
      expect(find.text(message), findsOneWidget);
      expect(find.text('This link has closed'), findsOneWidget);
      expect(find.text(openOnTheWebsite), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(app.requestsTo('GET', _path), hasLength(2));
    });

    testPhone('the price changed since the screen was read: the sentence, and '
        'the button says the new price', (t) async {
      const message = 'The price changed. Check the new price and try again.';
      var raised = false;
      final dearer = _link({
        'buy': {
          ..._buy,
          'shown_cents': 150000,
          'payment_line': r'S$1,500 is taken from your card now.',
          'button': r'Pay S$1,500',
        },
      });
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) when raised => jsonReply(200, dearer),
            ('POST', _buyPath) => () {
              raised = true;
              return _refusal(409, 'package_price_changed', message);
            }(),
            _ => null,
          },
        ),
      );
      await _tap(t, _pay);
      // Refused with the price she was shown; nothing was bought.
      expect(_sent(app), {
        'auto_renew': true,
        'shown_cents': 95500,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
      expect(find.text(message), findsOneWidget);
      expect(_pay, findsNothing);
      expect(app.requestsTo('GET', _path), hasLength(2));
      // The next press sends the new price.
      await _tap(t, find.widgetWithText(FilledButton, r'Pay S$1,500'));
      expect(app.requestsTo('POST', _buyPath).last.data, {
        'auto_renew': true,
        'shown_cents': 150000,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
    });

    testPhone('the credit lasts shorter since the screen was read: the '
        'sentence, the new last day, and the next press buys', (t) async {
      const message =
          'How long the credit lasts has changed, so nothing is bought yet. '
          'Check it and press again.';
      var now = '52+0';
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) when now != '52+0' => jsonReply(
              200,
              _link({
                'rows': [
                  {'label': 'Use it by', 'value': '9 Jan 2027'},
                ],
                'buy': {..._buy, 'shown': now},
              }),
            ),
            ('POST', _buyPath) when (o.data as Map)['shown'] != '4' => () {
              now = '4';
              return _refusal(409, 'shown_changed', message);
            }(),
            _ => null,
          },
        ),
      );
      await _tap(t, _pay);
      expect(_sent(app), containsPair('shown', '52+0'));
      expect(find.text(message), findsOneWidget);
      expect(find.words('9 Jan 2027'), findsOneWidget);
      await _tap(t, _pay);
      expect(
        app.requestsTo('POST', _buyPath).last.data,
        containsPair('shown', '4'),
      );
      expect(find.text('Your package is bought'), findsOneWidget);
    });

    testPhone('a server that doesn\'t say how long is sent nothing', (t) async {
      final app = await _open(
        t,
        _app(
          reply: _page(
            _link({
              'buy': {..._buy}..remove('shown'),
            }),
          ),
        ),
      );
      await _tap(t, _pay);
      expect(_sent(app), isNot(contains('shown')));
    });

    testPhone('a card turned down says the sentence and Pay stays', (t) async {
      const message =
          'Your card was declined, so nothing was bought. Change your card and '
          'try again.';
      await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('POST', _buyPath) => _refusal(
              409,
              'package_card_declined',
              message,
            ),
            _ => null,
          },
        ),
      );
      await _tap(t, _pay);
      expect(find.text(message), findsOneWidget);
      expect(find.text(openOnTheWebsite), findsNothing);
      expect(_pay, findsOneWidget);
      await _pullDown(t);
      expect(find.text(message), findsNothing);
    });

    for (final (name, answer, said) in [
      (
        'bought is told',
        () => jsonReply(200, {'notice': _notice, 'package_link': _bought}),
        _notice,
      ),
      (
        'refused is told',
        () => errorReply(409, 'refused'),
        'test message for refused',
      ),
      (
        'bought with the answer lost is read again and told',
        () => errorReply(500, 'server_error'),
        _notice,
      ),
      (
        'with credit of it left, nothing is asked over the next page',
        () => jsonReply(409, _example('package_have_some')),
        ((_example('package_have_some')['error'] as Map)['message']) as String,
      ),
    ]) {
      testPhone('left before the answer: $name', (t) async {
        var paid = false;
        final app = await _open(
          t,
          _app(
            reply: (o) {
              if (o.path == _buyPath) {
                paid = true;
                return answer();
              }
              return paid ? _page(_bought)(o) : null;
            },
          ),
        );
        await answeredAfter(
          t,
          app,
          _pay,
          () => goTo(t, app, Routes.studentAccount),
        );
        expect(app.requestsTo('POST', _buyPath), hasLength(1));
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        expect(_at(app), Routes.studentAccount);
      });
    }

    testPhone('too many tries says the sentence, and can be sent again', (
      t,
    ) async {
      const message = "That's a lot at once. Wait a minute, then try again.";
      var slow = true;
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _buyPath && slow
              ? _refusal(429, 'slow_down', message)
              : null,
        ),
      );
      await _tap(t, _pay);
      expect(find.text(message), findsOneWidget);
      slow = false;
      await _tap(t, _pay);
      expect(find.text(message), findsNothing);
      expect(find.text('Your package is bought'), findsOneWidget);
      expect(app.requestsTo('POST', _buyPath), hasLength(2));
    });

    testPhone("a link that is no longer Lisa's says it isn't found", (t) async {
      var gone = false;
      await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) when gone => errorReply(404, 'not_found'),
            ('POST', _buyPath) => () {
              gone = true;
              return errorReply(404, 'not_found');
            }(),
            _ => null,
          },
        ),
      );
      await _tap(t, _pay);
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(find.text('Renew automatically'), findsNothing);
    });

    testPhone('signed out meanwhile goes to sign-in', (t) async {
      final app = await _open(
        t,
        _app(reply: _paying(() => errorReply(401, 'unauthorized'))),
      );
      await _tap(t, _pay);
      expect(_at(app), Routes.signIn);
    });
  });

  group('blocked', () {
    testPhone('a card to add: the line, and its button opens "Your card"', (
      t,
    ) async {
      final sharing = FakeSharing();
      final app = await _open(
        t,
        _app(
          sharing: sharing,
          reply: _page(
            _blocked(
              'Packages are paid by card. Nothing is taken when you add your card.',
              button: 'Add a card to buy',
              url: _cardUrl,
            ),
          ),
        ),
      );
      expect(
        find.text(
          'Packages are paid by card. Nothing is taken when you add your card.',
        ),
        findsOneWidget,
      );
      expect(_pay, findsNothing);
      expect(_box, findsNothing);
      await _tap(t, find.widgetWithText(FilledButton, 'Add a card to buy'));
      expect(_at(app), Routes.studentCard);
      expect(sharing.opened, isEmpty);
      expect(app.requestsTo('POST', _buyPath), isEmpty);
      app.container.read(routerProvider).pop(true);
      await t.pumpAndSettle();
      expect(find.text('Your card is saved.'), findsOneWidget);
    });

    testPhone("a login HiCoach stopped: the line, and HiCoach's WhatsApp chat", (
      t,
    ) async {
      const line =
          "Your account can't book right now. Message HiCoach on WhatsApp at +65 9737 5966.";
      const chat = 'https://wa.me/6597375966';
      final sharing = FakeSharing();
      await _open(
        t,
        _app(
          sharing: sharing,
          reply: _page(_blocked(line, button: 'Message HiCoach', url: chat)),
        ),
      );
      expect(find.text(line), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      await _tap(t, find.widgetWithText(FilledButton, 'Message HiCoach'));
      expect(sharing.opened, [Uri.parse(chat)]);
    });
  });

  group('The promo code', () {
    const off = r'This package is S$915 (S$40 off with SUMMER).';
    const taken = r'S$915 is taken from your card now.';
    const renewal =
        "When your last hour is booked, we buy this package again, if Daniel's "
        'price is the same or lower. If it has gone up, or the credit then lasts shorter, we ask you first. SUMMER comes off this purchase only, so a renewal costs '
        r'the full price, S$955 today. We tell you when you have 1 hour left. '
        'You can turn this off in Your packages.';
    const lessonsOnly = 'SUMMER10 is for lessons, not packages.';
    const used = 'SUMMER has been used as many times as it allows.';
    final rowKey = find.byKey(const ValueKey('package-promo-row'));

    /// The link with [changes] to buying it and to its promo row.
    Map<String, dynamic> withCode({
      Map<String, dynamic> buy = const {},
      Map<String, dynamic> promo = const {},
    }) => _link({
      'buy': {
        ..._buy,
        ...buy,
        'promo': {..._buy['promo'] as Map<String, dynamic>, ...promo},
      },
    });

    /// The link as the API answers a code: SUMMER takes S$40 off, FREE the
    /// whole price, and any other is for lessons only.
    ResponseBody? priced(RequestOptions o) {
      if (o.method != 'GET' || o.path != _path) return null;
      return switch (o.queryParameters['promo_code']) {
        null => null,
        'SUMMER' => jsonReply(
          200,
          withCode(
            buy: {
              'auto_renew': {
                ..._buy['auto_renew'] as Map<String, dynamic>,
                'hint': renewal,
              },
              'payment_line': taken,
              'shown_cents': 91500,
              'button': r'Pay S$915',
            },
            promo: {'code': 'SUMMER', 'line': off},
          ),
        ),
        'FREE' => jsonReply(
          200,
          withCode(
            buy: {
              'payment_line': 'Nothing is taken from your card.',
              'paying_with': null,
              'card_url': null,
              'shown_cents': 0,
              'button': 'Get this package',
            },
            promo: {
              'code': 'FREE',
              'line': r'This package is S$0 (S$955 off with FREE).',
            },
          ),
        ),
        _ => jsonReply(200, withCode(promo: {'refusal': lessonsOnly})),
      };
    }

    Future<void> typeCode(WidgetTester t, String code) async {
      await _tap(t, rowKey);
      await typeIn(t, 'Promo code', code);
    }

    bool canPay(WidgetTester t, String label) =>
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, label))
            .onPressed !=
        null;

    testPhone('no row while the coach has no code for packages running', (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          reply: _page(
            _link({
              'buy': {..._buy, 'promo': null},
            }),
          ),
        ),
      );
      expect(find.text('Promo code'), findsNothing);
      await _tap(t, _pay);
      expect(_sent(app), {
        'auto_renew': true,
        'shown_cents': 95500,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
    });

    testPhone('a code typed is asked about once the typing stops; the price '
        'with it shows before Pay, which sends it', (t) async {
      final app = await _open(t, _app(reply: priced));
      // Shut until tapped, saying "Add".
      expect(find.text('Add'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await typeCode(t, 'summer');
      expect(
        find.text(
          'Type a code Daniel gave you. What it takes off shows before you '
          'pay.',
        ),
        findsOneWidget,
      );
      // In capitals as typed: in the box and on the row.
      expect(find.text('SUMMER'), findsNWidgets(2));
      // Not asked yet, and Pay waits for the answer.
      expect(app.requestsTo('GET', _path), hasLength(1));
      expect(canPay(t, r'Pay S$955'), isFalse);
      await pause(t);
      final asked = app.requestsTo('GET', _path);
      expect(asked, hasLength(2));
      expect(asked.last.queryParameters['promo_code'], 'SUMMER');
      expect(find.text('$off $taken'), findsOneWidget);
      expect(find.text(renewal), findsOneWidget);
      expect(_pay, findsNothing);
      expect(canPay(t, r'Pay S$915'), isTrue);

      await _tap(t, find.widgetWithText(FilledButton, r'Pay S$915'));
      expect(_sent(app), {
        'auto_renew': true,
        'promo_code': 'SUMMER',
        'shown_cents': 91500,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
      expect(find.text('Your package is bought'), findsOneWidget);
    });

    testPhone('the price before the code, answered after the one with it, '
        'does not come back', (t) async {
      final late = Completer<void>();
      final base = _app(reply: priced).adapter.reply;
      var reads = 0;
      await _open(
        t,
        TestApp(
          token: 'tok',
          overrides: [cardFormProvider.overrideWithValue(null)],
          reply: (o) async {
            if (o.method == 'GET' && o.path == _path && ++reads == 2) {
              await late.future;
            }
            return base(o);
          },
        ),
      );
      await _tap(t, rowKey);
      // The wheel of a pull-down never settles.
      Future<void> twoSeconds() async {
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      await t.fling(find.text('Use it by'), const Offset(0, 900), 1500);
      await twoSeconds();
      await typeIn(t, 'Promo code', 'SUMMER');
      await twoSeconds();
      expect(reads, greaterThan(2));
      expect(canPay(t, r'Pay S$915'), isTrue);
      late.complete();
      await t.pumpAndSettle();
      expect(_pay, findsNothing);
      expect(canPay(t, r'Pay S$915'), isTrue);
    });

    testPhone('a code typed bit by bit is asked about once', (t) async {
      final app = await _open(t, _app(reply: priced));
      await typeCode(t, 'su');
      await t.pump(const Duration(milliseconds: 300));
      await typeIn(t, 'Promo code', 'sum');
      await t.pump(const Duration(milliseconds: 300));
      await typeIn(t, 'Promo code', 'summer');
      await pause(t);
      expect(
        [
          for (final asked in app.requestsTo('GET', _path))
            asked.queryParameters['promo_code'],
        ],
        [null, 'SUMMER'],
      );
    });

    testPhone('a code typed over before its price came: the price shown and '
        'Pay wait for the newer one', (t) async {
      final app = await _open(t, _app(reply: priced));
      final answers = {'SUMMER': Completer<void>(), 'FREE': Completer<void>()};
      final reply = app.adapter.reply;
      app.adapter.reply = (o) async {
        await answers[o.queryParameters['promo_code']]?.future;
        return reply(o);
      };
      await typeCode(t, 'summer');
      await pause(t);
      await typeIn(t, 'Promo code', 'free');
      await pause(t);
      answers['SUMMER']!.complete();
      await t.pumpAndSettle();
      expect(find.text('$off $taken'), findsNothing);
      expect(canPay(t, r'Pay S$955'), isFalse);
      answers['FREE']!.complete();
      await t.pumpAndSettle();
      expect(canPay(t, 'Get this package'), isTrue);
    });

    testPhone("a link that is no longer Lisa's by the time a code is typed "
        "says it isn't found", (t) async {
      var gone = false;
      await _open(
        t,
        _app(
          reply: (o) => gone && o.path == _path
              ? errorReply(404, 'not_found')
              : priced(o),
        ),
      );
      gone = true;
      await typeCode(t, 'summer');
      await pause(t);
      await t.pumpAndSettle();
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(find.text("Couldn't load the price."), findsNothing);
    });

    testPhone('the box waits while Pay is on its way', (t) async {
      final app = await _open(t, _app(reply: priced));
      await typeCode(t, 'summer');
      await pause(t);
      final pay = find.widgetWithText(FilledButton, r'Pay S$915');
      await t.ensureVisible(pay);
      final answer = slow(app);
      await t.tap(pay);
      await t.pump();
      expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      answer();
      await t.pumpAndSettle();
    });

    testPhone('Pay refused over the code when the coach has none running any '
        'more: the sentence is still said', (t) async {
      var ended = false;
      await _open(
        t,
        _app(
          reply: (o) {
            if (o.path == _buyPath) {
              ended = true;
              return _refusal(422, 'promo_code', used);
            }
            return ended
                ? _page(
                    _link({
                      'buy': {..._buy, 'promo': null},
                    }),
                  )(o)
                : priced(o);
          },
        ),
      );
      await typeCode(t, 'summer');
      await pause(t);
      await _tap(t, find.widgetWithText(FilledButton, r'Pay S$915'));
      expect(find.text('Promo code'), findsNothing);
      expect(find.text(used), findsOneWidget);
    });

    testPhone('a code taken out again is asked about without it, and the '
        'price goes back', (t) async {
      final app = await _open(t, _app(reply: priced));
      await typeCode(t, 'summer');
      await pause(t);
      await typeIn(t, 'Promo code', ' ');
      await pause(t);
      expect(
        app.requestsTo('GET', _path).last.queryParameters,
        isNot(contains('promo_code')),
      );
      expect(
        find.text(
          r'S$955 is taken from your card now for 10 hours of tennis with Daniel.',
        ),
        findsOneWidget,
      );
      await _tap(t, _pay);
      expect(_sent(app), {
        'auto_renew': true,
        'shown_cents': 95500,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
    });

    testPhone("a code that can't be used: the API's sentence is under the "
        'box and the price stays', (t) async {
      await _open(t, _app(reply: priced));
      await typeCode(t, 'summer10');
      await pause(t);
      expect(find.text(lessonsOnly), findsOneWidget);
      expect(
        find.text(
          r'S$955 is taken from your card now for 10 hours of tennis with Daniel.',
        ),
        findsOneWidget,
      );
      expect(canPay(t, r'Pay S$955'), isTrue);
    });

    testPhone('a code that takes the whole price: no card line, and the '
        'button gets the package', (t) async {
      final app = await _open(t, _app(reply: priced));
      await typeCode(t, 'free');
      await pause(t);
      expect(
        find.text(
          r'This package is S$0 (S$955 off with FREE). Nothing is taken from '
          'your card.',
        ),
        findsOneWidget,
      );
      expect(find.text('Paying with Visa ending 4242'), findsNothing);
      expect(find.text('Change'), findsNothing);
      await _tap(t, find.widgetWithText(FilledButton, 'Get this package'));
      expect(_sent(app), {
        'auto_renew': true,
        'promo_code': 'FREE',
        'shown_cents': 0,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
      expect(find.text('Your package is bought'), findsOneWidget);
    });

    testPhone('Pay refused over the code: the sentence is under the box, '
        'once, and the link is read again with the code', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) =>
              _paying(() => _refusal(422, 'promo_code', used))(o) ?? priced(o),
        ),
      );
      await typeCode(t, 'summer');
      await pause(t);
      // Shut again, so the refusal has to open it.
      await _tap(t, rowKey);
      expect(find.byType(TextField), findsNothing);
      await _tap(t, find.widgetWithText(FilledButton, r'Pay S$915'));
      expect(find.text(used), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Your package is bought'), findsNothing);
      final asked = app.requestsTo('GET', _path);
      expect(asked, hasLength(3));
      expect(asked.last.queryParameters['promo_code'], 'SUMMER');
      // Typed over, the sentence goes.
      await typeIn(t, 'Promo code', 'SUMME');
      expect(find.text(used), findsNothing);
      await pause(t);
    });

    testPhone('back from "Your card" the link is read again with the code', (
      t,
    ) async {
      final app = await _open(t, _app(reply: priced));
      await typeCode(t, 'summer');
      await pause(t);
      await _tap(t, find.widgetWithText(TextButton, 'Change'));
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      final asked = app.requestsTo('GET', _path);
      expect(asked, hasLength(3));
      expect(asked.last.queryParameters['promo_code'], 'SUMMER');
      expect(find.widgetWithText(FilledButton, r'Pay S$915'), findsOneWidget);
    });

    testPhone("when the price can't be read, it says so, Pay waits and "
        '"Try again" asks again', (t) async {
      var fail = true;
      final app = await _open(
        t,
        _app(
          reply: (o) =>
              o.path == _path && o.queryParameters['promo_code'] != null && fail
              ? errorReply(500, 'server_error')
              : priced(o),
        ),
      );
      await typeCode(t, 'summer');
      await pause(t);
      expect(find.text("Couldn't load the price."), findsOneWidget);
      expect(
        find.text(
          r'S$955 is taken from your card now for 10 hours of tennis with Daniel.',
        ),
        findsNothing,
      );
      expect(canPay(t, r'Pay S$955'), isFalse);
      fail = false;
      await _tap(t, find.widgetWithText(TextButton, 'Try again'));
      expect(find.text("Couldn't load the price."), findsNothing);
      expect(find.text('$off $taken'), findsOneWidget);
      expect(canPay(t, r'Pay S$915'), isTrue);
      expect(app.requestsTo('POST', _buyPath), isEmpty);

      // Pulling the page down asks again too.
      fail = true;
      await typeIn(t, 'Promo code', 'free');
      await pause(t);
      expect(find.text("Couldn't load the price."), findsOneWidget);
      fail = false;
      await _pullDown(t);
      expect(find.text("Couldn't load the price."), findsNothing);
      expect(canPay(t, 'Get this package'), isTrue);
    });

    testPhone('the row is a named 48px button that says whether it is open, '
        'and the box is named', (t) async {
      final handle = t.ensureSemantics();
      await _open(t, _app(reply: priced));
      expect(
        t.getSemantics(rowKey),
        matchesSemantics(
          label: 'Promo code, Add',
          isButton: true,
          hasExpandedState: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      expect(t.getSize(rowKey).height, greaterThanOrEqualTo(48));
      await typeCode(t, 'summer10');
      await pause(t);
      expect(
        t.getSemantics(rowKey),
        matchesSemantics(
          label: 'Promo code, SUMMER10',
          isButton: true,
          hasExpandedState: true,
          isExpanded: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      // The box is named, and why the code can't be used is read with it.
      expect(
        t.getSemantics(find.byType(EditableText)),
        isSemantics(isTextField: true, label: 'Promo code', value: 'SUMMER10'),
      );
      expect(t.getSize(field('Promo code')).height, greaterThanOrEqualTo(48));
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    for (final text in [1.0, 2.0]) {
      testAt(
        "why a code can't be used is under its box, over the keyboard",
        const Size(390, 844),
        text,
        (t) async {
          await t.runAsync(loadAppFonts);
          await _open(t, _app(reply: priced));
          await typeCode(t, 'summer10');
          t.view.viewInsets = const FakeViewPadding(bottom: 336);
          await t.pumpAndSettle();
          await pause(t);
          final said = t.getRect(find.text(lessonsOnly));
          expect(said.top, greaterThanOrEqualTo(0));
          expect(said.bottom, lessThanOrEqualTo(844 - 336));
          expect(find.text(lessonsOnly).hitTestable(), findsOneWidget);
          expect(t.takeAnnouncements().map((a) => a.message), [lessonsOnly]);
          expect(t.takeException(), isNull);
        },
      );
    }

    testPhone('fits a 320px phone at 2x text, shut, open and refused', (
      t,
    ) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(t, _app(reply: priced));
      await t.ensureVisible(rowKey);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getRect(rowKey).right, lessThanOrEqualTo(320));
      await typeCode(t, 'summer10');
      await pause(t);
      expect(find.text(lessonsOnly), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(t.getRect(field('Promo code')).right, lessThanOrEqualTo(320));
      await typeIn(t, 'Promo code', 'summer');
      await pause(t);
      await t.ensureVisible(find.text('$off $taken'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getRect(find.text('$off $taken')).right, lessThanOrEqualTo(320));
      final pay = find.widgetWithText(FilledButton, r'Pay S$915');
      await t.ensureVisible(pay);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getRect(pay).right, lessThanOrEqualTo(320));
    }, size: const Size(320, 640));
  });

  testPhone('a closed link says how it stands, with nothing to buy', (t) async {
    await _open(t, _app(reply: _page(_closed)));
    expect(find.text('This link has closed'), findsOneWidget);
    expect(
      find.text("Ask Daniel for a new link if you'd like to buy a package."),
      findsOneWidget,
    );
    expect(find.byType(FilledButton), findsNothing);
    expect(_box, findsNothing);
  });

  testPhone("a link that isn't Lisa's says it isn't found", (t) async {
    await _open(
      t,
      _app(reply: (o) => o.path == _path ? errorReply(404, 'not_found') : null),
    );
    expect(find.text('test message for not_found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Go to your lessons'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testPhone('waits, then shows it', (t) async {
    final gate = Completer<void>();
    final app = _app();
    await app.pump(t);
    app.adapter.hold = gate.future;
    unawaited(
      app.container.read(routerProvider).push(Routes.studentPackageLink(_code)),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(_pay, findsOneWidget);
  });

  testPhone('can try again when it fails', (t) async {
    var fail = true;
    await _open(
      t,
      _app(
        reply: (o) =>
            o.path == _path && fail ? errorReply(500, 'server_error') : null,
      ),
    );
    expect(find.text("Couldn't load this package."), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(_pay, findsOneWidget);
  });

  testPhone('the title, the box and Pay are named', (t) async {
    final handle = t.ensureSemantics();
    await _open(t, _app());
    expect(
      t.getSemantics(find.text('10 hours of tennis')),
      matchesSemantics(
        label: '10 hours of tennis',
        isHeader: true,
        namesRoute: true,
        isLiveRegion: true,
      ),
    );
    // The words and the tick are one node.
    expect(
      t.getSemantics(find.text('Renew automatically')),
      matchesSemantics(
        label: 'Renew automatically',
        hasCheckedState: true,
        isChecked: true,
        hasSelectedState: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    expect(
      t.getSemantics(_pay),
      matchesSemantics(
        label: r'Pay S$955',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    expect(t.getSize(_box).height, greaterThanOrEqualTo(48));
    for (final tap in [_pay, find.widgetWithText(TextButton, 'Change')]) {
      expect(t.getSize(tap).height, greaterThanOrEqualTo(44));
    }
    expect(find.bySemanticsLabel('Change your card'), findsOneWidget);
    // Read out by itself when a code changes it.
    final price = find.textContaining('is taken from your card now');
    expect(
      t.getSemantics(price),
      isSemantics(label: t.widget<Text>(price).data, isLiveRegion: true),
    );
    handle.dispose();
  });

  testPhone('fits a 390px phone at 2x text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(t, _app());
    expect(t.takeException(), isNull);
    await t.ensureVisible(_pay);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(t.getRect(_pay).right, lessThanOrEqualTo(390));
    expect(t.getRect(find.text('Change')).right, lessThanOrEqualTo(390));
  }, size: const Size(390, 844));

  testPhone('with reduce motion the spinner stands still', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final gate = Completer<void>();
    final app = await _open(t, _app());
    await t.ensureVisible(_pay);
    await t.pumpAndSettle();
    app.adapter.hold = gate.future;
    await t.tap(_pay);
    // Settles while the answer is on its way: nothing turns.
    await t.pumpAndSettle();
    final spinner = t.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(spinner.value, isNotNull);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
  });

  // Joshua, 25 Dec 2026 (M257): nobody buys credit twice by accident.
  group('credit of the package left', () {
    final asked = _example('package_have_some');
    final another = find.widgetWithText(FilledButton, r'Buy another for S$955');
    ResponseBody? asks(RequestOptions o) =>
        o.path == _buyPath && (o.data as Map)['have_minutes'] == null
        ? jsonReply(409, asked)
        : null;

    testPhone('Pay asks first; "Buy another" sends the same with what they '
        'were told they have', (t) async {
      final app = await _open(t, _app(reply: asks));
      await _tap(t, _box);
      await _tap(t, _pay);
      expect(find.text('Buy another?'), findsOneWidget);
      expect(
        find.text(
          'You still have 7 h of this package. It expires on 11 Dec 2027. '
          'Nothing has been taken.',
        ),
        findsOneWidget,
      );
      expect(app.requestsTo('POST', _buyPath), hasLength(1));

      await _tap(t, another);
      expect(app.requestsTo('POST', _buyPath).last.data, {
        'auto_renew': false,
        'shown_cents': 95500,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'have_minutes': 420,
        'latest_purchase': '00000000-0000-4000-8000-000000000071',
      });
      expect(find.text('Your package is bought'), findsOneWidget);
    });

    testPhone('"Not now" buys nothing, reads the page again, and Pay asks '
        'again', (t) async {
      final app = await _open(t, _app(reply: asks));
      await _tap(t, _pay);
      await _tap(t, find.widgetWithText(TextButton, 'Not now'));
      expect(another, findsNothing);
      expect(app.requestsTo('GET', _path), hasLength(2));
      // It goes on following what changes elsewhere.
      app.container.invalidate(changedElsewhereProvider);
      await t.pumpAndSettle();
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _path), hasLength(3));
      await _tap(t, _pay);
      expect(another, findsOneWidget);
      expect(app.requestsTo('POST', _buyPath), hasLength(2));
    });

    // Bought on a laptop meanwhile, and lessons use all of it (M258): nothing
    // on the page read again tells them, so Pay says what they first saw.
    testPhone('a page read again by itself still counts as opened before', (
      t,
    ) async {
      var reads = 0;
      final app = await _open(
        t,
        _app(
          reply: (o) {
            if (o.method != 'GET' || o.path != _path) return asks(o);
            final page = _link();
            if (reads++ > 0) {
              (page['buy'] as Map<String, dynamic>)['latest_purchase'] = 'new';
            }
            return jsonReply(200, page);
          },
        ),
      );
      app.container.invalidate(changedElsewhereProvider);
      await t.pumpAndSettle();
      app.container.invalidate(packageLinkProvider(_code));
      await t.pumpAndSettle();
      expect(reads, greaterThan(2));
      await _tap(t, _pay);
      Object? sent() =>
          (app.requestsTo('POST', _buyPath).last.data
              as Map)['latest_purchase'];
      expect(sent(), 'none');

      // The question told them of it.
      await _tap(t, find.widgetWithText(TextButton, 'Not now'));
      await _tap(t, _pay);
      expect(sent(), '00000000-0000-4000-8000-000000000071');
    });

    testPhone('more left by the time of the yes: it is asked again', (t) async {
      final more = _example('package_have_some');
      final question =
          (more['error'] as Map<String, dynamic>)['another']
              as Map<String, dynamic>;
      question['line'] = 'You still have 17 h of this package.';
      question['have_minutes'] = 1020;
      final app = await _open(
        t,
        _app(
          reply: (o) =>
              asks(o) ??
              (o.path == _buyPath && (o.data as Map)['have_minutes'] == 420
                  ? jsonReply(409, more)
                  : null),
        ),
      );
      await _tap(t, _pay);
      await _tap(t, another);
      expect(find.text('You still have 17 h of this package.'), findsOneWidget);
      await _tap(t, another);
      expect(
        (app.requestsTo('POST', _buyPath).last.data as Map)['have_minutes'],
        1020,
      );
      expect(find.text('Your package is bought'), findsOneWidget);
    });

    testPhone('the bank then wants to approve it: the yes goes with it', (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          form: FakeCardForm(),
          reply: (o) =>
              asks(o) ??
              switch (o.path) {
                _buyPath => jsonReply(409, _example('package_needs_approval')),
                '$_path/setup' => jsonReply(200, _example('payment_setup')),
                '$_path/pay' => jsonReply(200, {
                  'notice': _notice,
                  'package_link': _bought,
                }),
                _ => null,
              },
        ),
      );
      await _tap(t, _pay);
      await _tap(t, another);
      await _tap(
        t,
        find.widgetWithText(FilledButton, 'Approve with your bank'),
      );
      expect(
        app.requestsTo('POST', '$_path/setup').single.data,
        app.requestsTo('POST', _buyPath).last.data,
      );
      expect(find.text('Your package is bought'), findsOneWidget);
    });

    testWidgets('fits a small phone with large text', (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await _open(t, _app(reply: asks));
      await _tap(t, _pay);
      await t.ensureVisible(another);
      expect(t.getSize(another).height, greaterThanOrEqualTo(48));
      expect(t.takeException(), isNull);
    });
  });

  group("the bank's approval", () {
    final needed = _example('package_needs_approval');
    final step =
        (needed['error'] as Map<String, dynamic>)['approve']
            as Map<String, dynamic>;
    final setup = readExample('student_payment_setup')! as Map<String, dynamic>;
    final intentId = (setup['session'] as Map<String, dynamic>)['intent_id'];
    final line = step['line'] as String;
    final approve = find.widgetWithText(FilledButton, 'Approve with your bank');

    /// The bank asks for approval at Pay; [setUp] and [pay] answer the step.
    ResponseBody? Function(RequestOptions) bank({
      ResponseBody Function()? setUp,
      ResponseBody Function()? pay,
      ResponseBody Function()? page,
    }) =>
        (o) => switch ((o.method, o.path)) {
          ('GET', _path) => page?.call(),
          ('POST', _buyPath) => jsonReply(409, needed),
          ('POST', '$_path/setup') => setUp?.call() ?? jsonReply(200, setup),
          ('POST', '$_path/pay') =>
            pay?.call() ??
                jsonReply(200, {'notice': _notice, 'package_link': _bought}),
          _ => null,
        };

    testPhone('takes the buying box\'s place, opens Airwallex\'s screen with '
        'what Pay sent, then shows the package bought', (t) async {
      final form = FakeCardForm();
      final sharing = FakeSharing();
      final app = await _open(
        t,
        _app(form: form, sharing: sharing, reply: bank()),
      );
      await _tap(t, _box);
      await _tap(t, _pay);
      expect(find.text(line), findsOneWidget);
      expect(find.text(step['facts_line'] as String), findsOneWidget);
      expect(_pay, findsNothing);
      expect(_box, findsNothing);
      expect(form.sessions, isEmpty);

      await _tap(t, approve);
      expect(app.requestsTo('POST', '$_path/setup').single.data, {
        'auto_renew': false,
        'shown_cents': 95500,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
      expect(form.sessions.single.kind, 'payment');
      expect(form.sessions.single.autoCapture, isFalse);
      expect(app.requestsTo('POST', '$_path/pay').single.data, {
        'intent_id': intentId,
      });
      expect(find.words('Your package is bought'), findsOneWidget);
      expect(find.words(_notice), findsOneWidget);
      expect(find.text(line), findsNothing);
      expect(sharing.opened, isEmpty);
      await _tap(t, find.byTooltip('Back'));
      expect(app.requestsTo('GET', _packagesPath), hasLength(2));
    });

    testPhone('closed halfway, nothing is sent and it can be opened again', (
      t,
    ) async {
      final form = FakeCardForm(end: CardFormEnd.closed);
      final app = await _open(t, _app(form: form, reply: bank()));
      await _tap(t, _pay);
      await _tap(t, approve);
      expect(app.requestsTo('POST', '$_path/pay'), isEmpty);
      form.end = CardFormEnd.finished;
      await _tap(t, approve);
      expect(app.requestsTo('POST', '$_path/setup'), hasLength(2));
      expect(find.text('Your package is bought'), findsOneWidget);
    });

    testPhone('opening says so, and a double tap opens one screen', (t) async {
      final form = FakeCardForm()..hold = Completer<void>();
      final app = await _open(t, _app(form: form, reply: bank()));
      await _tap(t, _pay);
      await _tap(t, approve);
      final opening = find.widgetWithText(
        FilledButton,
        'Opening the payment form',
      );
      expect(t.widget<FilledButton>(opening).onPressed, isNull);
      await t.tap(opening, warnIfMissed: false);
      // Nor can it be put aside or pulled away while the bank is asked.
      await _tap(t, find.widgetWithText(TextButton, 'Not now'));
      await _pullDown(t);
      expect(opening, findsOneWidget);
      // Airwallex is done, and the server checks the payment.
      final answer = slow(app);
      form.hold!.complete();
      await t.pump();
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      answer();
      await t.pumpAndSettle();
      expect(form.sessions, hasLength(1));
      expect(app.requestsTo('POST', '$_path/setup'), hasLength(1));
      expect(app.requestsTo('POST', '$_path/pay'), hasLength(1));
    });

    testPhone('"Not now" goes back to Pay, with nothing sent', (t) async {
      final app = await _open(t, _app(form: FakeCardForm(), reply: bank()));
      await _tap(t, _box);
      await _tap(t, _pay);
      await _tap(t, find.widgetWithText(TextButton, 'Not now'));
      expect(_pay, findsOneWidget);
      expect(t.widget<CheckboxListTile>(_box).value, isFalse);
      expect(approve, findsNothing);
      expect(app.requestsTo('POST', '$_path/setup'), isEmpty);
    });

    testPhone('nothing left to approve: the package shows as bought and no '
        'screen opens', (t) async {
      final form = FakeCardForm();
      await _open(
        t,
        _app(
          form: form,
          reply: bank(
            setUp: () =>
                jsonReply(200, {'notice': _notice, 'package_link': _bought}),
          ),
        ),
      );
      await _tap(t, _pay);
      await _tap(t, approve);
      expect(form.sessions, isEmpty);
      expect(find.text('Your package is bought'), findsOneWidget);
    });

    testPhone('the bank saying no is said in the step, to try again', (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          form: FakeCardForm(),
          reply: bank(
            pay: () =>
                _refusal(409, 'payment_not_approved', "It wasn't approved."),
          ),
        ),
      );
      await _tap(t, _pay);
      await _tap(t, approve);
      final said = find.text("It wasn't approved.");
      expect(said, findsOneWidget);
      expect(approve, findsOneWidget);
      expect(_pay, findsNothing);
      // The bank was asked, so how the package stands is read again.
      expect(app.requestsTo('GET', _path), hasLength(2));

      // Trying again, or starting over, it isn't said until the bank says it
      // again.
      await t.ensureVisible(approve);
      final answer = slow(app);
      await t.tap(approve);
      await t.pump();
      expect(said, findsNothing);
      answer();
      await t.pumpAndSettle();
      expect(said, findsOneWidget);
      await _tap(t, find.widgetWithText(TextButton, 'Not now'));
      await _tap(t, _pay);
      expect(approve, findsOneWidget);
      expect(said, findsNothing);
    });

    testPhone('a screen reader is told what the bank wants as its step comes', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await _open(t, _app(form: FakeCardForm(), reply: bank()));
      await _tap(t, _pay);
      expect(
        t.getSemantics(find.text(line)),
        isSemantics(label: line, isLiveRegion: true),
      );
      semantics.dispose();
    });

    testPhone("left while Airwallex's screen was open: bought with the answer "
        'lost, or not approved, is told', (t) async {
      for (final (paid, answer, said) in [
        (true, () => errorReply(500, 'server_error'), _notice),
        (
          false,
          () => _refusal(409, 'payment_not_approved', "It wasn't approved."),
          "It wasn't approved.",
        ),
      ]) {
        var asked = false;
        final form = FakeCardForm()..hold = Completer<void>();
        final app = await _open(
          t,
          _app(
            form: form,
            reply: bank(
              pay: () {
                asked = true;
                return answer();
              },
              page: () => jsonReply(200, asked && paid ? _bought : _link()),
            ),
          ),
        );
        await _tap(t, _pay);
        await _tap(t, approve);
        app.container.read(routerProvider).go(Routes.studentHome);
        await t.pumpAndSettle();
        form.hold!.complete();
        await t.pumpAndSettle();
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
        expect(_at(app), Routes.studentHome);
      }
    });

    testPhone('Airwallex\'s screen failing says its sentence, or the '
        'server\'s without one', (t) async {
      final form = FakeCardForm(
        error: const CardFormFailed('Your card number is incomplete.'),
      );
      final app = await _open(t, _app(form: form, reply: bank()));
      await _tap(t, _pay);
      await _tap(t, approve);
      expect(find.text('Your card number is incomplete.'), findsOneWidget);
      form.error = const CardFormFailed(null);
      await _tap(t, approve);
      expect(find.text(step['failed_line'] as String), findsOneWidget);
      expect(app.requestsTo('POST', '$_path/pay'), isEmpty);
    });

    testPhone('a price that changed goes back to the buying box, which reads '
        'the new price', (t) async {
      final form = FakeCardForm();
      var price = r'Pay S$955';
      await _open(
        t,
        _app(
          form: form,
          reply: bank(
            setUp: () {
              price = r'Pay S$990';
              return _refusal(409, 'package_price_changed', 'It changed.');
            },
            page: () => jsonReply(
              200,
              _link({
                'buy': {..._buy, 'button': price},
              }),
            ),
          ),
        ),
      );
      await _tap(t, _pay);
      await _tap(t, approve);
      expect(form.sessions, isEmpty);
      expect(find.text('It changed.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, r'Pay S$990'), findsOneWidget);
      expect(approve, findsNothing);
    });

    testPhone('the last answer lost: the package is read again, and shows as '
        'bought', (t) async {
      var paid = false;
      await _open(
        t,
        _app(
          form: FakeCardForm(),
          reply: bank(
            pay: () {
              paid = true;
              return errorReply(500, 'server_error');
            },
            page: () => jsonReply(200, paid ? _bought : _link()),
          ),
        ),
      );
      await _tap(t, _pay);
      await _tap(t, approve);
      expect(find.text('Your package is bought'), findsOneWidget);
      expect(approve, findsNothing);
    });

    testPhone('another package opened over it shows its own Pay, never this '
        "one's step", (t) async {
      const other = 'AB12C-D34EF';
      final app = _app(
        form: FakeCardForm(),
        reply: (o) => o.path == '/api/v1/student/package_links/$other'
            ? jsonReply(
                200,
                _link({
                  'title': '5 hours of golf with Mei',
                  'buy': {..._buy, 'button': r'Pay S$500'},
                }),
              )
            : bank()(o),
      );
      await app.pump(t);
      // As a tapped push opens them.
      app.container.read(routerProvider).go(Routes.studentPackageLink(_code));
      await t.pumpAndSettle();
      await _tap(t, _pay);
      expect(approve, findsOneWidget);
      app.container.read(routerProvider).go(Routes.studentPackageLink(other));
      await t.pumpAndSettle();
      expect(find.text('5 hours of golf with Mei'), findsOneWidget);
      expect(approve, findsNothing);
      expect(find.text(line), findsNothing);
      expect(find.widgetWithText(FilledButton, r'Pay S$500'), findsOneWidget);
    });

    testPhone('left while the form was opening, no form opens over the next '
        'page', (t) async {
      final form = FakeCardForm();
      final app = await _open(t, _app(form: form, reply: bank()));
      await _tap(t, _pay);
      final gate = Completer<void>();
      app.adapter.hold = gate.future;
      await t.ensureVisible(approve);
      await t.tap(approve);
      await t.pump();
      app.container.read(routerProvider).pop();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '$_path/setup'), hasLength(1));
      expect(form.sessions, isEmpty);
      expect(app.requestsTo('POST', '$_path/pay'), isEmpty);
    });

    testPhone("left while Airwallex's screen was open, the payment is still "
        'finished', (t) async {
      final form = FakeCardForm()..hold = Completer<void>();
      final app = await _open(t, _app(form: form, reply: bank()));
      await _tap(t, _pay);
      await _tap(t, approve);
      app.container.read(routerProvider).go(Routes.studentHome);
      await t.pumpAndSettle();
      form.hold!.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '$_path/pay').single.data, {
        'intent_id': intentId,
      });
      expect(find.text(_notice), findsOneWidget);
    });

    testPhone('pulled to refresh, it goes back to Pay at the price read now', (
      t,
    ) async {
      var price = r'Pay S$955';
      final app = await _open(
        t,
        _app(
          form: FakeCardForm(),
          reply: bank(
            page: () => jsonReply(
              200,
              _link({
                'buy': {..._buy, 'button': price},
              }),
            ),
          ),
        ),
      );
      await _tap(t, _pay);
      price = r'Pay S$990';
      await t.drag(find.byType(Scrollable).first, const Offset(0, 400));
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _path), hasLength(2));
      expect(approve, findsNothing);
      expect(find.widgetWithText(FilledButton, r'Pay S$990'), findsOneWidget);
    });

    for (final (status, code) in [
      (409, 'card_not_singapore'),
      (429, 'slow_down'),
      (503, 'card_hold_unavailable'),
    ]) {
      testPhone('$code is said in the step, to try again', (t) async {
        await _open(
          t,
          _app(
            form: FakeCardForm(),
            reply: bank(pay: () => _refusal(status, code, 'Said by the API.')),
          ),
        );
        await _tap(t, _pay);
        await _tap(t, approve);
        expect(find.text('Said by the API.'), findsOneWidget);
        expect(approve, findsOneWidget);
      });
    }

    testPhone('the promo code Pay was pressed with goes along; refused, it is '
        'said under its box', (t) async {
      final app = await _open(
        t,
        _app(
          form: FakeCardForm(),
          reply: bank(
            setUp: () => _refusal(422, 'promo_code', 'That code has ended.'),
          ),
        ),
      );
      await _tap(t, find.byKey(const ValueKey('package-promo-row')));
      await typeIn(t, 'Promo code', 'RALLY10');
      await pause(t);
      await t.pumpAndSettle();
      await _tap(t, _pay);
      await _tap(t, approve);
      expect(
        app.requestsTo('POST', '$_path/setup').single.data,
        containsPair('promo_code', 'RALLY10'),
      );
      expect(find.text('That code has ended.'), findsOneWidget);
      expect(approve, findsNothing);
      expect(_pay, findsOneWidget);
    });

    testPhone(
      'in a browser, which has no form, the step stays on hicoach.app',
      (t) async {
        final sharing = FakeSharing();
        await _open(t, _app(sharing: sharing, reply: bank()));
        await _tap(t, _pay);
        expect(approve, findsNothing);
        await _tap(t, find.widgetWithText(FilledButton, openOnTheWebsite));
        expect(sharing.opened, [
          Uri.parse(
            (needed['error'] as Map<String, dynamic>)['web_url'] as String,
          ),
        ]);
      },
    );

    testWidgets('fits a small phone with large text', (t) async {
      t.view.physicalSize = const Size(320, 900);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(t, _app(form: FakeCardForm(), reply: bank()));
      await _tap(t, _pay);
      await t.ensureVisible(approve);
      expect(t.takeException(), isNull);
      expect(t.getSize(approve).height, greaterThanOrEqualTo(48));
    });
  });

  testPhone('Pay whose answer was lost is read again: bought, not asked for '
      'once more', (t) async {
    var paid = false;
    final app = await _open(
      t,
      _app(
        reply: (o) {
          if (o.method == 'POST' && o.path == _buyPath) {
            paid = true;
            return offline(o);
          }
          return paid ? _page(_bought)(o) : null;
        },
      ),
    );
    final packages = app.requestsTo('GET', _packagesPath).length;
    final home = app.requestsTo('GET', _homePath).length;
    await _tap(t, _pay);
    expect(find.text('Your package is bought'), findsOneWidget);
    expect(_pay, findsNothing);
    expect(find.textContaining('Could not reach HiCoach'), findsNothing);
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _packagesPath).length, greaterThan(packages));
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _homePath).length, greaterThan(home));
  });

  testPhone('Pay with no connection at all says so, and can be pressed again', (
    t,
  ) async {
    var down = false;
    await _open(t, _app(reply: (o) => down ? offline(o) : null));
    down = true;
    await _tap(t, _pay);
    expect(find.textContaining('Could not reach HiCoach'), findsOneWidget);
    expect(t.widget<FilledButton>(_pay).onPressed, isNotNull);
  });
}
