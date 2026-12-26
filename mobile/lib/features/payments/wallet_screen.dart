import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/waiting.dart';
import 'wallet_controller.dart';
import 'wallet_frame.dart';
import 'wallet_models.dart';

/// "Balance", what the Wallet tab opens on (docs/requirements.md, "Payouts and earnings" and "The
/// Wallet tab"): what the coach can withdraw now, what is still pending, the
/// one-tap withdrawal, where payouts go, and the latest withdrawals and
/// earnings.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(walletProvider);
    final wallet = state.value;
    final signedOut =
        state.error is ApiError && (state.error! as ApiError).status == 401;
    final wide = HcLayout.wideOf(context);

    final Widget body;
    if (wallet != null) {
      body = _WalletBody(wallet: wallet, wide: wide);
    } else if (state.hasError && !signedOut) {
      body = _Failed(onRetry: () => ref.invalidate(walletProvider));
    } else {
      body = const Center(child: HcWaiting());
    }

    final list = RefreshIndicator(
      color: c.emerald700,
      backgroundColor: c.paper,
      onRefresh: () => ref.refresh(walletProvider.future),
      child: body,
    );

    return WalletFrame(
      part: WalletPart.balance,
      joined: wallet != null && _Balance.shows(wallet),
      // On a computer the balance is a card of its own, at a column's width in
      // the middle, as every page that is one column.
      child: wide
          ? Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: list,
              ),
            )
          : list,
    );
  }
}

/// Text large enough that an amount no longer fits beside its words.
bool _largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) > 1.2;

class _WalletBody extends StatelessWidget {
  const _WalletBody({required this.wallet, required this.wide});

  final Wallet wallet;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = wallet;
    final balance = _Balance.shows(w);
    return HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        if (balance && !wide) _Balance(wallet: w),
        Padding(
          padding: EdgeInsets.fromLTRB(
            wide ? 0 : HiCoachShape.space20,
            wide ? 0 : HiCoachShape.space20,
            wide ? 0 : HiCoachShape.space20,
            HiCoachShape.space32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (balance && wide) ...[
                _Balance(wallet: w, card: true),
                const SizedBox(height: HiCoachShape.space20),
              ],
              if (w.bankAccount case final bank?) ...[
                _BankAccountRow(bank: bank),
                const SizedBox(height: HiCoachShape.space16),
              ],
              if (w.idCheck case final id?) ...[
                HcList(
                  children: [
                    HcListRow(
                      key: const ValueKey('wallet-id-check'),
                      icon: Symbols.id_card_rounded,
                      title: id.title,
                      sub: id.line,
                      action: TextButton(
                        onPressed: () => context.push(Routes.settingsIdCheck),
                        child: HcWholeWords(
                          id.button,
                          semanticsLabel: '${id.button}: ${id.title}',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: HiCoachShape.space16),
              ],
              if (!balance) ...[
                const HcEmptyStateCard(
                  icon: Symbols.account_balance_wallet_rounded,
                  title: 'No earnings yet',
                  text:
                      'What you earn from each lesson shows here. You can '
                      'withdraw it 48 hours after the lesson ends, and '
                      'withdrawals are paid on Sundays.',
                ),
                const SizedBox(height: HiCoachShape.space16),
                // The first lesson can be the unpaid one: it is why there are
                // no earnings yet.
                if (w.unpaidLine case final line?) ...[
                  Text(line, style: HiCoachText.label.copyWith(color: c.ink)),
                  const SizedBox(height: HiCoachShape.space12),
                ],
              ],
              if (w.owedLine != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: ExcludeSemantics(
                        child: Icon(
                          Symbols.error_rounded,
                          size: 18,
                          color: c.danger,
                        ),
                      ),
                    ),
                    const SizedBox(width: HiCoachShape.space8),
                    Expanded(
                      child: Text(
                        w.owedLine!,
                        style: HiCoachText.label.copyWith(color: c.ink),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: HiCoachShape.space12),
              ],
              for (final line in [?w.movedCreditLine, ?w.notice])
                Text(line, style: HiCoachText.caption.copyWith(color: c.grey)),
              if (w.withdrawals.isNotEmpty) ...[
                const SizedBox(height: HiCoachShape.space24),
                const HcSectionLabel('Withdrawals'),
                const SizedBox(height: HiCoachShape.space8),
                HcList(
                  children: [
                    for (final withdrawal in w.withdrawals)
                      _MoneyRow(
                        key: ValueKey('withdrawal-${withdrawal.id}'),
                        title: 'Withdrawal',
                        sub: withdrawal.line,
                        amount: SgFormat.signedMoney(withdrawal.amountCents),
                        waiting: !withdrawal.paid,
                      ),
                  ],
                ),
                if (w.withdrawalsNextPage != null) ...[
                  const SizedBox(height: HiCoachShape.space12),
                  const _OlderWithdrawals(),
                ],
              ],
              if (w.earnings.isNotEmpty) ...[
                const SizedBox(height: HiCoachShape.space24),
                const HcSectionLabel('Latest earnings'),
                const SizedBox(height: HiCoachShape.space8),
                HcList(
                  children: [
                    for (final earning in w.earnings)
                      _MoneyRow(
                        key: ValueKey('earning-${earning.id}'),
                        title: earning.title,
                        sub: _earningLine(earning),
                        amount: SgFormat.signedMoney(earning.amountCents),
                        waiting: earning.pending,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// "Sun 6 Dec", or "Sat 12 Dec · available from Mon 14 Dec" while pending,
  /// or "Sat 12 Dec · waits for HiCoach's decision".
  static String _earningLine(WalletEarning earning) {
    final earned = SgFormat.day(earning.datedOn);
    if (earning.waitingLine case final line?) return '$earned · $line';
    final from = earning.availableOn;
    return from == null
        ? earned
        : '$earned · available from ${SgFormat.day(from)}';
  }
}

/// Adds the 20 withdrawals before the ones shown; says so if it can't.
class _OlderWithdrawals extends ConsumerStatefulWidget {
  const _OlderWithdrawals();

  @override
  ConsumerState<_OlderWithdrawals> createState() => _OlderWithdrawalsState();
}

class _OlderWithdrawalsState extends ConsumerState<_OlderWithdrawals> {
  bool _loading = false;

  Future<void> _more() async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String line) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(line)));
    setState(() => _loading = true);
    try {
      await ref.read(walletProvider.notifier).showMoreWithdrawals();
    } on ApiError catch (e) {
      if (mounted) say(e.message);
    } on FormatException {
      if (mounted) say(unreadableAnswer);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: OutlinedButton(
      key: const ValueKey('withdrawals-more'),
      onPressed: _loading ? null : _more,
      // Earnings are listed on this screen too.
      child: const Text('Show more', semanticsLabel: 'Show more withdrawals'),
    ),
  );
}

/// The wallet's two amounts and the withdrawal on Ink: the lower half of the
/// phone's dark header, or a card of its own on a computer.
class _Balance extends ConsumerStatefulWidget {
  const _Balance({required this.wallet, this.card = false});

  final Wallet wallet;
  final bool card;

  /// Shown once the wallet has held anything; before that the screen says
  /// what will show here (never a row of zeros).
  static bool shows(Wallet w) =>
      w.availableCents != 0 ||
      w.pendingCents != 0 ||
      w.onTheWay != null ||
      w.withdrawals.isNotEmpty ||
      w.earnings.isNotEmpty;

  @override
  ConsumerState<_Balance> createState() => _BalanceState();
}

class _BalanceState extends ConsumerState<_Balance> {
  bool _busy = false;

  Future<void> _withdraw() async {
    if (_busy) return;
    final w = widget.wallet;
    // The API would refuse it: the bank account comes first (decided 9 Dec
    // 2026).
    if (w.bankAccount?.needed ?? false) {
      await context.push(Routes.settingsBankAccount);
      return;
    }
    final amount = SgFormat.signedMoney(w.withdraw.amountCents);
    final sure = await showHcDialog<bool>(
      context,
      (context) => AlertDialog(
        scrollable: true,
        // As wide as the questions on the pages beside the menu: over the whole
        // tab it was as wide as its longest line.
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 480),
        title: HcDialogWords('Withdraw $amount?'),
        content: HcDialogWords(
          [
            '${w.withdraw.paidLine ?? 'To be paid on ${SgFormat.day(w.withdraw.paidOn)}.'} '
                "A withdrawal can't be taken back.",
            ?w.notice,
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const HcDialogWords('Withdraw', inset: HiCoachShape.space12),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final made = await ref.read(walletProvider.notifier).withdraw();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${SgFormat.signedMoney(made.amountCents)} withdrawn. '
              '${made.line}.',
            ),
          ),
        );
    } on ApiError catch (e) {
      if (e.status == 401) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      // The wallet may have changed since it was shown.
      if (mounted) ref.invalidate(walletProvider);
    } on FormatException {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text("Couldn't read the answer. Pull down to refresh."),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget.wallet;
    final onTheWay = w.onTheWay;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        widget.card ? HiCoachShape.space20 : HiCoachShape.space4,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: widget.card
            ? BorderRadius.circular(HiCoachShape.radiusLg)
            : const BorderRadius.vertical(
                bottom: Radius.circular(HiCoachShape.radiusLg),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // When both don't fit side by side (large text, a very big amount),
          // what is pending goes under what is available, from the same edge.
          LayoutBuilder(
            builder: (context, space) {
              final available = _Figure(
                label: 'Available',
                amount: SgFormat.signedMoney(w.availableCents),
                big: true,
              );
              if (w.pendingCents == 0) return available;
              _Figure pending({required bool alignEnd}) => _Figure(
                label: 'Pending',
                amount: SgFormat.signedMoney(w.pendingCents),
                alignEnd: alignEnd,
              );
              final beside =
                  available.widthIn(context) +
                      HiCoachShape.space16 +
                      pending(alignEnd: true).widthIn(context) <=
                  space.maxWidth;
              return Flex(
                direction: beside ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: beside ? 0 : HiCoachShape.space12,
                children: [
                  available,
                  pending(alignEnd: beside),
                ],
              );
            },
          ),
          if (w.pending.isNotEmpty ||
              w.disagreedLine != null ||
              w.unpaidLine != null) ...[
            const SizedBox(height: HiCoachShape.space12),
            for (final line in [
              for (final day in w.pending) day.line,
              ?w.disagreedLine,
              ?w.unpaidLine,
            ])
              Text(
                line,
                style: HiCoachText.caption.copyWith(color: c.greyOnDark),
              ),
          ],
          if (onTheWay != null) ...[
            const SizedBox(height: HiCoachShape.space16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: HiCoachShape.space16,
                vertical: HiCoachShape.space12,
              ),
              decoration: BoxDecoration(
                color: c.ink2,
                border: Border.all(color: c.lineDark),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
              ),
              child: Text(
                onTheWay.line,
                style: HiCoachText.label.copyWith(color: c.paper),
              ),
            ),
          ],
          const SizedBox(height: HiCoachShape.space16),
          if (w.canWithdraw) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('wallet-withdraw'),
                onPressed: _withdraw,
                child: _busy
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.ink,
                          semanticsLabel: 'Withdrawing',
                        ),
                      )
                    : HcWholeWords(
                        'Withdraw ${SgFormat.signedMoney(w.withdraw.amountCents)}',
                      ),
              ),
            ),
            const SizedBox(height: HiCoachShape.space8),
            Text(
              w.withdraw.line,
              style: HiCoachText.caption.copyWith(color: c.greyOnDark),
            ),
          ] else if (onTheWay == null)
            Text(
              'Money from a lesson can be withdrawn 48 hours after the '
              'lesson ends.',
              style: HiCoachText.caption.copyWith(color: c.greyOnDark),
            )
          else
            Text(
              'There is nothing more to withdraw yet.',
              style: HiCoachText.caption.copyWith(color: c.greyOnDark),
            ),
        ],
      ),
    );
  }
}

/// A label and an amount on Ink. [big] is the screen's lead number: Sora 34
/// in Emerald 400.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.amount,
    this.big = false,
    this.alignEnd = false,
  });

  final String label;
  final String amount;
  final bool big;
  final bool alignEnd;

  TextStyle get _amountStyle =>
      big ? HiCoachText.displayLarge : HiCoachText.price;

  /// How much room its widest line takes.
  double widthIn(BuildContext context) => [
    for (final (words, style) in [
      (label, HiCoachText.label),
      (amount, _amountStyle),
    ])
      TextPainter.computeWidth(
        text: TextSpan(
          text: words,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      ),
  ].reduce(math.max);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: alignEnd
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(label, style: HiCoachText.label.copyWith(color: c.greyOnDark)),
          const SizedBox(height: 2),
          HcWholeText(
            amount,
            alignment: alignEnd
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            style: _amountStyle.copyWith(color: big ? c.emerald400 : c.paper),
          ),
        ],
      ),
    );
  }
}

/// One withdrawal or earning: what it is, a line under it, and the amount at
/// the end in Sora. [waiting] greys the amount: not paid yet, or not
/// available yet.
class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    super.key,
    required this.title,
    required this.sub,
    required this.amount,
    required this.waiting,
  });

  final String title;
  final String sub;
  final String amount;
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = _largeText(context);
    final money = HcWholeWords(
      amount,
      semanticsLabel: SgFormat.spoken(amount),
      style: HiCoachText.price.copyWith(color: waiting ? c.grey : c.ink),
    );
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        color: c.paper,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HcWholeWords(
                    title,
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                  HcWholeWords(
                    sub,
                    style: HiCoachText.label.copyWith(color: c.grey),
                  ),
                  if (large) money,
                ],
              ),
            ),
            if (!large) ...[const SizedBox(width: HiCoachShape.space12), money],
          ],
        ),
      ),
    );
  }
}

/// Where payouts go, with the button to add or change the bank account
/// (decided 9 Dec 2026). Settings opens the same screen.
class _BankAccountRow extends StatelessWidget {
  const _BankAccountRow({required this.bank});

  final WalletBankAccount bank;

  @override
  Widget build(BuildContext context) => HcList(
    children: [
      HcListRow(
        key: const ValueKey('wallet-bank-account'),
        icon: Symbols.account_balance_rounded,
        title: 'Bank account',
        sub: bank.line,
        action: TextButton(
          onPressed: () => context.push(Routes.settingsBankAccount),
          child: HcWholeWords(
            bank.needed ? 'Add' : 'Change',
            semanticsLabel: '${bank.needed ? 'Add' : 'Change'} bank account',
          ),
        ),
      ),
    ],
  );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(HiCoachShape.margin),
      children: [
        const SizedBox(height: HiCoachShape.space40),
        Text(
          "Couldn't load your wallet.",
          textAlign: TextAlign.center,
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        const SizedBox(height: HiCoachShape.space16),
        Center(
          child: OutlinedButton(
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ),
      ],
    );
  }
}
