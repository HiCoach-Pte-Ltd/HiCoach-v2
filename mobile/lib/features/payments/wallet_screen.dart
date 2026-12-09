import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/tab_bar.dart';
import 'wallet_controller.dart';
import 'wallet_models.dart';

/// The Wallet tab (docs/requirements.md, "Payouts and earnings" and "The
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
      body = Center(child: CircularProgressIndicator(color: c.emerald500));
    }

    final list = RefreshIndicator(
      color: c.emerald700,
      backgroundColor: c.paper,
      onRefresh: () => ref.refresh(walletProvider.future),
      child: body,
    );

    return Scaffold(
      backgroundColor: c.paper2,
      body: wide
          // On a computer the balance is a card of its own under a plain
          // title, at a column's width.
          ? SafeArea(
              bottom: false,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          HiCoachShape.space20,
                          HiCoachShape.space32,
                          HiCoachShape.space20,
                          HiCoachShape.space16,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Wallet',
                            style: HiCoachText.title1.copyWith(color: c.ink),
                          ),
                        ),
                      ),
                      Expanded(child: list),
                    ],
                  ),
                ),
              ),
            )
          : Column(
              children: [
                _Header(joined: wallet != null && _Balance.shows(wallet)),
                Expanded(child: list),
              ],
            ),
      bottomNavigationBar: HcTabBar(
        currentIndex: HcTabBar.walletIndex,
        requestsWaiting: ref.watch(requestsWaitingProvider),
        unreadMessages: ref.watch(unreadMessagesProvider),
        onSelected: (i) => context.go(Routes.forTab(i)),
      ),
    );
  }
}

/// SGD from cents, with a minus sign when the amount is below zero (a wallet
/// can go below zero once chargebacks exist).
String _money(int cents) =>
    cents < 0 ? '-${SgFormat.money(-cents)}' : SgFormat.money(cents);

/// The top of the screen's dark area on a phone (docs/brand.md, "One dark
/// area per screen").
class _Header extends StatelessWidget {
  const _Header({required this.joined});

  /// The balance carries on below it, so the bottom is square and the
  /// balance rounds off the dark area instead.
  final bool joined;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        MediaQuery.paddingOf(context).top + HiCoachShape.space16,
        HiCoachShape.space20,
        HiCoachShape.space16,
      ),
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: joined
            ? null
            : const BorderRadius.vertical(
                bottom: Radius.circular(HiCoachShape.radiusLg),
              ),
      ),
      child: Semantics(
        header: true,
        child: Text(
          'Wallet',
          style: HiCoachText.title1.copyWith(color: c.paper),
        ),
      ),
    );
  }
}

class _WalletBody extends StatelessWidget {
  const _WalletBody({required this.wallet, required this.wide});

  final Wallet wallet;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = wallet;
    final balance = _Balance.shows(w);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        if (balance && !wide) _Balance(wallet: w),
        Padding(
          padding: EdgeInsets.fromLTRB(
            HiCoachShape.space20,
            wide ? 0 : HiCoachShape.space20,
            HiCoachShape.space20,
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
              if (!balance) ...[
                const HcEmptyStateCard(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'No earnings yet',
                  text:
                      'What you earn from each lesson shows here. You can '
                      'withdraw it 48 hours after the lesson ends, and '
                      'withdrawals are paid on Sundays.',
                ),
                const SizedBox(height: HiCoachShape.space16),
              ],
              if (w.owedLine != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: ExcludeSemantics(
                        child: Icon(
                          Icons.error_outline,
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
              if (w.notice != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: ExcludeSemantics(
                        child: Icon(
                          Icons.info_outline,
                          size: 16,
                          color: c.grey,
                        ),
                      ),
                    ),
                    const SizedBox(width: HiCoachShape.space8),
                    Expanded(
                      child: Text(
                        w.notice!,
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                    ),
                  ],
                ),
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
                        amount: _money(withdrawal.amountCents),
                        waiting: !withdrawal.paid,
                      ),
                  ],
                ),
              ],
              if (w.earnings.isNotEmpty) ...[
                const SizedBox(height: HiCoachShape.space24),
                const HcSectionLabel('Earnings'),
                const SizedBox(height: HiCoachShape.space8),
                HcList(
                  children: [
                    for (final earning in w.earnings)
                      _MoneyRow(
                        key: ValueKey('earning-${earning.id}'),
                        title: earning.title,
                        sub: _earningLine(earning),
                        amount: _money(earning.amountCents),
                        waiting: earning.availableOn != null,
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

  /// "Sun 6 Dec", or "Sat 12 Dec · available from Mon 14 Dec" while pending.
  static String _earningLine(WalletEarning earning) {
    final earned = SgFormat.day(SgFormat.toSingapore(earning.earnedAt));
    final from = earning.availableOn;
    return from == null
        ? earned
        : '$earned · available from ${SgFormat.day(from)}';
  }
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
    final amount = _money(w.withdraw.amountCents);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Withdraw $amount?'),
        content: Text(
          [
            'To be paid on ${SgFormat.day(w.withdraw.paidOn)}. A '
                "withdrawal can't be taken back.",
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
            child: const Text('Withdraw'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(walletProvider.notifier).withdraw();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Withdrawal made.')));
    } on ApiError catch (e) {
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Figure(
                  label: 'Available',
                  amount: _money(w.availableCents),
                  big: true,
                ),
              ),
              if (w.pendingCents != 0) ...[
                const SizedBox(width: HiCoachShape.space16),
                _Figure(
                  label: 'Pending',
                  amount: _money(w.pendingCents),
                  alignEnd: true,
                ),
              ],
            ],
          ),
          if (w.pending.isNotEmpty) ...[
            const SizedBox(height: HiCoachShape.space12),
            for (final day in w.pending)
              Text(
                day.line,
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
                        ),
                      )
                    : Text('Withdraw ${_money(w.withdraw.amountCents)}'),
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
          Text(
            amount,
            style: big
                ? HiCoachText.displayLarge.copyWith(color: c.emerald400)
                : HiCoachText.price.copyWith(color: c.paper),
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
                  Text(
                    title,
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                  Text(sub, style: HiCoachText.label.copyWith(color: c.grey)),
                ],
              ),
            ),
            const SizedBox(width: HiCoachShape.space12),
            Text(
              amount,
              style: HiCoachText.price.copyWith(
                color: waiting ? c.grey : c.ink,
              ),
            ),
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
        icon: Icons.account_balance_outlined,
        title: 'Bank account',
        sub: bank.line,
        trailing: TextButton(
          onPressed: () => context.push(Routes.settingsBankAccount),
          child: Text(bank.needed ? 'Add' : 'Change'),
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
