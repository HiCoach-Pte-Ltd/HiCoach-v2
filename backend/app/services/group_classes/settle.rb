module GroupClasses
  # A class has ended: each student in it is charged the price for the number who came, whether or
  # not they turned up (spec, "Paying per class, the hold"). A card that says no now is owed for
  # (Payments::Unpaid). A student who joined before payments were on, and has never saved a card,
  # isn't charged. Safe to call again: a place already charged or owed for is left alone.
  class Settle
    def initialize(group_class, now:)
      @class = group_class
      @now = now
    end

    # Raises Payments::Unavailable when Airwallex can't be reached: those charged stay charged and
    # the next call carries on.
    def call
      @class.places.confirmed.includes(:payer).order(:created_at, :id).each { charge(_1) }
      @class.update!(settled_at: @now)
    end

    private

    def charge(place)
      return if place.payer.airwallex_customer_id.nil? || place.unpaid_charge || place.card_payments.exists?(status: "charged")

      payment = Payments::Charge.for(place, now: @now).call
      Payments::Unpaid.record_class(place, payment, now: @now) unless payment&.status == "charged"
    end
  end
end
