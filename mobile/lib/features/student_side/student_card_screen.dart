import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/link_line.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/page_band.dart';
import '../../core/widgets/whole_text.dart';
import 'booking_steps.dart';
import 'card_form.dart';
import 'card_models.dart';
import 'follows_others.dart';
import 'student_lesson_screen.dart'
    show StudentFact, StudentNotice, StudentPageBand;
import 'student_page.dart';
import 'student_providers.dart';

// "Your card" and "Approve your payment" in the app (piece A5; design/student,
// Card, Card-none and Card-owed; docs/api/README.md, "Your card" and
// "Approving a payment with the bank"). Every word and amount is the API's.
// The card is typed into Airwallex's own card screen (card_form.dart), which
// the browser build never opens: there the API's `browser_line` links to
// hicoach.app instead.

/// The refusals after which the approval screen is read again: it now says
/// there is nothing (more) to approve, or another amount.
const _approvalGone = {
  'nothing_to_approve',
  'payment_let_go',
  'class_full',
  'class_closed',
  'amount_changed',
  'money_taken',
};

/// The same for "Your card": some of it may have been paid, payments were
/// switched off, or another amount is owed (a card added is saved then).
const _cardStale = {
  'payment_not_taken',
  'payment_let_go',
  'cards_off',
  'amount_changed',
};

/// What a refusal under a button says: the API's sentence, or for Airwallex's
/// screen its own sentence, else [failedLine].
String cardFailure(Object error, String? failedLine) => switch (error) {
  CardFormFailed(:final message?) when message.trim().isNotEmpty => message,
  CardFormFailed() => failedLine ?? refusalMessage(error),
  _ => refusalMessage(error),
};

/// Whether the server answered no to a finished card form. Without an answer
/// (no connection, a server or Airwallex out of reach, too many tries) the
/// same form's intent is sent again, which the server answers the same.
bool _turnedDown(ApiError e) => e.status ~/ 100 == 4 && e.status != 429;

/// Opens [url] in the phone's browser, or a new tab in the browser build.
void _openWeb(WidgetRef ref, String url) {
  final uri = Uri.tryParse(url);
  if (uri != null) ref.read(sharingProvider).open(uri);
}

/// The button pressed last, so its refusal is said under it.
enum _At { pay, add }

/// "Your card", from Account: what is owed with "Pay now" and each payment
/// the bank wants to approve, the saved card or the line for none, and "Add
/// a card" or "Use a different card", which opens Airwallex's card screen.
/// One request at a time: the buttons are off while one is on its way.
/// With [asking] it says which request the card is for. With [closes] it goes
/// back to what needed the card once one is saved and nothing is owed.
class StudentCardScreen extends ConsumerStatefulWidget {
  const StudentCardScreen({super.key, this.asking, this.closes = false});

  final AskingCard? asking;
  final bool closes;

  @override
  ConsumerState<StudentCardScreen> createState() => _StudentCardScreenState();
}

class _StudentCardScreenState extends ConsumerState<StudentCardScreen>
    with FollowsOthers {
  /// The button whose request is on its way; null when none is.
  _At? _busy;

  /// Airwallex's screen has closed and the server is keeping the card: the
  /// button says its own words again, with a spinner.
  bool _saving = false;

  /// The API's refusal, or Airwallex's, and the button it is said under.
  ({_At at, String message})? _refusal;

  /// "Paid. Thank you."
  String? _notice;

  /// The card typed in last, by its intent, while the server hasn't answered
  /// for it: the next tap sends it again, not a new form.
  String? _unanswered;

  void _clear() {
    _refusal = null;
    _notice = null;
  }

  Future<void> _run(_At at, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() {
      _busy = at;
      _clear();
    });
    final messenger = ScaffoldMessenger.of(context);
    final failedLine = ref.read(cardScreenProvider).value?.formFailedLine;
    try {
      await keepUntilDone(context, cardScreenProvider, action);
    } on Object catch (e) {
      // A 401 is a sign-out the session is already acting on.
      if (e is ApiError && e.status == 401) return;
      final message = cardFailure(e, failedLine);
      if (saidOnceClosed(this, messenger, message)) return;
      setState(() => _refusal = (at: at, message: message));
      if (e is ApiError && _cardStale.contains(e.code)) {
        ref.invalidate(cardScreenProvider);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _saving = false;
        });
      }
    }
  }

  /// Airwallex's card screen, then the server checks and keeps the card.
  /// Closed halfway, nothing was saved and nothing is sent.
  void _addCard(CardForm form) => _run(_At.add, () async {
    final control = ref.read(cardScreenProvider.notifier);
    // As the screen said when the button was pressed: it can be read again
    // under Airwallex's.
    final shown = ref.read(cardScreenProvider).value?.shownCents;
    final messenger = ScaffoldMessenger.of(context);
    String? paid;
    String? notPaid;
    if (_unanswered == null) {
      final session = await control.setup();
      // Left while it was opening: no form over another screen.
      if (!stillOpen(this)) return;
      if (session != null) {
        if (await form.open(session) == CardFormEnd.closed) return;
        _unanswered = session.intentId;
      }
    }
    // Null: a card added before was found, and no form was needed.
    if (_unanswered case final intent?) {
      if (mounted) setState(() => _saving = true);
      try {
        (:paid, :notPaid) = await control.save(intent, shownCents: shown);
        _unanswered = null;
      } on ApiError catch (e) {
        if (_turnedDown(e)) _unanswered = null;
        rethrow;
      }
    }
    final said = paid ?? notPaid;
    if (said != null && saidOnceClosed(this, messenger, said)) return;
    if (!mounted || !stillOpen(this)) return;
    if (widget.closes && ref.read(cardScreenProvider).value?.owed == null) {
      if (paid != null) sayNotice(messenger, paid);
      leaveSaved(context, Routes.studentAccount, true);
      return;
    }
    setState(() {
      _notice = paid;
      if (notPaid case final message?) {
        _refusal = (at: _At.add, message: message);
      }
    });
  });

  Future<void> _refresh() async {
    setState(_clear);
    final before = ref.read(cardScreenProvider).value?.card;
    final now = await ref.refresh(cardScreenProvider.future);
    // The card whose answer was lost had been saved.
    if (now.card != before) _unanswered = null;
  }

  @override
  bool get halfDone => _busy != null;

  @override
  Future<void> readAgain() async {
    final read = await ref.read(cardScreenProvider.notifier).follow();
    if (read == null || !mounted) return;
    final (:before, :now) = read;
    // Paid meanwhile: that a payment was unsure is no longer news.
    if (now.owed == null && _refusal?.at == _At.pay) {
      setState(() => _refusal = null);
    }
    if (now.card != before.card) _unanswered = null;
    final pay = (before.owed?.payButton, now.owed?.payButton);
    if (pay case (final was?, final label?) when was != label) {
      setState(() {
        _clear();
        _refusal = (
          at: _At.pay,
          message: 'What you owe changed. Check it before you pay.',
        );
      });
    }
  }

  /// "Pay S$80 now". A payment the bank wants to approve opens its screen
  /// at once. Left meanwhile, what came of it is said over the page they are on.
  void _pay() => _run(_At.pay, () async {
    final messenger = ScaffoldMessenger.of(context);
    final shown = ref.read(cardScreenProvider).value?.shownCents;
    final answer = await ref
        .read(cardScreenProvider.notifier)
        .pay(shownCents: shown);
    final said =
        answer.notice ??
        answer.screen.owed?.lines
            .where((line) => line.approve != null)
            .firstOrNull
            ?.line;
    if (said != null && saidOnceClosed(this, messenger, said)) return;
    if (!mounted || !stillOpen(this)) return;
    setState(() => _notice = answer.notice);
    if (answer.approve?.route case final route?) await context.push(route);
  });

  void _approve(ApproveLink approve) {
    final route = approve.route;
    if (_busy != null || route == null) return;
    setState(_clear);
    context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    followOthers();
    final c = context.colors;
    final state = ref.watch(cardScreenProvider);
    final screen = state.value;
    final form = ref.watch(cardFormProvider);
    final refusal = _refusal;
    Widget? refusalAt(_At at) => refusal != null && refusal.at == at
        ? StudentRefusal(refusal.message)
        : null;
    return StudentBandPage(
      onRefresh: _refresh,
      band: StudentPageBand(
        when: screen?.title ?? 'Your card',
        back: Routes.studentAccount,
      ),
      children: switch (screen) {
        null => [
          StudentNotLoaded(
            state: state,
            failed: "Couldn't load your card.",
            onRetry: () => ref.invalidate(cardScreenProvider),
          ),
        ],
        CardScreen(paymentsOn: false) => [
          if (screen.offLine case final line?)
            Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
        ],
        _ => [
          if (_notice case final notice?) StudentNotice(notice),
          if (screen.owed case final owed?)
            _OwedBox(
              owed: owed,
              paying: _busy == _At.pay,
              onPay: _busy == null ? _pay : null,
              onApprove: _busy == null ? _approve : null,
              onHelp: (url) => _openWeb(ref, url),
              refusal: refusalAt(_At.pay),
            )
          // Nothing is owed any more: what came of the press is still said.
          else
            ?refusalAt(_At.pay),
          if (screen.lastFailed case final failed?) _LastFailed(failed),
          if (widget.asking case final asking?) _Asking(asking),
          if (screen.card case final card?)
            _SavedCard(card)
          else if (widget.asking?.noneLine ?? screen.noneLine case final line?)
            Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
          // The browser build can't open Airwallex's screen: the card is
          // added on hicoach.app.
          if (form == null) ...[
            if ((screen.browserLine, screen.webUrl) case (
              final line?,
              final url?,
            ))
              HcLinkLine(
                icon: Symbols.open_in_new_rounded,
                label: line,
                onTap: () => _openWeb(ref, url),
              ),
          ] else if (screen.addButton case final label?)
            _AddButton(
              // "Opening the card form" while Airwallex's screen opens; then
              // the button's words with a spinner while the server saves.
              label: _busy == _At.add && !_saving
                  ? screen.openingLabel ?? label
                  : label,
              spinning: _busy == _At.add && _saving,
              // The one Emerald button is "Pay now" while it shows, else
              // adding a card when there is none or it has expired.
              primary:
                  screen.owed?.payButton == null &&
                  (screen.card == null || screen.card?.expiredLine != null),
              onPressed: _busy == null ? () => _addCard(form) : null,
            ),
          ?refusalAt(_At.add),
          if (screen.factsLine case final line?)
            Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
        ],
      },
    );
  }
}

/// "S$80 to pay": amber, as anything that needs the person's answer. Each
/// line with "Approve it with your bank" where the bank wanted to, the hint,
/// "Pay S$80 now", and "Message HiCoach" for what only HiCoach can take.
class _OwedBox extends StatelessWidget {
  const _OwedBox({
    required this.owed,
    required this.paying,
    required this.onPay,
    required this.onApprove,
    required this.onHelp,
    required this.refusal,
  });

  final Owed owed;
  final bool paying;

  /// Null while a request is on its way.
  final VoidCallback? onPay;
  final void Function(ApproveLink)? onApprove;
  final void Function(String url) onHelp;
  final Widget? refusal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final onApprove = this.onApprove;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.amberSoft,
          border: Border.all(color: c.amber),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: [
            Semantics(
              header: true,
              child: HcWholeWords(
                owed.title,
                style: HiCoachText.title2.copyWith(color: c.amberDeep),
              ),
            ),
            for (final line in owed.lines) ...[
              Text(
                SgFormat.wholeTimes(line.line),
                style: HiCoachText.bodyText.copyWith(color: c.amberDeep),
              ),
              if (line.approve case final approve?)
                OutlinedButton(
                  onPressed: onApprove == null
                      ? null
                      : () => onApprove(approve),
                  style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                  child: HcWholeWords(
                    approve.label,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
            if (owed.hint case final hint?)
              Text(hint, style: HiCoachText.label.copyWith(color: c.amberDeep)),
            if (owed.payButton case final label?)
              FilledButton(
                onPressed: onPay,
                child: _ButtonWords(label, spinning: paying),
              ),
            if (owed.help case final help?)
              OutlinedButton(
                onPressed: () => onHelp(help.url),
                style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                child: Text(help.label, textAlign: TextAlign.center),
              ),
            ?refusal,
          ],
        ),
      ),
    );
  }
}

/// The last payment tried on the card, when it didn't go through: what it was
/// for, when and why, with the way to that lesson or class.
class _LastFailed extends StatelessWidget {
  const _LastFailed(this.failed);

  final LastFailed failed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcList(
      children: [
        Padding(
          padding: const EdgeInsets.all(HiCoachShape.space16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              Semantics(
                header: true,
                child: HcWholeWords(
                  failed.title,
                  style: HiCoachText.title2.copyWith(color: c.ink),
                ),
              ),
              Text(
                SgFormat.wholeTimes(failed.line),
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
              OutlinedButton(
                onPressed: () => context.push(failed.address),
                child: HcWholeWords(failed.button, textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The request that waits for the card: who it goes to, its times and what
/// is held once it is sent.
class _Asking extends StatelessWidget {
  const _Asking(this.asking);

  final AskingCard asking;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        BookingSteps(steps: asking.steps, at: 1),
        Text(
          SgFormat.wholeTimes(asking.line),
          style: HiCoachText.bodyText.copyWith(color: c.ink),
        ),
        HcList(
          children: [
            Padding(
              padding: const EdgeInsets.all(HiCoachShape.space16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: HiCoachShape.space8,
                children: [
                  for (final time in asking.times)
                    Text(
                      time,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                  Text(
                    asking.moneyLine,
                    style: HiCoachText.label.copyWith(color: c.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The saved card on a Paper card: "Visa ending 4242", "Expires 12/30", and
/// the expired line in Danger when it has.
class _SavedCard extends StatelessWidget {
  const _SavedCard(this.card);

  final ({String label, String expiryLine, String? expiredLine}) card;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        HcList(
          children: [
            MergeSemantics(
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space16,
                  vertical: HiCoachShape.space12,
                ),
                color: c.paper,
                child: Row(
                  spacing: HiCoachShape.space8,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Symbols.credit_card_rounded,
                        size: 20,
                        color: c.grey,
                      ),
                    ),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: HiCoachShape.space8,
                        children: [
                          Text(
                            card.label,
                            style: HiCoachText.labelStrong.copyWith(
                              color: c.ink,
                            ),
                          ),
                          Text(
                            card.expiryLine,
                            style: HiCoachText.label.copyWith(color: c.grey),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (card.expiredLine case final line?)
          Text(line, style: HiCoachText.labelStrong.copyWith(color: c.danger)),
      ],
    );
  }
}

/// A button's words, with a spinner before them while the server works.
class _ButtonWords extends StatelessWidget {
  const _ButtonWords(this.label, {required this.spinning});

  final String label;
  final bool spinning;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: HiCoachShape.space8,
    children: [
      if (spinning)
        SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: context.colors.grey,
          ),
        ),
      Flexible(child: Text(label, textAlign: TextAlign.center)),
    ],
  );
}

/// "Add a card" (Emerald) or "Use a different card" (on Paper).
class _AddButton extends StatelessWidget {
  const _AddButton({
    required this.label,
    required this.spinning,
    required this.primary,
    required this.onPressed,
  });

  final String label;
  final bool spinning;
  final bool primary;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final words = _ButtonWords(label, spinning: spinning);
    return primary
        ? FilledButton(onPressed: onPressed, child: words)
        : OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              backgroundColor: context.colors.paper,
            ),
            child: words,
          );
  }
}

/// "Approve your payment" for a lesson or a class place, at [path] in the
/// API: the deadline, When, For and Amount, what is held or taken, and the
/// button that opens Airwallex's screen for the bank's approval. Once the
/// server has the hold (`{done: true}`) it goes back to the screen that
/// opened it, which reads again; with another place joined with this one
/// still to approve (`next`), that place's screen opens first.
class StudentPaymentScreen extends ConsumerStatefulWidget {
  const StudentPaymentScreen({super.key, required this.path});

  final String path;

  @override
  ConsumerState<StudentPaymentScreen> createState() =>
      _StudentPaymentScreenState();
}

class _StudentPaymentScreenState extends ConsumerState<StudentPaymentScreen>
    with FollowsOthers {
  bool _busy = false;

  /// Airwallex's screen has closed and the server is checking the hold.
  bool _finishing = false;
  String? _refusal;

  /// The payment approved last, by its intent, while the server hasn't
  /// answered for it: the next tap asks again, with no second approval.
  String? _unanswered;

  AsyncNotifierProvider<PaymentScreenController, PaymentScreen> get _provider =>
      paymentScreenProvider(widget.path);

  void _back() => leavePage(context, Routes.studentCard);

  Future<void> _approve(PaymentScreen screen, CardForm form) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await keepUntilDone(context, _provider, () => _askBank(screen, form));
    } on Object catch (e) {
      if (e is ApiError && _turnedDown(e)) _unanswered = null;
      if (e is ApiError && e.status == 401) return;
      final message = cardFailure(e, screen.failedLine);
      if (saidOnceClosed(this, messenger, message)) return;
      setState(() => _refusal = message);
      if (e is ApiError && _approvalGone.contains(e.code)) {
        ref.invalidate(_provider);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _finishing = false;
        });
      }
    }
  }

  Future<void> _askBank(PaymentScreen screen, CardForm form) async {
    final messenger = ScaffoldMessenger.of(context);
    final control = ref.read(_provider.notifier);
    if (_unanswered == null) {
      final session = await control.setup(shownCents: screen.shownCents);
      // Left while it was opening: no form over another screen.
      if (!stillOpen(this)) return;
      if (await form.open(session) == CardFormEnd.closed) return;
      _unanswered = session.intentId;
    }
    if (mounted) setState(() => _finishing = true);
    final (:notice, :next) = await control.finish(_unanswered!);
    _unanswered = null;
    if (notice != null) sayNotice(messenger, notice);
    // Another lesson or place waits for the bank: its approval first, then
    // back from both.
    if (next != null && mounted && stillOpen(this)) await context.push(next);
    if (mounted && stillOpen(this)) leaveSaved(context, Routes.studentCard);
  }

  @override
  bool get halfDone => _busy;

  @override
  Future<void> readAgain() async {
    final read = await ref.read(_provider.notifier).follow();
    if (read == null || !mounted) return;
    final (:before, :now) = read;
    final same = listEquals(
      [for (final row in before.rows) row.value],
      [for (final row in now.rows) row.value],
    );
    if (same || before.button == null || now.button == null) return;
    setState(
      () => _refusal = 'This payment changed. Check it before you approve it.',
    );
  }

  @override
  Widget build(BuildContext context) {
    followOthers();
    final c = context.colors;
    final state = ref.watch(_provider);
    final screen = state.value;
    final form = ref.watch(cardFormProvider);
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(_provider.future);
      },
      band: StudentPageBand(
        when: screen?.title,
        about: screen == null ? null : '${screen.about}\n${screen.coachName}',
        back: Routes.studentCard,
      ),
      children: screen == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load this payment.",
                onRetry: () => ref.invalidate(_provider),
              ),
            ]
          : [
              if (screen.deadlineLine case final line?)
                Text(
                  SgFormat.wholeTimes(line),
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
              if (screen.rows.isNotEmpty)
                HcList(
                  children: [for (final row in screen.rows) StudentFact(row)],
                ),
              if (screen.nothingLine case final line?)
                Text(
                  SgFormat.wholeTimes(line),
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              if (screen.moneyLine case final line?)
                Text(
                  SgFormat.wholeTimes(line),
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              if (_refusal case final refusal?) StudentRefusal(refusal),
              // The browser build can't open Airwallex's screen: the payment
              // is approved on hicoach.app.
              if (form == null) ...[
                if (screen.browserLine case final line?)
                  HcLinkLine(
                    icon: Symbols.open_in_new_rounded,
                    label: line,
                    onTap: () => _openWeb(ref, screen.webUrl),
                  ),
              ] else if (screen.button case final label?)
                FilledButton(
                  onPressed: _busy ? null : () => _approve(screen, form),
                  child: _ButtonWords(
                    _busy && !_finishing ? screen.openingLabel : label,
                    spinning: _finishing,
                  ),
                ),
              if (screen.button != null)
                TextButton(
                  onPressed: _busy ? null : _back,
                  child: Text(screen.notNowLabel),
                ),
              Text(
                screen.factsLine,
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            ],
    );
  }
}
