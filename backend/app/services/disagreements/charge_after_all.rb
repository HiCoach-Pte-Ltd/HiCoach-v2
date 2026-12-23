module Disagreements
  # HiCoach decides for the coach (spec, "Weather reports, coach no-show and contests", Joshua,
  # 11 Dec 2026): a lesson cancelled because the coach didn't show up went ahead after all. It is
  # booked again and then charged like any other lesson: CardChargesJob does it within 5 minutes of
  # its end, credit first, then the card, and a card that says no leaves it unpaid.
  class ChargeAfterAll
    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    def open?
      @lesson.status == "cancelled" && @lesson.cancellation&.reason == "coach_no_show" &&
        @lesson.payer_id.present? && !Cancellations::Rules.free?(@lesson)
    end

    # "Charge it after all: S$80, from Lisa's credit first, then the card". A promo code comes off what the card
    # pays, never off what credit pays (spec, "Promo codes", rule 3). Credit that is money taken early for this lesson
    # was paid by card after the code, so it counts as that.
    def label
      return "It went ahead after all: nothing more to pay, it was paid for in the old app" if @lesson.paid_in_old_app

      payment = as_charged
      cents = Lesson.price_cents_for(@lesson.rate_cents, payment.credit_minutes) + payment.lesson_part_cents -
              payment.promo_off_in_all_cents + @lesson.surcharge_cents
      return "Charge it after all: nothing to pay, #{@lesson.promo_code.code} takes off the whole price" if cents.zero?

      "Charge it after all: #{Copy.money(cents)}, from #{Copy.first_name(@lesson.payer.name)}'s credit first, then the card"
    end

    # Call it inside CoachLock, with the disagreement locked. Raises Admin::Refused.
    def call
      raise Admin::Refused, "Only a lesson cancelled because the coach didn't show up can be charged after all." unless open?

      @lesson.cancellation.destroy!
      @lesson.reload.update!(status: "confirmed")
    end

    private

    # The lesson as it would be paid: booked again, with the credit there is now and what it was booked with
    # (Credits::Settle). The hour that came back for the no-show (Credits::KEPT_SOURCE) is that same credit: it counts once,
    # or not at all once another lesson has it.
    # shortcut: two small questions to the database for each such lesson on the Disagreements page; load them for the page when hundreds wait.
    def as_charged
      taken, free = @lesson.credit_batches.select { _1.source == Credits::KEPT_SOURCE }.partition { _1.booked_minutes.positive? }
      again = Credits::Settle.still_booked(@lesson.credit_uses, now: @now)
                             .reject { |use| taken.any? { _1.kept_from_id == Packages::Kept.purchase_id(use.credit_batch) } }.sum(&:minutes) -
              free.sum(&:left_minutes)
      left = Credits.balance(payer_id: @lesson.payer_id, coach_profile_id: @lesson.coach_profile_id, sport_id: @lesson.sport_id, now: @now).minutes + again
      Lessons::Payment.new(@lesson, now: @now, credit: [ Credits::Settle.wanted_minutes(@lesson), left ].min)
    end
  end
end
