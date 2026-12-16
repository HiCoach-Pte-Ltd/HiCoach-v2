module Payments
  # What Airwallex's own card screen in the phone app needs to start (its Flutter package,
  # airwallex_payment_flutter 0.4.0: a payment session), made from the same set-up hicoach.app's card form
  # gets (StartCard, Approval#start), so both go through one payment at Airwallex. The app passes each value
  # on as it is and works none out. The card number is typed into Airwallex's screen and goes straight to
  # Airwallex: nothing here, and nothing the app sends back, ever holds it.
  module AppSession
    # The package's names for Airwallex's two environments: its "demo" is the sandbox.
    ENVIRONMENTS = { "sandbox" => "demo", "prod" => "production" }.freeze

    # Saving the login's card for HiCoach to charge later (the package's RecurringWithIntentSession): a
    # zero-amount payment, so nothing is taken, with permission for HiCoach to charge the card when the
    # person isn't there, as hicoach.app's form asks for it. Raises Unavailable.
    def self.save_card(user)
      setup = StartCard.new(user).call
      session("save_card", setup, user.airwallex_customer_id, 0).merge(next_triggered_by: "merchant", merchant_trigger_reason: "unscheduled")
    end

    # Paying while the person is there, so their bank can approve it with them (the package's OneOffSession).
    # setup: what Approval#start answered. auto_capture false: the amount is held, and HiCoach takes it, as
    # hicoach.app's form is told.
    def self.payment(setup, amount_cents:)
      session("payment", setup, setup.fetch(:customer_id), amount_cents).merge(auto_capture: false)
    end

    # amount: the same money as the package takes it, in dollars; never shown to the person.
    def self.session(kind, setup, customer_id, amount_cents)
      { kind: kind, environment: ENVIRONMENTS.fetch(setup.fetch(:env)), intent_id: setup.fetch(:intent_id),
        client_secret: setup.fetch(:client_secret), customer_id: customer_id, currency: setup.fetch(:currency),
        country_code: DOMESTIC, amount_cents: amount_cents, amount: amount_cents / 100.0 }
    end
    private_class_method :session
  end
end
