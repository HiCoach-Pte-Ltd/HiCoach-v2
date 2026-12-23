module Disagreements
  # HiCoach decides for the coach (spec, "Weather reports, coach no-show and contests", Joshua,
  # 11 Dec 2026): a lesson cancelled because the coach didn't show up went ahead after all. It is
  # booked again and then charged like any other lesson: CardChargesJob does it within 5 minutes of
  # its end, credit first, then the card, and a card that says no leaves it unpaid.
  class ChargeAfterAll
    # For a lesson, or for a student's place in a group class.
    def self.for(subject, now:) = (subject.is_a?(GroupClassPlace) ? ClassChargeAfterAll : self).new(subject, now: now)

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    def open?
      @lesson.status == "cancelled" && @lesson.cancellation&.reason == "coach_no_show" &&
        @lesson.payer_id.present? && !Cancellations::Rules.free?(@lesson)
    end

    # "Charge it after all: S$80, from Lisa's credit first, then the card". A promo code comes off what the card
    # pays, never off what credit pays (spec, "Promo codes", rule 3).
    def label
      return "It went ahead after all: nothing more to pay, it was paid for in the old app" if @lesson.paid_in_old_app

      payment = as_charged
      cents = Lesson.price_cents_for(@lesson.rate_cents, payment.credit_minutes) + payment.card_lesson_cents + @lesson.surcharge_cents
      return "Charge it after all: nothing to pay, #{@lesson.promo_code.code} takes off the whole price" if cents.zero?

      "Charge it after all: #{Copy.money(cents)}, from #{Copy.first_name(@lesson.payer.name)}'s credit first, then the card"
    end

    # Call it inside CoachLock, with the disagreement locked. Raises Admin::Refused.
    def call(_disagreement = nil)
      raise Admin::Refused, "Only a lesson cancelled because the coach didn't show up can be charged after all." unless open?

      @lesson.cancellation.destroy!
      @lesson.reload.update!(status: "confirmed")
    end

    private

    # The lesson as it would be paid: booked again, with the credit there is now (Credits::Settle).
    def as_charged
      left = Credits.balance(payer_id: @lesson.payer_id, coach_profile_id: @lesson.coach_profile_id, sport_id: @lesson.sport_id, now: @now).minutes
      lesson = @lesson.dup
      lesson.assign_attributes(status: "confirmed", reserved_credit_minutes: [ Credits::Settle.wanted_minutes(@lesson), left ].min)
      Lessons::Payment.new(lesson, now: @now)
    end
  end
end
