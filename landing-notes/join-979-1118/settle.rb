module GroupClasses
  # A class has ended: each student in it is charged the price for the number who came, whether or
  # not they turned up (spec, "Paying per class, the hold"), or for the part of it that was played when
  # weather stopped it (WeatherStop). So is each student who cancelled late (LateCancel). A card that says no now is owed for
  # (Payments::Unpaid). A student who joined before payments were on, and has never saved a card,
  # isn't charged, and neither is one who pays monthly (Subscriptions). For a class that the student who
  # started it cancelled late, only they are charged (GiveUp). Safe to call again: a place already
  # charged or owed for is left alone. A place whose payer's account is switched off isn't charged
  # (Identity::Access.check_payer!): the others are, and the class is settled, that place with it,
  # once the account is switched on again. While a student's report that the coach didn't show up waits, nobody
  # is charged (NoShows); accepted, no place has anything to pay. A place with nothing to pay has its hold let go whoever's
  # once the account is switched on again. So does a place whose student reported that the coach didn't show up,
  # until that is settled (NoShows); accepted, it has nothing to pay. The whole class waits while a student's weather
  # report does: its answer sets what everybody pays (Weather::AnswerStudentReport). A place with nothing to pay has its hold let go whoever's
  # account is off: letting a hold go is never a charge. A place that fails for a reason nobody expected is reported and
  # waits for the next call too, so that one student's trouble never leaves the coach unpaid for the others.
  class Settle
    def initialize(group_class, now:)
      @class = group_class
      @now = now
    end

    # Raises Payments::Unavailable when Airwallex couldn't be reached for a place, or wouldn't let its hold go (the
    # money was taken early): once every other place is done, so one never keeps the others' money held or not charged.
    # Those done stay done and the next call carries on.
    def call
      return if NoShowReport.waiting.exists?(group_class_place: @class.places)

      # As it is now, not as the caller read it: the answer to a report changes the price. The class again after the report,
      # so an answer that comes between the two is seen.
      return if @class.reload.waiting_weather_report

      @class.reload
      places = @class.status == "cancelled" ? @class.places.late : @class.places.paid_for
      refused = nil
      waiting = places.where(monthly: false).includes(:payer).order(:created_at, :id).reject do |place|
        finish(place)
      rescue Payments::Unavailable => e
        refused ||= e
        false
      end
      raise refused if refused

      @class.update!(settled_at: @now) if waiting.empty?
    end

    private

    # Nothing more to do for it: never set up to pay by card, owed for, or charged.
    def settled?(place)
      place.payer.airwallex_customer_id.nil? || place.unpaid_charge.present? || place.card_payments.exists?(status: "charged")
    end

    # True once nothing more is to do for the place; false for one that waits for its payer's account
    # to be switched on again, or that failed.
    def finish(place)
      return true if settled?(place)

      # Weather stopped it before anything was played, or the coach didn't show up.
      if Price.place_cents(place).zero?
        let_go(place)
        return true
      end
      return false if Identity::Access.refused?(place.payer)

      payment = Payments::Charge.for(place, now: @now).call
      return true if payment&.status == "charged"

      # As staff do who cover it in the same moment (SwitchedOff.cover): the coach's lock, then the rows.
      CoachLock.with(@class.coach_profile) { Payments::Unpaid.record_class(place, payment, now: @now) }
      true
    rescue Payments::Unavailable
      raise
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { place_not_charged: "GroupClassPlace #{place.id}" })
      false
    end

    def let_go(place) = place.card_payments.open.find_each { Payments::ReleaseHold.new(_1, now: @now).call }
  end
end
