import 'package:airwallex_payment_flutter/airwallex.dart';
import 'package:airwallex_payment_flutter/types/environment.dart';
import 'package:airwallex_payment_flutter/types/merchant_trigger_reason.dart';
import 'package:airwallex_payment_flutter/types/next_triggered_by.dart';
import 'package:airwallex_payment_flutter/types/payment_result.dart';
import 'package:airwallex_payment_flutter/types/payment_session.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
      environment: environment(session),
      enableLogging: false,
    );
    try {
      final result = await Airwallex().presentCardPaymentFlow(
        airwallexSession(session),
      );
      return result is PaymentCancelledResult
          ? CardFormEnd.closed
          : CardFormEnd.finished;
    } on PlatformException catch (e) {
      throw CardFormFailed(e.message);
    } on MissingPluginException {
      throw const CardFormFailed(null);
    }
  }

  /// The server's Airwallex system; its test system ("demo") when the
  /// server names none the package knows.
  static Environment environment(CardSession s) =>
      Environment.values.asNameMap()[s.environment] ?? Environment.demo;

  /// Each value as the server sent it. No billing address or email is
  /// asked, as hicoach.app's card form asks none.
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
    _ => OneOffSession(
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
  };
}

/// Airwallex's card screen on a phone; null in the browser build, which
/// never calls the package and shows the API's `browser_line` instead.
final cardFormProvider = Provider<CardForm?>(
  (ref) => ref.watch(isWebProvider) ? null : const AirwallexCardForm(),
);
