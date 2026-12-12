module GroupClasses
  # A class has ended: each student in it is charged the price for the number who came, whether or
  # not they turned up (spec, "Paying per class, the hold"), or for the part of it that was played when
  # weather stopped it (WeatherStop). So is each student who cancelled late (LateCancel). A card that says no now is owed for
  # (Payments::Unpaid). A student who joined before payments were on, and has never saved a card,
  # isn't charged, and neither is one who pays monthly (Subscriptions). For a class that the student who
  # started it cancelled late, only they are charged (GiveUp). Safe to call again: a place already
  # charged or owed for is left alone. A place whose payer's account is switched off isn't charged
  # (Identity::Access.check_payer!): the others are, and the class is settled, that place with it,
  # once the account is switched on again.
  class Settle
    def initialize(group_class, now:)
      @class = group_class
      @now = now
    end

    # Raises Payments::Unavailable when Airwallex can't be reached: those charged stay charged and
    # the next call carries on.
    def call
      places = @class.status == "cancelled" ? @class.places.late : @class.places.paid_for
      off, open = places.where(monthly: false).includes(:payer).order(:created_at, :id).partition { Identity::Access.refused?(_1.payer) }
      open.each { charge(_1) }
      @class.update!(settled_at: @now) if off.all? { settled?(_1) }
    end

    private

    # Nothing more to do for it: never set up to pay by card, owed for, or charged.
    def settled?(place)
      place.payer.airwallex_customer_id.nil? || place.unpaid_charge.present? || place.card_payments.exists?(status: "charged")
    end

    def charge(place)
      return if settled?(place)

      # Weather stopped it before anything was played.
      return let_go(place) if Price.place_cents(place).zero?

      payment = Payments::Charge.for(place, now: @now).call
      Payments::Unpaid.record_class(place, payment, now: @now) unless payment&.status == "charged"
    end

    def let_go(place) = place.card_payments.open.find_each { Payments::ReleaseHold.new(_1, now: @now).call }
  end
end
