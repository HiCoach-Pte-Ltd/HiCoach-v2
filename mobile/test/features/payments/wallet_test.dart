import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/page_list.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';
import 'package:hi_coach/core/widgets/tab_bar.dart';
import 'package:hi_coach/features/payments/wallet_models.dart';
import 'package:material_ui/material_ui.dart'
    show
        AlertDialog,
        FilledButton,
        Material,
        SizedBox,
        SnackBar,
        TextButton,
        ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../students/students_screen_test.dart' show loadAppFonts;

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

const _wallet = '/api/v1/coach/wallet';
const _withdrawals = '/api/v1/coach/withdrawals';
const _notice =
    'Bank accounts come in a later update: on this test site no money is '
    'sent.';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

/// The wallet example after everything available was withdrawn.
Map<String, dynamic> withdrawnWallet() {
  final json = _example('coach_wallet');
  json['available_cents'] = 0;
  (json['withdraw'] as Map)['amount_cents'] = 0;
  json['on_the_way'] = {
    'amount_cents': 139956,
    'paid_on': '2026-12-13',
    'line': r'S$1,399.56 is to be paid on Sun 13 Dec.',
  };
  (json['withdrawals'] as List).insert(0, {
    'id': '7a1e4c0d-2b3f-4d5a-8c6e-9f0a1b2c3d4e',
    'amount_cents': 139956,
    'status': 'requested',
    'requested_at': '2026-12-12T08:45:00+08:00',
    'paid_on': '2026-12-13',
    'line': 'To be paid on Sun 13 Dec',
  });
  return json;
}

/// A wallet that has never held anything.
Map<String, dynamic> _empty() {
  final json = _example('coach_wallet');
  json['available_cents'] = 0;
  json['pending_cents'] = 0;
  json['pending'] = <Object?>[];
  (json['withdraw'] as Map)['amount_cents'] = 0;
  json['withdrawals'] = <Object?>[];
  json['earnings'] = <Object?>[];
  return json;
}

/// A signed-in coach on Home: the examples answer, and any of [replies] (by
/// method and path) answers instead.
TestApp walletApp({
  Map<(String, String), ResponseBody Function(RequestOptions)> replies =
      const {},
}) => TestApp(
  token: 'tok',
  now: _saturdayMorning,
  reply: (o) {
    final own = replies[(o.method, o.path)];
    if (own != null) return own(o);
    return switch ((o.method, o.path)) {
      (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
      ('GET', '/api/v1/coach/home') => jsonReply(200, _example('coach_home')),
      ('GET', '/api/v1/coach/requests') => jsonReply(200, {
        'requests': <Object?>[],
      }),
      ('GET', _wallet) => jsonReply(200, _example('coach_wallet')),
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

/// From Home to the Wallet tab.
Future<void> openWallet(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await t.tap(
    find.descendant(of: find.byType(HcTabBar), matching: find.text('Wallet')),
  );
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  test('the example parses', () {
    final wallet = Wallet.fromJson(_example('coach_wallet'));
    expect(wallet.availableCents, 139956);
    expect(wallet.pendingCents, 7612);
    expect(wallet.pending.single.amountCents, 7612);
    expect(wallet.pending.single.line, r'S$76.12 available from Mon 14 Dec');
    expect(wallet.withdraw.amountCents, 139956);
    expect(wallet.withdraw.paidOn, DateTime.utc(2026, 12, 13));
    expect(wallet.canWithdraw, isTrue);
    expect(wallet.onTheWay, isNull);
    expect(wallet.notice, _notice);
    // Payments are off in the example, so there is no bank account to add.
    expect(wallet.bankAccount, isNull);
    expect(wallet.withdrawals.single.paid, isTrue);
    expect(wallet.withdrawals.single.amountCents, 503456);
    expect(wallet.earnings.map((e) => e.title), [
      'Late cancellation charge, James Wong',
      'Lesson with Alex Tan',
    ]);
    expect(wallet.earnings[0].availableOn, DateTime.utc(2026, 12, 14));
    expect(wallet.earnings[1].availableOn, isNull);
    expect(wallet.earnings[1].datedOn, DateTime.utc(2026, 12, 6));

    final after = Wallet.fromJson(withdrawnWallet());
    expect(after.canWithdraw, isFalse);
    expect(after.onTheWay!.amountCents, 139956);
    expect(after.withdrawals.first.paid, isFalse);
  });

  test('a wallet with a field missing or of the wrong kind is refused', () {
    // All but the lines a backend from before them doesn't send.
    for (final key in _example('coach_wallet').keys.where(
      (key) => !{
        'owed_line',
        'disagreed_line',
        'unpaid_line',
        'moved_credit_line',
        'withdrawals_next_page',
      }.contains(key),
    )) {
      final json = _example('coach_wallet')..remove(key);
      expect(() => Wallet.fromJson(json), throwsFormatException, reason: key);
    }
    final json = _example('coach_wallet');
    json['available_cents'] = '139956';
    expect(() => Wallet.fromJson(json), throwsFormatException);
  });

  testPhone('the Wallet tab shows the money, withdrawals and earnings', (
    t,
  ) async {
    await openWallet(t, walletApp());
    expect(find.text('Available'), findsOneWidget);
    expect(find.text(r'S$1,399.56'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    // The pending amount, and the two earnings of the same amount.
    expect(find.text(r'S$76.12'), findsNWidgets(3));
    expect(find.text(r'S$76.12 available from Mon 14 Dec'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, r'Withdraw S$1,399.56'),
      findsOneWidget,
    );
    expect(
      find.text('Withdraw by Sat 12 Dec, 11:59 pm to be paid on Sun 13 Dec.'),
      findsOneWidget,
    );
    expect(find.text(_notice), findsOneWidget);

    expect(find.text('Withdrawals'), findsOneWidget);
    expect(find.text('Paid on Sun 6 Dec'), findsOneWidget);
    expect(find.text(r'S$5,034.56'), findsOneWidget);

    expect(find.text('Latest earnings'), findsOneWidget);
    expect(find.text('Late cancellation charge, James Wong'), findsOneWidget);
    expect(find.text('Sat 12 Dec · available from Mon 14 Dec'), findsOneWidget);
    expect(find.text('Lesson with Alex Tan'), findsOneWidget);
    expect(find.text('Sun 6 Dec'), findsOneWidget);
    // The tab bar stays.
    expect(find.text('Home'), findsOneWidget);
    // Every withdrawal is on the screen.
    expect(find.text('Show more'), findsNothing);
  });

  testPhone('Show more adds older withdrawals, each once, until the first', (
    t,
  ) async {
    Map<String, dynamic> row(int day) => {
      'id': 'w$day',
      'amount_cents': 10000 + day,
      'status': 'paid',
      'requested_at': '2026-11-01T10:00:00+08:00',
      'paid_on': '2026-11-08',
      'line': 'Paid on day $day',
    };
    final first = _example('coach_wallet')
      ..['withdrawals'] = [row(5), row(4)]
      ..['withdrawals_next_page'] = 2;
    var fails = true;
    final app = walletApp(
      replies: {
        ('GET', _wallet): (_) => jsonReply(200, first),
        ('GET', _withdrawals): (o) {
          if (fails) return errorReply(500, 'server_error');
          return o.queryParameters['page'] == '2'
              ? jsonReply(200, {
                  'withdrawals': [row(4), row(3)],
                  'next_page': 3,
                })
              : jsonReply(200, {
                  'withdrawals': [row(2)],
                  'next_page': null,
                });
        },
      },
    );
    await openWallet(t, app);
    final more = find.byKey(const ValueKey('withdrawals-more'));
    Future<void> tapMore() async {
      await t.tap(more);
      await t.pumpAndSettle();
    }

    // What is shown stays when more can't be read, and it can be tried again.
    await tapMore();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Paid on day 4'), findsOneWidget);

    fails = false;
    await tapMore();
    await tapMore();
    expect(more, findsNothing);
    final tops = [
      for (final day in [5, 4, 3, 2])
        t.getTopLeft(find.text('Paid on day $day')).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('Latest earnings'), findsOneWidget);
  });

  testPhone('a first payout that waits for the ID names no Sunday before '
      'withdrawing', (t) async {
    final json = _example('coach_wallet');
    const waits = 'To be paid on a Sunday, once HiCoach has checked your ID.';
    (json['withdraw'] as Map)['paid_line'] = waits;
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );

    await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
    await t.pumpAndSettle();
    final question = find.byType(AlertDialog);
    Finder says(String words) =>
        find.descendant(of: question, matching: find.textContaining(words));
    expect(says("$waits A withdrawal can't be taken back."), findsOneWidget);
    expect(says('Sun 13 Dec'), findsNothing);
  });

  testPhone('withdrawing asks first, then shows the money on its way', (
    t,
  ) async {
    final app = walletApp(
      replies: {
        ('POST', _withdrawals): (_) => jsonReply(201, withdrawnWallet()),
      },
    );
    await openWallet(t, app);

    await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
    await t.pumpAndSettle();
    expect(find.text(r'Withdraw S$1,399.56?'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining(
          "To be paid on Sun 13 Dec. A withdrawal can't be taken back.",
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining(_notice),
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _withdrawals), isEmpty);
    expect(find.byKey(const ValueKey('wallet-withdraw')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
    await t.pumpAndSettle();
    final sent = app.requestsTo('POST', _withdrawals);
    expect(sent, hasLength(1));
    expect(sent.single.data, isNull);

    expect(
      find.text(r'S$1,399.56 withdrawn. To be paid on Sun 13 Dec.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('wallet-withdraw')), findsNothing);
    expect(find.text(r'S$0'), findsOneWidget);
    expect(
      find.text(r'S$1,399.56 is to be paid on Sun 13 Dec.'),
      findsOneWidget,
    );
    expect(find.text('There is nothing more to withdraw yet.'), findsOneWidget);
    expect(find.text('To be paid on Sun 13 Dec'), findsOneWidget);
    expect(find.text('Paid on Sun 6 Dec'), findsOneWidget);
  });

  testPhone('withdrawing more than the wallet showed says what was taken', (
    t,
  ) async {
    // Money that was pending became available meanwhile.
    final json = withdrawnWallet();
    ((json['withdrawals'] as List).first as Map)['amount_cents'] = 147568;
    await openWallet(
      t,
      walletApp(replies: {('POST', _withdrawals): (_) => jsonReply(201, json)}),
    );
    await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
    await t.pumpAndSettle();
    expect(
      find.text(r'S$1,475.68 withdrawn. To be paid on Sun 13 Dec.'),
      findsOneWidget,
    );
  });

  testPhone("while a withdrawal is on its way it can't be asked for again", (
    t,
  ) async {
    final app = walletApp(
      replies: {
        ('POST', _withdrawals): (_) => jsonReply(201, withdrawnWallet()),
      },
    );
    await openWallet(t, app);
    final button = find.byKey(const ValueKey('wallet-withdraw'));
    await t.tap(button);
    await t.pumpAndSettle();
    final answer = slow(app);
    await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(AlertDialog), findsNothing);
    // It shows only a turning circle, and is still said.
    expect(
      t.getSemantics(button),
      isSemantics(label: 'Withdrawing', isButton: true),
    );
    await t.tap(button);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(AlertDialog), findsNothing);
    answer();
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _withdrawals), hasLength(1));
  });

  testPhone('Wallet left and opened again before the withdrawal is answered '
      'shows what is left', (t) async {
    var withdrawn = false;
    final app = walletApp(
      replies: {
        ('GET', '/api/v1/coach/wallet'): (_) => jsonReply(
          200,
          withdrawn ? withdrawnWallet() : _example('coach_wallet'),
        ),
        ('POST', _withdrawals): (_) {
          withdrawn = true;
          return jsonReply(201, withdrawnWallet());
        },
      },
    );
    await openWallet(t, app);
    final button = find.byKey(const ValueKey('wallet-withdraw'));
    await t.tap(button);
    await t.pumpAndSettle();
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    app.adapter.hold = null;
    await goTo(t, app, Routes.home);
    await goTo(t, app, Routes.wallet);
    await t.pumpAndSettle();
    final old = find.widgetWithText(FilledButton, r'Withdraw S$1,399.56');
    expect(old, findsOneWidget);
    gate.complete();
    await t.pumpAndSettle();
    expect(old, findsNothing);
    expect(
      find.text(r'S$1,399.56 is to be paid on Sun 13 Dec.'),
      findsOneWidget,
    );
    expect(app.requestsTo('POST', _withdrawals), hasLength(1));
  });

  testPhone('Home is read again when a withdrawal is answered there', (
    t,
  ) async {
    const home = '/api/v1/coach/home';
    final app = walletApp(
      replies: {
        ('POST', _withdrawals): (_) => jsonReply(201, withdrawnWallet()),
      },
    );
    await openWallet(t, app);
    await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
    await t.pumpAndSettle();
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    // Home answers; the withdrawal is still on its way.
    app.adapter.hold = null;
    await goTo(t, app, Routes.home);
    await t.pumpAndSettle();
    final read = app.requestsTo('GET', home).length;
    gate.complete();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', home), hasLength(read + 1));
  });

  for (final another in [false, true]) {
    testPhone('the answer is left out once the sign-in has changed '
        '(${another ? 'another coach' : 'nobody'})', (t) async {
      final app = walletApp(
        replies: {
          ('POST', _withdrawals): (_) => jsonReply(201, withdrawnWallet()),
        },
      );
      await openWallet(t, app);
      await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
      await t.pumpAndSettle();
      await answeredAfter(
        t,
        app,
        find.widgetWithText(TextButton, 'Withdraw'),
        () => changeSignIn(t, app, another: another),
      );
      expect(app.requestsTo('POST', _withdrawals), hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  testPhone('a refused withdrawal says why and loads the wallet again', (
    t,
  ) async {
    final app = walletApp(
      replies: {
        ('POST', _withdrawals): (_) => errorReply(409, 'nothing_to_withdraw'),
      },
    );
    await openWallet(t, app);
    expect(app.requestsTo('GET', _wallet), hasLength(1));
    await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
    await t.pumpAndSettle();
    expect(find.text('test message for nothing_to_withdraw'), findsOneWidget);
    expect(find.textContaining('withdrawn'), findsNothing);
    expect(app.requestsTo('GET', _wallet), hasLength(2));
    expect(find.text(r'S$1,399.56'), findsOneWidget);
  });

  testPhone('a lesson charged after midnight shows its own day', (t) async {
    final json = _example('coach_wallet');
    // Wed 9 Dec's late lesson, charged at 12:15 am on Thu 10 Dec.
    (json['earnings'] as List).last
      ..['earned_at'] = '2026-12-10T00:15:00+08:00'
      ..['dated_on'] = '2026-12-09';
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text('Wed 9 Dec'), findsOneWidget);
    expect(find.text('Thu 10 Dec'), findsNothing);
  });

  testPhone('Pending stands beside Available, and under it from the same edge '
      'when the amounts are too big', (t) async {
    Offset at(String label) => t.getTopLeft(find.text(label));
    await openWallet(t, walletApp());
    expect(at('Pending').dy, at('Available').dy);
    expect(at('Pending').dx, greaterThan(at('Available').dx));

    t.view.physicalSize = const Size(320, 2400);
    final json = _example('coach_wallet')
      ..['available_cents'] = 123456789
      ..['pending_cents'] = 9876543;
    final app = walletApp(
      replies: {('GET', _wallet): (_) => jsonReply(200, json)},
    );
    await t.pumpWidget(const SizedBox());
    await openWallet(t, app);
    expect(at('Pending').dy, greaterThan(at('Available').dy));
    expect(at('Pending').dx, at('Available').dx);
    expect(t.getTopLeft(find.text(r'S$98,765.43')).dx, at('Available').dx);
    expect(t.takeException(), isNull);
  });

  testPhone('with nothing pending and nothing on the way it says when money '
      'can be withdrawn', (t) async {
    final json = _empty();
    // Only the earning that is already available.
    json['earnings'] = [(_example('coach_wallet')['earnings'] as List).last];
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text('Available'), findsOneWidget);
    expect(find.text(r'S$0'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
    expect(find.byKey(const ValueKey('wallet-withdraw')), findsNothing);
    expect(
      find.text(
        'Money from a lesson can be withdrawn 48 hours after the lesson ends.',
      ),
      findsOneWidget,
    );
    expect(find.text('Withdrawals'), findsNothing);
  });

  testPhone('a wallet that has held nothing says what will show here', (
    t,
  ) async {
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, _empty())}),
    );
    expect(find.text('No earnings yet'), findsOneWidget);
    expect(find.text('Available'), findsNothing);
    expect(find.text(r'S$0'), findsNothing);
    expect(find.byKey(const ValueKey('wallet-withdraw')), findsNothing);
    expect(find.text('Latest earnings'), findsNothing);
    expect(find.text(_notice), findsOneWidget);
  });

  testPhone('an available amount below zero shows with a minus sign', (
    t,
  ) async {
    final json = _empty();
    json['available_cents'] = -1250;
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text(r'-S$12.50'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-withdraw')), findsNothing);
  });

  testPhone('a wallet that owes for a payment that went back says so', (
    t,
  ) async {
    const owed =
        r'You owe S$30 for a payment that went back to a student. It comes off your next '
        "earnings, and you can withdraw again once it's cleared.";
    final json = _example('coach_wallet');
    json['available_cents'] = -3000;
    (json['withdraw'] as Map)['amount_cents'] = 0;
    json['owed_line'] = owed;
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text(owed), findsOneWidget);
    expect(find.text(r'-S$30'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-withdraw')), findsNothing);
  });

  testPhone('pay for a lesson disagreed about says it waits for HiCoach', (
    t,
  ) async {
    const line = r'S$76.12 waits until HiCoach decides about a lesson.';
    final json = _example('coach_wallet')
      ..['pending'] = <Object?>[]
      ..['disagreed_line'] = line;
    (json['earnings'] as List).first
      ..['available_on'] = null
      ..['waiting_line'] = "waits for HiCoach's decision";
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text(line), findsOneWidget);
    expect(
      find.text("Sat 12 Dec · waits for HiCoach's decision"),
      findsOneWidget,
    );
  });

  testPhone('what a student still owes shows with nothing pending', (t) async {
    const line =
        r"S$80 for a lesson isn't paid yet. "
        'Your share is added once the student pays.';
    final json = _example('coach_wallet')
      ..['pending'] = <Object?>[]
      ..['unpaid_line'] = line;
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text(line), findsOneWidget);
  });

  testPhone('a first lesson nobody has paid for is said with no earnings yet', (
    t,
  ) async {
    const line =
        r"S$80 for a lesson isn't paid yet. "
        'Your share is added once the student pays.';
    final json = _empty()..['unpaid_line'] = line;
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text('No earnings yet'), findsOneWidget);
    expect(find.text(line), findsOneWidget);
  });

  testPhone('credit from the old app is said on the page, not on withdrawing', (
    t,
  ) async {
    const line = 'Credit from the old app adds nothing to your wallet.';
    final json = _example('coach_wallet')
      ..['moved_credit_line'] = line
      ..['notice'] = null;
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text(line), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, r'Withdraw S$1,399.56'));
    await t.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining(line),
      ),
      findsNothing,
    );
  });

  testPhone('a wallet from a backend without the owed line still shows', (
    t,
  ) async {
    final json = _example('coach_wallet')
      ..remove('owed_line')
      ..remove('disagreed_line')
      ..remove('unpaid_line')
      ..remove('moved_credit_line');
    await openWallet(
      t,
      walletApp(replies: {('GET', _wallet): (_) => jsonReply(200, json)}),
    );
    expect(find.text(_notice), findsOneWidget);
  });

  testPhone('a wallet that fails to load can be tried again', (t) async {
    var fail = true;
    final app = walletApp(
      replies: {
        ('GET', _wallet): (_) => fail
            ? errorReply(500, 'server_error')
            : jsonReply(200, _example('coach_wallet')),
      },
    );
    await openWallet(t, app);
    expect(find.text("Couldn't load your wallet."), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text(r'S$1,399.56'), findsOneWidget);
  });

  testPhone("Home's Withdraw opens the Wallet tab", (t) async {
    final app = walletApp();
    await app.pump(t);
    await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
    await t.pumpAndSettle();
    expect(find.text('Available'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-withdraw')), findsOneWidget);
  });

  testWidgets('on a computer the wallet opens beside the side menu', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = walletApp();
    await app.pump(t);
    await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
    await t.pumpAndSettle();
    expect(find.text('Available'), findsOneWidget);
    expect(find.text(r'S$1,399.56'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-withdraw')), findsOneWidget);
    expect(find.text('Lesson with Alex Tan'), findsOneWidget);
    // The side menu stays, and the one column is in the middle beside it.
    expect(find.text('Schedule'), findsOneWidget);
    final column = t.getRect(find.byType(HcPageList));
    expect(column.width, 680);
    expect(column.center.dx, (HcSideMenu.width + 1280) / 2);
    // Its question is no wider than on the pages beside the menu.
    await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
    await t.pumpAndSettle();
    final question = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(Material),
    );
    expect(t.getSize(question.first).width, 480);
  });
}
