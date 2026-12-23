import 'package:airwallex_payment_flutter/types/environment.dart';

import '../../app/router.dart' show Routes;
import '../../core/models/json_fields.dart';
import 'student_models.dart' show LessonFact;
import 'student_providers.dart' show cardPath;

// What /api/v1/student/card and /api/v1/student/payments/... answer
// (docs/api/README.md, "Your card" and "Approving a payment with the bank",
// piece A5). Every word and amount is the server's; the app works out none.

/// A button that opens the app's approval screen: "Approve it with your
/// bank" on a line of what is owed, or "Approve the payment" under a
/// lesson's alert, with the screen's address in the API. Under a lesson still
/// owed for it is "See what's owed", which opens "Your card".
class ApproveLink {
  ApproveLink.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      apiPath = jsonString(j, 'api_path');

  final String label;

  /// `/api/v1/student/payments/lessons/<id>` or `.../class_places/<id>`, or
  /// `/api/v1/student/card`.
  final String apiPath;

  /// The app's screen for [apiPath], `/my/payments/lessons/<id>` or "Your
  /// card"; null for an address of any other shape, which then opens nothing.
  String? get route =>
      apiPath == cardPath ? Routes.studentCard : paymentRouteFor(apiPath);
}

/// Where the approvals are in the API.
const paymentsPath = '/api/v1/student/payments';

/// The app's approval screen for its address in the API ([apiPath],
/// `/api/v1/student/payments/lessons/<id>` or `.../class_places/<id>`):
/// `/my/payments/lessons/<id>`. Null for an address of any other shape.
String? paymentRouteFor(String apiPath) {
  final rest = apiPath.startsWith('$paymentsPath/')
      ? apiPath.substring(paymentsPath.length + 1).split('/')
      : const <String>[];
  return switch (rest) {
    [final kind, final id]
        when (kind == 'lessons' || kind == 'class_places') && id.isNotEmpty =>
      '/my/payments/$kind/$id',
    _ => null,
  };
}

/// "Your last payment didn't go through", what it was for and why, and the
/// button to that lesson or class with the app's address of it.
typedef LastFailed = ({
  String title,
  String line,
  String button,
  String address,
});

/// "Your card": the saved card, what is owed, and the words around them.
/// While payments are off on the server only [title] and [offLine] are set.
class CardScreen {
  CardScreen.fromJson(Map<String, dynamic> j)
    : paymentsOn = jsonBool(j, 'payments_on'),
      title = jsonString(j, 'title'),
      offLine = jsonOptString(j, 'off_line'),
      card = switch (jsonOptMap(j, 'card')) {
        final c? => (
          label: jsonString(c, 'label'),
          expiryLine: jsonString(c, 'expiry_line'),
          expiredLine: jsonOptString(c, 'expired_line'),
        ),
        null => null,
      },
      noneLine = jsonOptString(j, 'none_line'),
      owed = switch (jsonOptMap(j, 'owed')) {
        final o? => Owed.fromJson(o),
        null => null,
      },
      // Sent since 23 Dec 2026; an older server leaves it out.
      lastFailed = switch (j.containsKey('last_failed')
          ? jsonOptMap(j, 'last_failed')
          : null) {
        final f? => (
          title: jsonString(f, 'title'),
          line: jsonString(f, 'line'),
          button: jsonString(f, 'button'),
          address: jsonString(f, 'address'),
        ),
        null => null,
      },
      shownCents = jsonShownCents(j),
      addButton = jsonOptString(j, 'add_button'),
      openingLabel = jsonOptString(j, 'opening_label'),
      formFailedLine = jsonOptString(j, 'form_failed_line'),
      factsLine = jsonOptString(j, 'facts_line'),
      browserLine = jsonOptString(j, 'browser_line'),
      webUrl = jsonOptString(j, 'web_url'),
      wallets = j['wallets'] == null
          ? const []
          : jsonList(j, 'wallets', Wallet.fromJson);

  final bool paymentsOn;

  /// "Your card".
  final String title;

  /// "Cards can't be added here yet." while payments are off.
  final String? offLine;

  /// "Visa ending 4242", "Expires 12/30", and "This card has expired. ..."
  /// when it has; null with none saved.
  final ({String label, String expiryLine, String? expiredLine})? card;

  /// Said in place of the card while none is saved.
  final String? noneLine;

  /// What is still owed; null with nothing.
  final Owed? owed;

  /// The last payment on the card, when it didn't go through; else null.
  final LastFailed? lastFailed;

  /// What "Pay now", or a card added here, takes; sent back with either. 0
  /// with nothing owed.
  final int? shownCents;

  /// "Add a card" or "Use a different card".
  final String? addButton;

  /// The add button's words while Airwallex's card screen opens.
  final String? openingLabel;

  /// Said when Airwallex's screen fails without a sentence of its own.
  final String? formFailedLine;

  /// What is taken, where the card's details go, and Singapore cards only.
  final String? factsLine;

  /// In the browser build, in place of the add button: the card is added on
  /// hicoach.app ([webUrl]).
  final String? browserLine;
  final String? webUrl;

  /// Apple Pay and Google Pay, each only while it is switched on at the
  /// server; empty with neither.
  final List<Wallet> wallets;
}

/// Apple Pay or Google Pay on "Your card", and what its sheet is told.
class Wallet {
  Wallet.fromJson(Map<String, dynamic> j)
    : kind = jsonString(j, 'kind'),
      label = jsonString(j, 'label'),
      merchantName = jsonString(j, 'merchant_name'),
      failedLine = jsonString(j, 'failed_line'),
      apple = switch (jsonString(j, 'kind')) {
        applePay => (
          merchantId: jsonString(j, 'merchant_id'),
          countries: jsonStrings(j, 'countries'),
          laterLine: jsonString(j, 'later_line'),
        ),
        _ => null,
      };

  static const applePay = 'apple_pay';
  static const googlePay = 'google_pay';

  /// [applePay] or [googlePay].
  final String kind;

  /// "Pay with Google Pay".
  final String label;

  /// Who the sheet says is paid.
  final String merchantName;

  /// Said when the sheet can't open (no such wallet on this phone) or fails.
  final String failedLine;

  /// What only Apple's sheet takes: HiCoach's Merchant ID, the countries
  /// cards are taken from, and the line that says lessons are paid later.
  final ({String merchantId, List<String> countries, String laterLine})? apple;
}

/// The route's `extra` for "Your card" opened from something that needs a
/// card: it closes with true once one is saved. An [AskingCard] does the same.
const closeOnceSaved = true;

/// A request to a coach that only waits for a card (the `asking` of a
/// `card_needed` refusal): "Add a card and your booking goes to Daniel.",
/// the times asked for and what is held. "Your card" opened with one closes
/// with true once a card is saved, and the request is sent again.
class AskingCard {
  AskingCard.fromJson(Map<String, dynamic> j)
    : steps = j.containsKey('steps') ? jsonStrings(j, 'steps') : const [],
      line = jsonString(j, 'line'),
      noneLine = j.containsKey('none_line')
          ? jsonOptString(j, 'none_line')
          : null,
      times = jsonStrings(j, 'times'),
      moneyLine = jsonString(j, 'money_line'),
      shownCents = jsonShownCents(j);

  /// The booking's steps; the card is the second.
  final List<String> steps;
  final String line;

  /// In place of the card screen's own `none_line`: it names the credit that
  /// pays first. Null from a server that doesn't send it.
  final String? noneLine;
  final List<String> times;
  final String moneyLine;

  /// What [moneyLine] says the card pays, sent with the booking that waits.
  final int? shownCents;
}

/// `help`, a button to HiCoach's own WhatsApp chat. Read only when sent, so an
/// answer from before it existed loads.
({String label, String url})? helpLink(Map<String, dynamic> j) =>
    switch (j.containsKey('help') ? jsonOptMap(j, 'help') : null) {
      final h? => (label: jsonString(h, 'label'), url: jsonString(h, 'url')),
      null => null,
    };

/// "S$80 to pay": each thing owed, the hint, and "Pay S$80 now" (null
/// without a card that can be tried).
class Owed {
  Owed.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      lines = jsonList(
        j,
        'lines',
        (l) => (
          line: jsonString(l, 'line'),
          approve: switch (jsonOptMap(l, 'approve')) {
            final a? => ApproveLink.fromJson(a),
            null => null,
          },
        ),
      ),
      hint = jsonOptString(j, 'hint'),
      payButton = jsonOptString(j, 'pay_button'),
      help = helpLink(j);

  final String title;
  final List<({String line, ApproveLink? approve})> lines;
  final String? hint;
  final String? payButton;

  /// "Message HiCoach", its WhatsApp chat: only while something owed is paid
  /// by writing to HiCoach.
  final ({String label, String url})? help;
}

/// What "Pay now" answered: "Paid. Thank you." when all of it was taken (or
/// null), a payment the bank wants to approve now, and the screen as it is.
typedef PayAnswer = ({String? notice, ApproveLink? approve, CardScreen screen});

/// "Approve your payment": a lesson's or a class place's payment the bank
/// wants to approve with the person, or [nothingLine] once there is none.
class PaymentScreen {
  PaymentScreen.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      coachName = jsonString(jsonMap(j, 'coach'), 'name'),
      about = jsonString(j, 'about'),
      deadlineLine = jsonOptString(j, 'deadline_line'),
      rows = jsonList(
        j,
        'rows',
        (r) => LessonFact(jsonString(r, 'label'), jsonString(r, 'value')),
      ),
      nothingLine = jsonOptString(j, 'nothing_line'),
      moneyLine = jsonOptString(j, 'money_line'),
      button = jsonOptString(j, 'button'),
      shownCents = jsonShownCents(j),
      openingLabel = jsonString(j, 'opening_label'),
      failedLine = jsonString(j, 'failed_line'),
      factsLine = jsonString(j, 'facts_line'),
      notNowLabel = jsonString(j, 'not_now_label'),
      browserLine = jsonOptString(j, 'browser_line'),
      webUrl = jsonString(j, 'web_url');

  /// "Approve your payment", or "Fix your payment".
  final String title;
  final String coachName;

  /// "Tennis lesson", or the class's name.
  final String about;
  final String? deadlineLine;

  /// When, For and Amount.
  final List<LessonFact> rows;

  /// "There is nothing to approve for this lesson."; null while something
  /// waits.
  final String? nothingLine;
  final String? moneyLine;

  /// "Approve with your bank" or "Enter card details"; null with nothing to
  /// approve.
  final String? button;

  /// The amount to approve, sent back with the button.
  final int? shownCents;
  final String openingLabel;

  /// Said when Airwallex's screen fails without a sentence of its own.
  final String failedLine;
  final String factsLine;

  /// "Not now", which goes back.
  final String notNowLabel;

  /// In the browser build, in place of [button]: approve on hicoach.app
  /// ([webUrl]).
  final String? browserLine;
  final String webUrl;
}

/// What Airwallex's card screen needs, from `POST .../setup`, each value as
/// the server sent it: saving a card (`save_card`, nothing taken) or a
/// payment the bank approves (`payment`).
///
/// Nothing missing or unknown is guessed, since a guess could take money: an
/// unknown `kind` or `environment`, or a payment without `auto_capture` (the
/// package would take the amount at once), is a [FormatException].
class CardSession {
  CardSession.fromJson(Map<String, dynamic> j)
    : kind = switch (jsonString(j, 'kind')) {
        final k && ('save_card' || 'payment') => k,
        final other => throw FormatException('unknown session kind: $other'),
      },
      environment = switch (Environment.values.asNameMap()[jsonString(
        j,
        'environment',
      )]) {
        final e? => e,
        null => throw FormatException(
          'unknown environment: ${j['environment']}',
        ),
      },
      intentId = jsonString(j, 'intent_id'),
      clientSecret = jsonString(j, 'client_secret'),
      customerId = jsonOptString(j, 'customer_id'),
      currency = jsonString(j, 'currency'),
      countryCode = jsonString(j, 'country_code'),
      amount = switch (j['amount']) {
        final num n => n.toDouble(),
        final other => throw FormatException('amount is not a number: $other'),
      },
      // Sent only for a payment, where it must be there: saving a card
      // takes nothing (its amount is 0).
      autoCapture = switch ((j['kind'], j['auto_capture'])) {
        (_, final bool b) => b,
        ('save_card', null) => null,
        (_, final other) => throw FormatException(
          'auto_capture must be true or false, got $other',
        ),
      },
      // Sent only when saving a card.
      nextTriggeredBy = j['next_triggered_by'] as String?,
      merchantTriggerReason = j['merchant_trigger_reason'] as String?;

  /// `save_card` or `payment`.
  final String kind;

  /// Airwallex's system, as the server names it: `demo` (its test system)
  /// or `production`.
  final Environment environment;
  final String intentId;
  final String clientSecret;
  final String? customerId;
  final String currency;
  final String countryCode;

  /// The money in dollars, as the package takes it (80.0); never worked out
  /// here.
  final double amount;

  /// `false` for a payment: the amount is held and HiCoach takes it. Null
  /// only when saving a card, which the server sends none for.
  final bool? autoCapture;

  /// `merchant` and `unscheduled` when saving a card.
  final String? nextTriggeredBy;
  final String? merchantTriggerReason;
}
