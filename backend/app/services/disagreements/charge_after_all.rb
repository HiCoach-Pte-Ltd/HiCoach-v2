module Disagreements
  # HiCoach decides for the coach (spec, "Weather reports, coach no-show and contests", Joshua,
  # 11 Dec 2026): a lesson cancelled because the coach didn't show up went ahead after all. It is
  # booked again and then charged like any other lesson: CardChargesJob does it within 5 minutes of
  # its end, credit first, then the card, and a card that says no leaves it unpaid.
  class ChargeAfterAll
    def initialize(lesson)
      @lesson = lesson
    end

    def open?
      @lesson.status == "cancelled" && @lesson.cancellation&.reason == "coach_no_show" &&
        @lesson.payer_id.present? && !Cancellations::Rules.free?(@lesson)
    end

    # "Charge it after all: S$80, from Lisa's credit first, then the card"
    def label
      "Charge it after all: #{Copy.money(PromoCodes::Price.after_cents(@lesson.promo_code, @lesson.price_cents) + @lesson.surcharge_cents)}, " \
        "from #{Copy.first_name(@lesson.payer.name)}'s credit first, then the card"
    end

    # Call it inside CoachLock, with the disagreement locked. Raises Admin::Refused.
    def call
      raise Admin::Refused, "Only a lesson cancelled because the coach didn't show up can be charged after all." unless open?

      @lesson.cancellation.destroy!
      @lesson.reload.update!(status: "confirmed")
    end
  end
end
