import 'dart:async';
import 'dart:ui' show Color, Size;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, TextSelection;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/features/payments/bank_account_models.dart';
import 'package:material_ui/material_ui.dart'
    show AlertDialog, FilledButton, Text, TextButton, TextField, ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/small_large.dart';

const _bankAccount = '/api/v1/coach/bank_account';
const _wallet = '/api/v1/coach/wallet';
const _withdrawals = '/api/v1/coach/withdrawals';
const _kept =
    'Your account number is saved with Airwallex, the payments company that '
    'sends your withdrawals. HiCoach keeps only the last 4 digits.';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

/// The screen as the API sends it: [current] is the line of the account
/// payouts go to now (none by default). Two banks to pick from.
Map<String, dynamic> _page({String? current, bool canSave = true}) {
  final json = _example('coach_bank_account');
  json['bank_account'] = current == null
      ? null
      : {
          'bank': 'dbs',
          'bank_name': 'DBS / POSB',
          'last4': '4321',
          'line': current,
        };
  json['can_save'] = canSave;
  (json['banks'] as List).add({
    'code': 'ocbc',
    'name': 'OCBC',
    'digits': [10, 12],
    'digits_line': '10 or 12 digits',
  });
  return json;
}

/// The wallet while payments are on: [line] says where payouts go, and
/// [needed] that there is no bank account yet.
Map<String, dynamic> _walletWith({required bool needed, required String line}) {
  final json = _example('coach_wallet');
  json['notice'] = null;
  json['bank_account'] = {'needed': needed, 'line': line};
  return json;
}

/// A signed-in coach (Mei Tan) whose screens answer from the examples; any of
/// [replies] (by method and path) answers instead.
TestApp bankApp({
  Map<(String, String), ResponseBody Function(RequestOptions)> replies =
      const {},
}) => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 12, 0, 45),
  reply: (o) {
    final own = replies[(o.method, o.path)];
    if (own != null) return own(o);
    return switch ((o.method, o.path)) {
      (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
      ('GET', '/api/v1/coach/home') => jsonReply(200, _example('coach_home')),
      ('GET', '/api/v1/coach/requests') => jsonReply(200, {
        'requests': <Object?>[],
      }),
      ('GET', '/api/v1/coach/settings') => jsonReply(
        200,
        _example('coach_settings'),
      ),
      ('GET', '/api/v1/coach/weekly_hours') => jsonReply(
        200,
        _example('coach_weekly_hours'),
      ),
      ('GET', _wallet) => jsonReply(200, _example('coach_wallet')),
      ('GET', _bankAccount) => jsonReply(200, _page()),
      _ => errorReply(404, 'not_found'),
    };
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

Future<void> _go(WidgetTester t, TestApp app, String path) async {
  await app.pump(t);
  app.container.read(routerProvider).push(path);
  await t.pumpAndSettle();
}

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

Future<void> _chooseBank(WidgetTester t, String name) async {
  await t.tap(find.byKey(const ValueKey('bank-account-bank')));
  await t.pumpAndSettle();
  await t.tap(find.text(name).last);
  await t.pumpAndSettle();
}

Future<void> _save(WidgetTester t) async {
  await t.tap(find.byKey(const ValueKey('bank-account-save')));
  await t.pumpAndSettle();
}

void main() {
  test('the example parses', () {
    final page = BankAccountPage.fromJson(_example('coach_bank_account'));
    expect(page.currentLine, 'DBS / POSB account ending 4321');
    expect(page.canSave, isTrue);
    expect(page.keptLine, _kept);
    expect(page.banks.single.code, 'dbs');
    expect(page.banks.single.name, 'DBS / POSB');
    expect(page.banks.single.digitsLine, '9 or 10 digits');
    expect(BankAccountPage.fromJson(_page()).currentLine, isNull);
  });

  test('a page with a field missing or of the wrong kind is refused', () {
    for (final key in _example('coach_bank_account').keys) {
      final json = _example('coach_bank_account')..remove(key);
      expect(
        () => BankAccountPage.fromJson(json),
        throwsFormatException,
        reason: key,
      );
    }
    final json = _example('coach_bank_account');
    json['can_save'] = 'true';
    expect(() => BankAccountPage.fromJson(json), throwsFormatException);
  });

  testPhone('Withdraw without a bank account opens the bank account screen; '
      'saving one sends it and the wallet shows it', (t) async {
    const added = 'Withdrawals go to your OCBC account ending 7890.';
    var saved = false;
    final app = bankApp(
      replies: {
        ('GET', _wallet): (_) => jsonReply(
          200,
          saved
              ? _walletWith(needed: false, line: added)
              : _walletWith(
                  needed: true,
                  line: 'Add your bank account to withdraw.',
                ),
        ),
        ('PUT', _bankAccount): (_) {
          saved = true;
          return jsonReply(200, _page(current: 'OCBC account ending 7890'));
        },
      },
    );
    await _go(t, app, Routes.wallet);
    expect(find.text('Bank account'), findsOneWidget);
    expect(find.text('Add your bank account to withdraw.'), findsOneWidget);

    // Withdraw goes to the bank account screen: nothing is asked or sent.
    await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(app.requestsTo('POST', _withdrawals), isEmpty);
    expect(
      find.text('Your withdrawals are paid into it on Sundays.'),
      findsOneWidget,
    );
    expect(find.text('Choose your bank'), findsOneWidget);
    expect(find.text(_kept), findsOneWidget);
    // A first account has nothing to replace.
    expect(find.text('Change to another account'), findsNothing);
    // The name starts as the coach's own.
    expect(
      t.widget<TextField>(_field('bank-account-name')).controller!.text,
      'Mei Tan',
    );

    await _chooseBank(t, 'OCBC');
    expect(
      find.text('OCBC account numbers have 10 or 12 digits.'),
      findsOneWidget,
    );
    await t.enterText(_field('bank-account-number'), '123-456 7890');
    // Letters can't be typed into the number.
    await t.enterText(_field('bank-account-number'), '123-456 7890x');
    expect(
      t.widget<TextField>(_field('bank-account-number')).controller!.text,
      '123-456 7890',
    );
    await _save(t);

    expect(find.byType(AlertDialog), findsNothing);
    expect(app.requestsTo('PUT', _bankAccount).single.data, {
      'bank': 'ocbc',
      'account_number': '123-456 7890',
      'account_name': 'Mei Tan',
    });
    expect(find.text('Bank account saved.'), findsOneWidget);
    // Back on the Wallet tab, loaded again.
    expect(app.requestsTo('GET', _wallet), hasLength(2));
    expect(find.text(added), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Change'), findsOneWidget);
  });

  testPhone("Home's card for a coach from the old app is ticked off once it is "
      'saved', (t) async {
    var saved = false;
    final app = bankApp(
      replies: {
        ('GET', '/api/v1/coach/home'): (_) {
          final json = _example('coach_home');
          (json['setup'] as Map<String, dynamic>).addAll({
            'title': 'Finish your move',
            'label': saved ? '6 of 7 done' : '5 of 7 done',
            'complete': false,
            'next_step': 'bank_account',
            'steps': [
              {
                'key': 'bank_account',
                'title': 'Bank account',
                'line': 'Add your bank account to withdraw.',
                'done': false,
              },
            ],
          });
          return jsonReply(200, json);
        },
        ('PUT', _bankAccount): (_) {
          saved = true;
          return jsonReply(200, _page(current: 'OCBC account ending 7890'));
        },
      },
    );
    await app.pump(t);
    expect(find.text('5 of 7 done'), findsOneWidget);
    await t.tap(find.text('Bank account'));
    await t.pumpAndSettle();
    await _chooseBank(t, 'OCBC');
    await t.enterText(_field('bank-account-number'), '123-456 7890');
    await _save(t);
    expect(find.text('6 of 7 done'), findsOneWidget);
  });

  testPhone('the Wallet tab shows where payouts go, and Change opens the '
      'screen', (t) async {
    const line = 'Withdrawals go to your DBS / POSB account ending 4321.';
    final app = bankApp(
      replies: {
        ('GET', _wallet): (_) =>
            jsonReply(200, _walletWith(needed: false, line: line)),
        ('GET', _bankAccount): (_) =>
            jsonReply(200, _page(current: 'DBS / POSB account ending 4321')),
      },
    );
    await _go(t, app, Routes.wallet);
    expect(find.text(line), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Change'));
    await t.pumpAndSettle();
    expect(find.text('DBS / POSB account ending 4321'), findsOneWidget);
    expect(find.text('Where your withdrawals go now'), findsOneWidget);
    expect(find.text('Change to another account'), findsOneWidget);
  });

  testPhone('where payments are off the Wallet tab has no bank account row', (
    t,
  ) async {
    await _go(t, bankApp(), Routes.wallet);
    expect(find.byKey(const ValueKey('wallet-bank-account')), findsNothing);
  });

  testPhone('Settings opens the bank account screen', (t) async {
    final app = bankApp();
    await _go(t, app, Routes.settings);
    expect(find.text('Where your withdrawals are paid'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('settings-bank-account')));
    await t.pumpAndSettle();
    expect(find.text('Choose your bank'), findsOneWidget);
    expect(app.requestsTo('GET', _bankAccount), hasLength(1));

    // Back goes to Settings.
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Your profile and settings'), findsOneWidget);
  });

  // Issue 263: the row kept its first words after an account was saved.
  testPhone("Settings' row names the bank account once there is one", (
    t,
  ) async {
    final app = bankApp(
      replies: {
        ('PUT', _bankAccount): (_) =>
            jsonReply(200, _page(current: 'OCBC account ending 7890')),
      },
    );
    await _go(t, app, Routes.settings);
    await t.tap(find.byKey(const ValueKey('settings-bank-account')));
    await t.pumpAndSettle();
    await _chooseBank(t, 'OCBC');
    await t.enterText(_field('bank-account-number'), '1234567890');
    await t.enterText(_field('bank-account-name'), 'Mei Ling Tan');
    await _save(t);
    expect(find.text('Your profile and settings'), findsOneWidget);
    expect(find.text('OCBC account ending 7890'), findsOneWidget);
    expect(find.text('Where your withdrawals are paid'), findsNothing);
  });

  // Issue 263: the API's refusal repeated the line already under the box.
  testPhone('a number of the wrong length is told once, not twice', (t) async {
    const line = 'OCBC account numbers have 10 or 12 digits.';
    final app = bankApp(
      replies: {
        ('PUT', _bankAccount): (_) => jsonReply(422, {
          'error': {'code': 'bank_account_number', 'message': line},
        }),
      },
    );
    await _go(t, app, Routes.settingsBankAccount);
    await _chooseBank(t, 'OCBC');
    expect(find.text(line), findsOneWidget);
    await t.enterText(_field('bank-account-number'), '12345');
    await t.enterText(_field('bank-account-name'), 'Mei Ling Tan');
    await _save(t);
    expect(find.text(line), findsOneWidget);
  });

  testPhone('a form with something missing says what, and sends nothing', (
    t,
  ) async {
    final app = bankApp();
    await _go(t, app, Routes.settingsBankAccount);
    await t.enterText(_field('bank-account-name'), '  ');
    await _save(t);
    expect(find.text('Choose your bank.'), findsOneWidget);
    expect(find.text('Type your account number.'), findsOneWidget);
    expect(find.text('Type the name on the account.'), findsOneWidget);
    // A screen reader hears the first, the bank list's.
    expect(t.takeAnnouncements().map((a) => a.message), ['Choose your bank.']);
    expect(app.requestsTo('PUT', _bankAccount), isEmpty);

    // Choosing a bank clears its message.
    await _chooseBank(t, 'DBS / POSB');
    expect(find.text('Choose your bank.'), findsNothing);
  });

  testPhone('replacing a bank account asks first', (t) async {
    final app = bankApp(
      replies: {
        ('GET', _bankAccount): (_) =>
            jsonReply(200, _page(current: 'DBS / POSB account ending 4321')),
        ('PUT', _bankAccount): (_) =>
            jsonReply(200, _page(current: 'OCBC account ending 7890')),
      },
    );
    await _go(t, app, Routes.settingsBankAccount);
    await _chooseBank(t, 'OCBC');
    await t.enterText(_field('bank-account-number'), '1234567890');
    await t.enterText(_field('bank-account-name'), 'Mei Ling Tan');
    await _save(t);

    expect(
      find.text('Replace your DBS / POSB account ending 4321?'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Your next payouts go to the new account. '
        'The first one can go there on Sun 13 Dec.',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(app.requestsTo('PUT', _bankAccount), isEmpty);
    expect(find.byKey(const ValueKey('bank-account-save')), findsOneWidget);

    await _save(t);
    await t.tap(find.widgetWithText(TextButton, 'Replace'));
    await t.pumpAndSettle();
    // The page under this one reads its news again as this one goes.
    await t.pumpAndSettle();
    expect(app.requestsTo('PUT', _bankAccount).single.data, {
      'bank': 'ocbc',
      'account_number': '1234567890',
      'account_name': 'Mei Ling Tan',
    });
    expect(find.text('Bank account saved.'), findsOneWidget);
  });

  testPhone("a refusal shows at its field, or under the form when it isn't "
      'about one', (t) async {
    var code = 'bank_account_number';
    final app = bankApp(
      replies: {
        ('PUT', _bankAccount): (_) =>
            errorReply(code == 'bank_account_number' ? 422 : 503, code),
      },
    );
    await _go(t, app, Routes.settingsBankAccount);
    await _chooseBank(t, 'DBS / POSB');
    await t.enterText(_field('bank-account-number'), '12345');
    await _save(t);
    expect(find.text('test message for bank_account_number'), findsOneWidget);
    expect(find.text('Bank account saved.'), findsNothing);
    // Still on the screen, with what was typed.
    expect(
      t.widget<TextField>(_field('bank-account-number')).controller!.text,
      '12345',
    );

    code = 'bank_account_unavailable';
    await _save(t);
    expect(find.text('test message for bank_account_number'), findsNothing);
    expect(
      find.text('test message for bank_account_unavailable'),
      findsOneWidget,
    );
  });

  testPhone('while it is saved the bank picked is Grey and said to be off', (
    t,
  ) async {
    final app = bankApp();
    await _go(t, app, Routes.settingsBankAccount);
    await _chooseBank(t, 'DBS / POSB');
    await t.enterText(_field('bank-account-number'), '123456789');
    await t.pumpAndSettle();
    final reply = app.adapter.reply;
    final answer = Completer<ResponseBody>();
    app.adapter.reply = (o) => o.method == 'PUT' ? answer.future : reply(o);
    final bank = find.text('DBS / POSB');
    void looks({required Color words, required bool on}) {
      expect(t.widget<Text>(bank).style!.color, words);
      expect(
        t.getSemantics(bank),
        isSemantics(
          label: 'DBS / POSB',
          hasEnabledState: true,
          isEnabled: on,
          hasTapAction: on,
        ),
      );
    }

    looks(words: HiCoachColors.brand.ink, on: true);
    await t.tap(find.byKey(const ValueKey('bank-account-save')));
    await t.pump(const Duration(milliseconds: 400));
    looks(words: HiCoachColors.brand.grey, on: false);
    expect(
      t.getSemantics(find.byKey(const ValueKey('bank-account-save'))),
      isSemantics(
        label: 'Saving…',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    answer.complete(errorReply(422, 'bank_account_number'));
    await t.pumpAndSettle();
    looks(words: HiCoachColors.brand.ink, on: true);
  });

  testPhone('where payments are off there is no form', (t) async {
    final app = bankApp(
      replies: {
        ('GET', _bankAccount): (_) => jsonReply(200, _page(canSave: false)),
      },
    );
    await _go(t, app, Routes.settingsBankAccount);
    expect(find.text("Bank accounts can't be added here yet."), findsOneWidget);
    expect(find.byKey(const ValueKey('bank-account-save')), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testPhone('a screen that fails to load can be tried again', (t) async {
    var fail = true;
    final app = bankApp(
      replies: {
        ('GET', _bankAccount): (_) =>
            fail ? errorReply(500, 'server_error') : jsonReply(200, _page()),
      },
    );
    await _go(t, app, Routes.settingsBankAccount);
    expect(find.text("Couldn't load your bank account."), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Choose your bank'), findsOneWidget);
  });

  // The box shows one line: "Choose your" was all of it at this size.
  testPhone(
    'on a small phone with text at 200% the bank box shows every word',
    (t) async {
      final page = _page();
      (page['banks'] as List).add({
        'code': 'scb',
        'name': 'Standard Chartered',
        'digits': [10],
        'digits_line': '10 digits',
      });
      final app = bankApp(
        replies: {('GET', _bankAccount): (_) => jsonReply(200, page)},
      );
      await _go(t, app, Routes.settingsBankAccount);
      await smallPhoneLargeText(t);
      int lines(String words) => {
        for (final box
            in t
                .renderObject<RenderParagraph>(find.text(words).last)
                .getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: words.length),
                ))
          box.top.round(),
      }.length;
      expect(lines('Choose your bank'), 1);

      final box = find.byKey(const ValueKey('bank-account-bank'));
      await t.ensureVisible(box);
      await t.pumpAndSettle();
      await t.tap(box);
      await t.pumpAndSettle();
      await t.tap(find.text('Standard Chartered').last);
      await t.pumpAndSettle();
      expect(lines('Standard Chartered'), 1);
    },
  );
}
