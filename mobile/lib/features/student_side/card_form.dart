import 'package:airwallex_payment_flutter/airwallex.dart';
import 'package:airwallex_payment_flutter/types/apple_pay_options.dart';
import 'package:airwallex_payment_flutter/types/google_pay_options.dart';
import 'package:airwallex_payment_flutter/types/merchant_trigger_reason.dart';
import 'package:airwallex_payment_flutter/types/next_triggered_by.dart';
import 'package:airwallex_payment_flutter/types/payment_result.dart';
import 'package:airwallex_payment_flutter/types/payment_session.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/install_referrer.dart' show isAndroidProvider;
import '../../app/providers.dart';
import 'card_models.dart';

// The one place the app reaches Airwallex's Flutter package (piece A5; plan,
// "The card trial"). The card number is typed into Airwallex's own card
// screen and goes straight to Airwallex: the app never draws card boxes and
// never sees the number.

/// How Airwallex's card screen ended.
enum CardFormEnd {
  /// The card passed its check, or the bank approved (or is still deciding):
  /// the server asks Airwallex what really happened.
  finished,

  /// The person closed it halfway: nothing was saved and nothing taken.
  closed,
}

/// Airwallex's card screen failed, with its own sentence when it gave one.
class CardFormFailed implements Exception {
  const CardFormFailed(this.message);

  final String? message;

  @override
  String toString() => 'CardFormFailed($message)';
}

/// Airwallex's card screen. [AirwallexCardForm] is the real one; tests use
/// a fake.
abstract class CardForm {
  /// Opens the card screen for [session] and says how it ended. Throws
  /// [CardFormFailed].
  Future<CardFormEnd> open(CardSession session);
}

/// Airwallex's package on an iPhone or Android phone: `presentCardPaymentFlow`
/// with a `RecurringWithIntentSession` to save a card for HiCoach to charge
/// later, or a `OneOffSession` for a payment the bank approves.
class AirwallexCardForm implements CardForm {
  const AirwallexCardForm();

  @override
  Future<CardFormEnd> open(CardSession session) async {
    Airwallex.initialize(
      environment: session.environment,
      enableLogging: false,
    );
    try {
      final result = await Airwallex().presentCardPaymentFlow(
        airwallexSession(session),
      );
      // In progress (the bank still deciding) counts as finished: the server
      // asks Airwallex what really happened.
      return result is PaymentCancelledResult
          ? CardFormEnd.closed
          : CardFormEnd.finished;
    } on PlatformException catch (e) {
      throw CardFormFailed(e.message);
    } on MissingPluginException {
      throw const CardFormFailed(null);
    } on Exception {
      // The package's own "Result is null" or "Unknown status": no sentence
      // for the person, so the screen says the server's failed line.
      throw const CardFormFailed(null);
    }
  }

  /// Each value as the server sent it (CardSession refuses a kind it doesn't
  /// know). No billing address or email is asked, as hicoach.app's card form
  /// asks none.
  static BaseSession airwallexSession(CardSession s) => switch (s.kind) {
    'save_card' => RecurringWithIntentSession(
      customerId: s.customerId,
      clientSecret: s.clientSecret,
      currency: s.currency,
      countryCode: s.countryCode,
      amount: s.amount,
      paymentIntentId: s.intentId,
      autoCapture: s.autoCapture,
      isBillingRequired: false,
      isEmailRequired: false,
      nextTriggeredBy:
          NextTriggeredBy.values.asNameMap()[s.nextTriggeredBy] ??
          NextTriggeredBy.merchant,
      merchantTriggerReason:
          MerchantTriggerReason.values.asNameMap()[s.merchantTriggerReason] ??
          MerchantTriggerReason.unscheduled,
    ),
    'payment' => OneOffSession(
      customerId: s.customerId,
      clientSecret: s.clientSecret,
      currency: s.currency,
      countryCode: s.countryCode,
      amount: s.amount,
      paymentIntentId: s.intentId,
      autoCapture: s.autoCapture,
      isBillingRequired: false,
      isEmailRequired: false,
    ),
    final other => throw FormatException('unknown session kind: $other'),
  };
}

/// Airwallex's card screen on a phone; null in the browser build, which
/// never calls the package and shows the API's `browser_line` instead.
final cardFormProvider = Provider<CardForm?>(
  (ref) => ref.watch(isWebProvider) ? null : const AirwallexCardForm(),
);

/// Whether this build may open Apple Pay's sheet. False until the app has
/// Apple's permission for it (Runner.entitlements, and an App ID and signing
/// profile with Apple Pay): turned on in the same change as that permission,
/// so a build without it never shows the button (docs/deploy/joshua-steps.md,
/// V).
const applePayInThisBuild = false;

/// Apple Pay's or Google Pay's own sheet. [AirwallexWalletForm] is the real
/// one; tests use a fake.
abstract class WalletForm {
  /// The one wallet this phone's sheet is for ([Wallet.kind]).
  String get kind;

  /// Saves the card picked in the sheet, for HiCoach to charge later as one
  /// typed in, and says how the sheet ended. Throws [CardFormFailed], which is
  /// also how a phone without the wallet answers.
  Future<CardFormEnd> open(CardSession session, Wallet wallet);
}

/// Airwallex's package, with the session of the card screen: `startGooglePay`
/// on Android, `startApplePay` on an iPhone.
class AirwallexWalletForm implements WalletForm {
  const AirwallexWalletForm(this.kind);

  @override
  final String kind;

  // shortcut: the package can't say beforehand whether the phone has the
  // wallet, so the button shows on one without it and pressing it says so. Ask
  // the phone first once the package can, or with code of our own.
  @override
  Future<CardFormEnd> open(CardSession session, Wallet wallet) async {
    Airwallex.initialize(
      environment: session.environment,
      enableLogging: false,
    );
    final asked = _walletSession(session, wallet);
    try {
      final result = kind == Wallet.applePay
          ? await Airwallex().startApplePay(asked)
          : await Airwallex().startGooglePay(asked);
      return result is PaymentCancelledResult
          ? CardFormEnd.closed
          : CardFormEnd.finished;
    } on Exception {
      // The package's words here are for a developer ("Google Pay failed with
      // error 10"), so the screen says the server's line.
      throw const CardFormFailed(null);
    }
  }

  static BaseSession _walletSession(CardSession session, Wallet wallet) {
    final asked = AirwallexCardForm.airwallexSession(session);
    if (wallet.apple case final apple?) {
      asked.applePayOptions = ApplePayOptions(
        merchantIdentifier: apple.merchantId,
        supportedCountries: apple.countries,
        totalPriceLabel: wallet.merchantName,
        additionalPaymentSummaryItems: [
          CartSummaryItem(
            label: apple.laterLine,
            amount: 0,
            type: CartSummaryItemType.pendingType,
          ),
        ],
      );
    } else {
      asked.googlePayOptions = GooglePayOptions(
        merchantName: wallet.merchantName,
        totalPriceLabel: wallet.merchantName,
      );
    }
    return asked;
  }
}

/// This phone's wallet sheet; null in the browser build, and on an iPhone
/// until [applePayInThisBuild].
final walletFormProvider = Provider<WalletForm?>((ref) {
  if (ref.watch(isWebProvider)) return null;
  if (ref.watch(isAndroidProvider)) {
    return const AirwallexWalletForm(Wallet.googlePay);
  }
  return applePayInThisBuild
      ? const AirwallexWalletForm(Wallet.applePay)
      : null;
});
