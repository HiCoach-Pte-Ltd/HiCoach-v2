import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import 'booking_details.dart' show BookingRowHead, PromoCodeField;
import 'booking_models.dart' show PromoRow;
import 'card_form.dart';
import 'follows_others.dart';
import 'package_models.dart';
import 'student_card_screen.dart' show cardFailure;
import 'student_lesson_screen.dart' show StudentFact, StudentPageBand;
import 'student_page.dart';
import 'student_providers.dart';

/// A package the coach sent (spec, "Buying a package"; hicoach.app/p/CODE),
/// in every state the API gives, in its words and order: the coach, the
/// package's rows and what the credit is for, then buying it with the saved
/// card ("Renew automatically", "Promo code" while the coach has one for
/// packages, what paying does, the button), or what stops that for now with
/// its button to hicoach.app. When the bank wants to approve the payment, that
/// step takes the buying box's place, on Airwallex's screen in the app (the
/// app in a browser goes to hicoach.app). Bought, it offers booking the coach.
class StudentPackageLinkScreen extends ConsumerStatefulWidget {
  const StudentPackageLinkScreen({super.key, required this.code});

  final String code;

  @override
  ConsumerState<StudentPackageLinkScreen> createState() =>
      _StudentPackageLinkScreenState();
}

class _StudentPackageLinkScreenState
    extends ConsumerState<StudentPackageLinkScreen>
    with FollowsOthers {
  /// On its way: the button is off until it lands, so a double tap buys
  /// once.
  bool _sending = false;

  /// "Buy another?" is over the page.
  bool _asking = false;

  /// The box as ticked; null until it is touched, so it starts as the API
  /// says.
  bool? _autoRenew;

  /// Why the last Pay was refused, and the hicoach.app page that fixes it (a
  /// card, money owed, the bank's approval) when there is one. One about the
  /// promo code ([promo]) is said under its box.
  ({String message, String? webUrl, bool promo})? _refusal;

  /// The bank wants to approve the payment: its step, with the box, the
  /// price and how long the credit lasts as Pay sent them. Null while it
  /// doesn't, and after "Not now".
  ({PackageApproval step, bool autoRenew, PackageShown shown, PackageHad had})?
  _approval;

  /// Airwallex's screen has closed and the server is checking the payment.
  bool _finishing = false;

  /// Why the approval didn't go through, said in its step.
  String? _approvalRefusal;

  /// The promo code as typed; the server reads it and says what it does.
  final _promo = TextEditingController();
  bool _promoOpen = false;

  /// Runs out once the promo code has stopped being typed.
  Timer? _promoWait;

  /// The price is being asked for with the code typed: Pay waits for it.
  bool _pricing = false;
  bool _priceFailed = false;

  AsyncNotifierProvider<PackageLinkController, PackageLinkPage> get _provider =>
      packageLinkProvider(widget.code);

  @override
  void dispose() {
    _promoWait?.cancel();
    _promo.dispose();
    super.dispose();
  }

  /// The promo code typed: the price is asked for again once the typing
  /// stops. What was refused about the code before goes.
  void _promoTyped() {
    _promoWait?.cancel();
    _promoWait = Timer(const Duration(milliseconds: 400), _readPrice);
    setState(() {
      _pricing = true;
      _priceFailed = false;
      if (_refusal?.promo ?? false) _refusal = null;
    });
  }

  Future<void> _readPrice() async {
    _promoWait?.cancel();
    final code = _promo.text.trim();
    setState(() {
      _pricing = true;
      _priceFailed = false;
    });
    var failed = false;
    try {
      await ref.read(_provider.notifier).price(code);
    } on Object catch (e) {
      // A 401 is a sign-out the session is already acting on.
      if (!mounted || (e is ApiError && e.status == 401)) return;
      // No longer this login's: the page says so.
      if (e is ApiError && e.status == 404) {
        ref.invalidate(_provider);
      } else {
        failed = true;
      }
    }
    // Typed over meanwhile: the newer code's answer ends the wait.
    if (!mounted || code != _promo.text.trim()) return;
    setState(() {
      _pricing = false;
      _priceFailed = failed;
    });
  }

  /// The card in the app, then the page read again; anything else (the bank's
  /// approval, for the app in a browser) on hicoach.app.
  Future<void> _open(String url) async {
    setState(() => _refusal = null);
    await openFix(
      GoRouter.of(context),
      ref.read(sharingProvider),
      url,
      messenger: ScaffoldMessenger.of(context),
    );
    if (mounted) ref.invalidate(_provider);
  }

  /// [had]: the page's, or the question's once they said "Buy another".
  Future<void> _buy(
    String apiPath,
    bool autoRenew,
    PackageShown shown,
    PackageHad had,
  ) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final control = ref.read(_provider.notifier);
    final asksBank = ref.read(cardFormProvider) != null;
    PackageAnother? another;
    await keepUntilDone(context, _provider, () async {
      try {
        final notice = await control.buy(
          apiPath,
          autoRenew: autoRenew,
          shown: shown,
          had: had,
        );
        // Still here: the page's own first line now says it.
        if (saidOnceClosed(this, messenger, notice)) return;
        setState(() => _sending = false);
      } on Object catch (e) {
        // A 401 is a sign-out the session is already acting on.
        if (e is ApiError && e.status == 401) return;
        // They still have credit of it: asked below, while they are here.
        if (e is ApiError && stillOpen(this)) {
          if (e.details['another'] case final Map<String, dynamic> asked) {
            another = PackageAnother.fromJson(asked);
            return;
          }
        }
        final step = e is ApiError ? e.details['approve'] : null;
        // The bank's approval, in the app where it can open Airwallex's screen.
        if (step is! Map<String, dynamic> || !asksBank) {
          return _refused(e, messenger, control);
        }
        if (saidOnceClosed(this, messenger, e)) return;
        setState(() {
          _sending = false;
          _approvalRefusal = null;
          _approval = (
            step: PackageApproval.fromJson(step),
            autoRenew: autoRenew,
            shown: shown,
            had: had,
          );
        });
      }
    });
    if (another case final asked? when mounted) {
      setState(() {
        _sending = false;
        _asking = true;
      });
      final yes = await showLessonSheet<bool>(
        context,
        (_) => SureSheet(
          title: asked.title,
          line: asked.line,
          label: asked.button,
          danger: false,
          keepLabel: asked.notNowLabel,
        ),
      );
      if (!mounted) return;
      setState(() => _asking = false);
      if (yes ?? false) {
        await _buy(apiPath, autoRenew, shown, asked.had);
      } else {
        // The page may be from before they had it: it says what they have.
        ref.invalidate(_provider);
      }
    }
  }

  /// The buying box again, with why above it. A lost answer may have been a
  /// yes: the page is read again, and one that now reads as bought says so.
  /// Left meanwhile, either is said over the page they are on.
  Future<void> _refused(
    Object e,
    ScaffoldMessengerState messenger,
    PackageLinkController control,
  ) async {
    if (answerLost(e)) {
      final now = await control.readAgain();
      if (now != null && now.bookButton != null) {
        if (saidOnceClosed(this, messenger, now.intro ?? now.title)) return;
        return setState(() {
          _sending = false;
          _approval = null;
        });
      }
    }
    if (saidOnceClosed(this, messenger, e)) return;
    final webUrl = e is ApiError ? e.details['web_url'] as String? : null;
    final promo = e is ApiError && e.code == 'promo_code';
    // Closed meanwhile, no longer this login's, the price or how long the
    // credit lasts changed, or the code can't be used any more: the page says
    // how it stands now.
    if (e is ApiError &&
        (e.status == 404 || (e.status == 409 && webUrl == null) || promo)) {
      ref.invalidate(_provider);
    }
    setState(() {
      _sending = false;
      _approval = null;
      if (promo) _promoOpen = true;
      _refusal = e is ApiError && e.status == 404
          ? null
          : (message: refusalMessage(e), webUrl: webUrl, promo: promo);
    });
  }

  /// "Approve with your bank": Airwallex's screen, then the server asks
  /// Airwallex what happened. Closed halfway, nothing is sent or taken.
  Future<void> _approve(
    ({PackageApproval step, bool autoRenew, PackageShown shown, PackageHad had})
    approval,
    CardForm form,
  ) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _approvalRefusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final step = approval.step;
    final control = ref.read(_provider.notifier);
    await keepUntilDone(context, _provider, () async {
      try {
        final started = await control.startApproval(
          step,
          autoRenew: approval.autoRenew,
          shown: approval.shown,
          had: approval.had,
        );
        var notice = started.notice;
        if (started.session case final session?) {
          // Left while it was opening: the bank isn't asked over another page.
          if (!stillOpen(this)) return;
          if (await form.open(session) == CardFormEnd.closed) return;
          if (mounted) setState(() => _finishing = true);
          notice = await control.finishApproval(step, session.intentId);
        }
        if (notice != null && saidOnceClosed(this, messenger, notice)) return;
        setState(() => _approval = null);
      } on Object catch (e) {
        if (e is ApiError && e.status == 401) return;
        if (e is ApiError && !_canApproveAgain(e)) {
          return _refused(e, messenger, control);
        }
        // The answer may be all that was lost: the page then reads as bought.
        if (!stillOpen(this) && answerLost(e)) {
          return _refused(e, messenger, control);
        }
        final message = cardFailure(e, step.failedLine);
        if (saidOnceClosed(this, messenger, message)) return;
        setState(() => _approvalRefusal = message);
        if (_finishing) ref.invalidate(_provider);
      } finally {
        if (mounted) {
          setState(() {
            _sending = false;
            _finishing = false;
          });
        }
      }
    });
  }

  /// Whether the bank's step is still the way on after [e]: the bank or the
  /// card said no, or the server couldn't be asked just now. Anything else (the
  /// price changed, the link closed) goes back to the buying box.
  static bool _canApproveAgain(ApiError e) =>
      const {'payment_not_approved', 'card_not_singapore'}.contains(e.code) ||
      !const {404, 409, 422}.contains(e.status);

  /// The bank's step is for the price Pay sent, so it stays as it is.
  @override
  bool get halfDone => _sending || _asking || _approval != null || _pricing;

  @override
  Future<void> readAgain() async {
    final read = await ref.read(_provider.notifier).follow();
    if (read == null || !mounted) return;
    final (:before, :now) = read;
    setState(() {
      _priceFailed = false;
      if ((before.buy?.shownCents, now.buy?.shownCents)
          case (final was?, final price?) when was != price) {
        _refusal = (
          message: 'The price changed. Check it before you pay.',
          webUrl: null,
          promo: false,
        );
      } else if ((before.buy?.shown, now.buy?.shown)
          case (final was?, final credit?) when was != credit) {
        _refusal = (
          message:
              'How long the credit lasts has changed. Check it before you pay.',
          webUrl: null,
          promo: false,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    followOthers();
    final c = context.colors;
    final state = ref.watch(_provider);
    final error = state.error;
    final gone = error is ApiError && error.status == 404;
    final page = gone ? null : state.value;
    return StudentBandPage(
      onRefresh: () {
        setState(() {
          _refusal = null;
          _priceFailed = false;
          // The price may have changed: Pay again, at the one read now.
          if (!_sending) _approval = null;
        });
        return ref.refresh(_provider.future);
      },
      band: StudentPageBand(
        when: page?.title,
        about: page?.intro,
        back: Routes.studentHome,
        told: true,
      ),
      children: page == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load this package.",
                onRetry: () => ref.invalidate(_provider),
              ),
            ]
          : [
              // One about the promo code is under its box, while there is one.
              if (_refusal case final refusal?
                  when !refusal.promo || page.buy?.promo == null) ...[
                StudentRefusal(refusal.message),
                if (refusal.webUrl case final url?)
                  FilledButton(
                    onPressed: () => _open(url),
                    child: Text(fixButtonFor(url)),
                  ),
              ],
              PackageCoachRow(
                name: page.coachName,
                photoUrl: page.coachPhotoUrl,
              ),
              if (page.deal case final deal?) PackageDealBox(deal),
              if (page.rows.isNotEmpty)
                HcList(
                  children: [for (final row in page.rows) StudentFact(row)],
                ),
              if (page.terms case final terms?)
                Text(terms, style: HiCoachText.label.copyWith(color: c.ink2)),
              if (page.buy case final buy?)
                switch ((_approval, ref.watch(cardFormProvider))) {
                  (final approval?, final form?) => _approvalBox(
                    approval,
                    form,
                  ),
                  _ => _buyBox(buy),
                },
              if (page.bookButton case final label?)
                FilledButton(
                  onPressed: () =>
                      context.push(Routes.studentBook(page.coachSlug)),
                  child: Text(label, textAlign: TextAlign.center),
                ),
            ],
    );
  }

  /// The bank's approval, in the buying box's place.
  Widget _approvalBox(
    ({PackageApproval step, bool autoRenew, PackageShown shown, PackageHad had})
    approval,
    CardForm form,
  ) {
    final c = context.colors;
    final step = approval.step;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        key: const ValueKey('package-approval'),
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.paper,
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: [
            // It takes Pay's place, so it is read out as it comes.
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                step.line,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
            // Its own node, so it is read out without the card's facts.
            if (_approvalRefusal case final refusal?)
              Semantics(container: true, child: StudentRefusal(refusal)),
            FilledButton(
              onPressed: _sending ? null : () => _approve(approval, form),
              child: _finishing
                  ? StudentSending(label: step.button)
                  : Text(
                      _sending ? step.openingLabel : step.button,
                      textAlign: TextAlign.center,
                    ),
            ),
            TextButton(
              onPressed: _sending
                  ? null
                  : () => setState(() => _approval = null),
              child: Text(step.notNowLabel),
            ),
            Semantics(
              container: true,
              child: Text(
                step.factsLine,
                style: HiCoachText.label.copyWith(color: c.ink2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The Buy step as hicoach.app's form has it, or what stops it.
  Widget _buyBox(PackageBuy buy) {
    final c = context.colors;
    final blocked = buy.blocked;
    final apiPath = buy.apiPath;
    final autoRenew =
        buy.autoRenewOffered && (_autoRenew ?? buy.autoRenewChecked);
    final quiet = HiCoachText.label.copyWith(color: c.ink2);
    // What the code typed does, then what paying does, as hicoach.app joins
    // them.
    final money = [?buy.promo?.line, ?buy.paymentLine].join(' ');
    // The box's edge to its words. The "Promo code" row goes without, so its
    // pressed colour runs edge to edge.
    Widget inset(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: HiCoachShape.space16),
      child: child,
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.paper,
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: blocked != null
              ? [
                  inset(
                    Text(
                      blocked.line,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                  ),
                  if ((blocked.button, blocked.webUrl) case (
                    final button?,
                    final url?,
                  ))
                    inset(
                      FilledButton(
                        onPressed: () => _open(url),
                        child: Text(button, textAlign: TextAlign.center),
                      ),
                    ),
                ]
              : [
                  // Its own Material: a ListTile can't draw its ink through
                  // the box's colour. Merged, so the words and the tick are
                  // read as one.
                  if (buy.autoRenewOffered)
                    inset(
                      MergeSemantics(
                        child: Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            value: autoRenew,
                            onChanged: _sending
                                ? null
                                : (on) =>
                                      setState(() => _autoRenew = on == true),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            activeColor: c.emerald700,
                            title: HcWholeWords(
                              buy.autoRenewLabel,
                              style: HiCoachText.bodyStrong.copyWith(
                                color: c.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (buy.autoRenewOffered)
                    inset(Text(buy.autoRenewHint, style: quiet)),
                  if (buy.promo case final promo?) _promoRow(promo),
                  if (_priceFailed)
                    inset(
                      Row(
                        spacing: HiCoachShape.space8,
                        children: [
                          const Expanded(
                            child: StudentRefusal("Couldn't load the price."),
                          ),
                          TextButton(
                            onPressed: _readPrice,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  else if (money.isNotEmpty)
                    inset(
                      // Its own node, so a new price is read out without
                      // the rest of the box.
                      Semantics(
                        container: true,
                        liveRegion: true,
                        child: Text(
                          money,
                          style: HiCoachText.label.copyWith(color: c.ink),
                        ),
                      ),
                    ),
                  if (buy.payingWith case final line?)
                    inset(
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: HiCoachShape.space8,
                        children: [
                          Text(line, style: quiet),
                          if (buy.cardUrl case final url?)
                            TextButton(
                              onPressed: () => _open(url),
                              style: TextButton.styleFrom(
                                foregroundColor: c.emerald700,
                              ),
                              child: const Text(
                                'Change',
                                semanticsLabel: 'Change your card',
                              ),
                            ),
                        ],
                      ),
                    ),
                  inset(
                    FilledButton(
                      // It waits for the price with the code typed, so it
                      // never names a price the code has changed.
                      onPressed:
                          _sending ||
                              _pricing ||
                              _priceFailed ||
                              apiPath == null
                          ? null
                          : () => _buy(apiPath, autoRenew, (
                              cents: buy.shownCents,
                              credit: buy.shown,
                              card: buy.shownCard,
                            ), buy.had),
                      child: _sending
                          ? StudentSending(label: buy.button)
                          : Text(buy.button, textAlign: TextAlign.center),
                    ),
                  ),
                ],
        ),
      ),
    );
  }

  /// "Promo code", the booking screen's row that opens: the code in its box,
  /// and under it why the server can't take it.
  Widget _promoRow(({PromoRow row, String? line, String? refusal}) promo) {
    final code = _promo.text.trim();
    // Nodes of their own: without that the row's tap and the code's box
    // would be read as the whole buying box's.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BookingRowHead(
            key: const ValueKey('package-promo-row'),
            name: promo.row.row,
            value: code.isNotEmpty ? code : promo.row.unset,
            set: code.isNotEmpty,
            open: _promoOpen,
            onTap: () => setState(() => _promoOpen = !_promoOpen),
          ),
          if (_promoOpen)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HiCoachShape.space16,
              ),
              child: PromoCodeField(
                row: promo.row,
                controller: _promo,
                enabled: !_sending,
                onTyped: _promoTyped,
                refusal:
                    promo.refusal ??
                    switch (_refusal) {
                      (:final message, promo: true, webUrl: _) => message,
                      _ => null,
                    },
              ),
            ),
        ],
      ),
    );
  }
}

/// The coach whose package it is, with their photo.
class PackageCoachRow extends StatelessWidget {
  const PackageCoachRow({
    super.key,
    required this.name,
    required this.photoUrl,
  });

  final String name;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) => Row(
    spacing: HiCoachShape.space12,
    children: [
      HcAvatar(name: name, photoUrl: photoUrl, size: 48),
      Expanded(
        child: Text(
          name,
          style: HiCoachText.bodyStrong.copyWith(color: context.colors.ink),
        ),
      ),
    ],
  );
}

/// A package priced as a discount off the coach's rate (Joshua, 20 Dec 2026:
/// "make them feel like they are getting a deal by doing strike offs"): the
/// discount as a label (a real fact, R-09), the rate's price crossed out
/// beside the price, and the saving. Read out as one sentence, since a screen
/// reader doesn't say that text is crossed out.
class PackageDealBox extends StatelessWidget {
  const PackageDealBox(this.deal, {super.key});

  final PackageDeal deal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      label:
          '${deal.badge}. Usually ${deal.was}, now ${deal.now}, '
          '${deal.anHour}. ${deal.line}',
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('package-deal'),
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.emerald50,
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space8,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: HiCoachShape.space8,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: c.emerald100,
                borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
              ),
              child: Text(
                deal.badge,
                style: HiCoachText.labelStrong.copyWith(color: c.emerald800),
              ),
            ),
            Wrap(
              spacing: HiCoachShape.space8,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text(
                  deal.was,
                  style: HiCoachText.bodyText.copyWith(
                    color: c.grey,
                    decoration: TextDecoration.lineThrough,
                    decorationColor: c.grey,
                    decorationThickness: 2,
                  ),
                ),
                Text(
                  deal.now,
                  style: HiCoachText.title2.copyWith(color: c.ink),
                ),
                Text(
                  deal.anHour,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ],
            ),
            Text(
              deal.line,
              style: HiCoachText.labelStrong.copyWith(color: c.emerald800),
            ),
          ],
        ),
      ),
    );
  }
}
