import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/student_side/card_form.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;
import '../support/slow_answer.dart';
import 'student_side/student_card_test.dart' show FakeCardForm;

// Someone who leaves a card, payment or package screen before the answer: what
// they confirmed is sent once, and what came of it is said over the page they
// are on, so nobody thinks a payment went through that didn't.

const _side = '/api/v1/student';
const _card = '$_side/card';
const _lessonId = '00000000-0000-4000-8000-000000000310';
const _payment = '$_side/payments/lessons/$_lessonId';
const _code = 'K7QM4-XP2RD';
const _link = '$_side/package_links/$_code';
const _packages = '$_side/packages';
const _bank = '/api/v1/coach/bank_account';

final _refused = find.text('test message for refused');

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

Map<String, dynamic> get _bought => {
  ..._example('package_link'),
  'state': 'bought',
  'title': 'Your package is bought',
  'intro': 'You now have 10 h of tennis credit.',
  'buy': null,
  'book_button': 'Book a lesson with Daniel',
};

/// Lisa's phone, signed in. [writes] answers what is sent, by its path; what
/// isn't there is refused. [reads] answers a page in place of its example.
TestApp _app(
  FakeCardForm form, {
  Map<String, ResponseBody Function()> writes = const {},
  Map<String, Map<String, dynamic> Function()> reads = const {},
}) => TestApp(
  token: 'tok',
  overrides: [cardFormProvider.overrideWithValue(form)],
  reply: (o) {
    if (o.method != 'GET') {
      return writes[o.path]?.call() ?? errorReply(409, 'refused');
    }
    final json =
        reads[o.path]?.call() ??
        switch (o.path) {
          '/api/v1/me' => {
            'user': userJson(sides: ['student']),
          },
          '$_side/home' => _example('home'),
          '$_side/account' => _example('account'),
          _card => _example('card'),
          _payment => _example('payment'),
          _link => _example('package_link'),
          _packages => _example('packages'),
          _ => null,
        };
    return json == null ? errorReply(404, 'not_found') : jsonReply(200, json);
  },
);

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.bySubtype<ButtonStyleButton>(),
);

void _testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

/// Home, with [route] over it.
Future<void> _open(WidgetTester t, TestApp app, String route) async {
  await app.pump(t);
  unawaited(app.container.read(routerProvider).push(route));
  await t.pumpAndSettle();
}

Future<void> _home(WidgetTester t, TestApp app) =>
    goTo(t, app, Routes.studentHome);

/// Presses [button], which opens Airwallex's screen, and goes Home before that
/// has finished.
Future<void> _leaveTheForm(
  WidgetTester t,
  TestApp app,
  FakeCardForm form,
  Finder button,
) async {
  form.hold = Completer<void>();
  await t.ensureVisible(button);
  await t.tap(button);
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
  expect(form.sessions, hasLength(1));
  await _home(t, app);
  form.hold!.complete();
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

ResponseBody _session(String name) => jsonReply(200, _example(name));

void main() {
  group('Your card, left before the answer:', () {
    _testPhone('a payment refused says so on the page they are on', (t) async {
      final app = _app(FakeCardForm());
      await _open(t, app, Routes.studentCard);
      await answeredAfter(t, app, _button(r'Pay S$80 now'), () async {
        await _home(t, app);
      });
      expect(app.requestsTo('POST', '$_card/pay'), hasLength(1));
      expect(_refused, findsOneWidget);
    });

    _testPhone(
      'Back, while the page still slides away, closes that page only',
      (t) async {
        final app = _app(FakeCardForm());
        await _open(t, app, Routes.studentAccount);
        unawaited(app.container.read(routerProvider).push(Routes.studentCard));
        await t.pumpAndSettle();
        await answeredAfter(t, app, _button(r'Pay S$80 now'), () async {
          app.container.read(routerProvider).pop();
          await t.pump();
          await t.pump(const Duration(milliseconds: 50));
        });
        expect(
          app.container.read(routerProvider).state.uri.path,
          Routes.studentAccount,
        );
        expect(_refused, findsOneWidget);
      },
    );

    _testPhone('a payment that went through says so', (t) async {
      final app = _app(
        FakeCardForm(),
        writes: {
          '$_card/pay': () => jsonReply(200, {
            'notice': 'Paid. Thank you.',
            'approve': null,
            'screen': {..._example('card'), 'owed': null},
          }),
        },
      );
      await _open(t, app, Routes.studentCard);
      await answeredAfter(t, app, _button(r'Pay S$80 now'), () async {
        await _home(t, app);
      });
      expect(find.text('Paid. Thank you.'), findsOneWidget);
    });

    _testPhone('one the bank wants to approve is said, and no page opens', (
      t,
    ) async {
      final app = _app(
        FakeCardForm(),
        writes: {'$_card/pay': () => _session('card_paid')},
      );
      await _open(t, app, Routes.studentCard);
      await answeredAfter(t, app, _button(r'Pay S$80 now'), () async {
        await _home(t, app);
      });
      expect(
        app.container.read(routerProvider).state.uri.path,
        Routes.studentHome,
      );
      expect(
        find.textContaining('your bank wanted to approve the payment.'),
        findsOneWidget,
      );
    });

    _testPhone('a new card refused says so', (t) async {
      final form = FakeCardForm();
      final app = _app(
        form,
        writes: {'$_card/setup': () => _session('card_setup')},
      );
      await _open(t, app, Routes.studentCard);
      await _leaveTheForm(t, app, form, _button('Use a different card'));
      expect(app.requestsTo('POST', _card), hasLength(1));
      expect(_refused, findsOneWidget);
    });
  });

  _testPhone(
    'Approve your payment, left before the answer: a refusal says so',
    (t) async {
      final form = FakeCardForm();
      final app = _app(
        form,
        writes: {'$_payment/setup': () => _session('payment_setup')},
      );
      await _open(t, app, '/my/payments/lessons/$_lessonId');
      await _leaveTheForm(t, app, form, _button('Approve with your bank'));
      expect(app.requestsTo('POST', _payment), hasLength(1));
      expect(_refused, findsOneWidget);
    },
  );

  group('a package, left before the answer:', () {
    Future<TestApp> buyAndLeave(
      WidgetTester t, {
      ResponseBody Function()? answer,
      Map<String, dynamic> Function()? page,
    }) async {
      final app = _app(
        FakeCardForm(),
        writes: {'$_link/buy': ?answer},
        reads: {_link: ?page},
      );
      await _open(t, app, Routes.studentPackageLink(_code));
      await answeredAfter(t, app, _button(r'Pay S$955'), () async {
        await _home(t, app);
      });
      expect(app.requestsTo('POST', '$_link/buy'), hasLength(1));
      return app;
    }

    _testPhone('a refusal says so', (t) async {
      await buyAndLeave(t);
      expect(_refused, findsOneWidget);
    });

    _testPhone('one the bank wants to approve says so', (t) async {
      await buyAndLeave(
        t,
        answer: () => jsonReply(422, _example('package_needs_approval')),
      );
      expect(
        find.text('Your bank wants to approve this payment with you.'),
        findsOneWidget,
      );
    });

    _testPhone('an answer lost after it was bought says it is bought', (
      t,
    ) async {
      var paid = false;
      await buyAndLeave(
        t,
        answer: () {
          paid = true;
          return errorReply(500, 'server_error');
        },
        page: () => paid ? _bought : _example('package_link'),
      );
      expect(find.text('You now have 10 h of tennis credit.'), findsOneWidget);
      expect(find.text('test message for server_error'), findsNothing);
    });

    _testPhone("the bank's approval refused says so", (t) async {
      final form = FakeCardForm();
      final app = _app(
        form,
        writes: {
          '$_link/buy': () =>
              jsonReply(422, _example('package_needs_approval')),
          '$_link/setup': () => _session('card_setup'),
          '$_link/pay': () => errorReply(422, 'payment_not_approved'),
        },
      );
      await _open(t, app, Routes.studentPackageLink(_code));
      await t.tap(_button(r'Pay S$955'));
      await t.pumpAndSettle();
      await _leaveTheForm(t, app, form, _button('Approve with your bank'));
      expect(app.requestsTo('POST', '$_link/pay'), hasLength(1));
      expect(
        find.text('test message for payment_not_approved'),
        findsOneWidget,
      );
    });
  });

  group('Your packages, left before the answer:', () {
    _testPhone('a refusal says so', (t) async {
      final app = _app(FakeCardForm());
      await _open(t, app, Routes.studentPackages);
      await answeredAfter(t, app, _button('Turn off'), () async {
        await _home(t, app);
      });
      expect(_refused, findsOneWidget);
    });

    _testPhone('an answer lost after it was turned off says it is off', (
      t,
    ) async {
      const off = "Your 10 hours of tennis doesn't renew automatically.";
      var done = false;
      Map<String, dynamic> page() {
        final json = _example('packages');
        if (!done) return json;
        final coach = (json['coaches'] as List).first as Map;
        ((coach['packages'] as List).first as Map)
          ..['line'] = off
          ..['auto_renew'] = false;
        return json;
      }

      final path =
          ((((_example('packages')['coaches'] as List).first as Map)['packages']
                          as List)
                      .first
                  as Map)['api_path']
              as String;
      final app = _app(
        FakeCardForm(),
        writes: {
          path: () {
            done = true;
            return errorReply(500, 'server_error');
          },
        },
        reads: {_packages: page},
      );
      await _open(t, app, Routes.studentPackages);
      await answeredAfter(t, app, _button('Turn off'), () async {
        await _home(t, app);
      });
      expect(find.text(off), findsOneWidget);
      expect(find.text('test message for server_error'), findsNothing);
    });
  });

  group("a coach's bank account, left before the answer:", () {
    Future<void> saveAndLeave(WidgetTester t, ResponseBody answer) async {
      Map<String, dynamic> example(String name) =>
          readExample('coach_$name')! as Map<String, dynamic>;
      final app = TestApp(
        token: 'tok',
        reply: (o) => switch ((o.method, o.path)) {
          (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
          ('GET', '/api/v1/coach/home') => jsonReply(200, example('home')),
          ('GET', '/api/v1/coach/requests') => jsonReply(200, {
            'requests': <Object?>[],
          }),
          ('GET', '/api/v1/coach/settings') => jsonReply(
            200,
            example('settings'),
          ),
          ('GET', '/api/v1/coach/wallet') => jsonReply(200, example('wallet')),
          ('GET', _bank) => jsonReply(200, {
            ...example('bank_account'),
            'bank_account': null,
            'can_save': true,
          }),
          ('PUT', _bank) => answer,
          _ => errorReply(404, 'not_found'),
        },
      );
      await _open(t, app, Routes.settingsBankAccount);
      await t.tap(find.byKey(const ValueKey('bank-account-bank')));
      await t.pumpAndSettle();
      await t.tap(find.text('DBS / POSB').last);
      await t.pumpAndSettle();
      await t.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('bank-account-number')),
          matching: find.byType(TextField),
        ),
        '1234567890',
      );
      await answeredAfter(t, app, _button('Save'), () async {
        await goTo(t, app, Routes.wallet);
      });
      expect(app.requestsTo('PUT', _bank), hasLength(1));
      expect(app.container.read(routerProvider).state.uri.path, Routes.wallet);
    }

    _testPhone('a refusal says so', (t) async {
      await saveAndLeave(t, errorReply(422, 'bank_account_number'));
      expect(find.text('test message for bank_account_number'), findsOneWidget);
    });

    _testPhone('one that was saved says so', (t) async {
      await saveAndLeave(
        t,
        jsonReply(
          200,
          readExample('coach_bank_account')! as Map<String, dynamic>,
        ),
      );
      expect(find.text('Bank account saved.'), findsOneWidget);
    });
  });
}
