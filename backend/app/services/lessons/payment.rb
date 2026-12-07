module Lessons
  # How a lesson is paid, before the payments and credits slices exist: the credit reserved at booking
  # (a snapshot on the lesson, in minutes), then the card for the rest of the price. The hold is a
  # projection from the 6-day rule (spec, "Charging and credits"), not a record of a real hold.
  class Payment
    HOLD_DAYS_BEFORE = 6

    attr_reader :lesson

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    # Credit used for the lesson, in minutes (60 = 1 credit); never more than the lesson's length.
    def credit_minutes
      [ lesson.reserved_credit_minutes, lesson.duration_minutes ].min
    end

    # What the card would be charged: the price of the minutes credits don't cover, raised to the
    # minimum charge (Fees.charge_cents); 0 when credits cover the whole lesson.
    def card_cents
      Fees.charge_cents(Lesson.price_cents_for(lesson.rate_cents, lesson.duration_minutes - credit_minutes))
    end

    # The card is held 6 days before a confirmed lesson (or at booking when closer than that); a lesson
    # link waiting for the student has no hold yet. Only meaningful for a lesson still to come.
    def hold_placed?
      lesson.status == "confirmed" && card_cents.positive? && lesson.starts_at <= @now + HOLD_DAYS_BEFORE.days
    end

    # "Lisa"; "the student" for a lesson link no one has claimed yet.
    def payer_first_name
      lesson.payer ? Copy.first_name(lesson.payer.name) : "the student"
    end
  end
end
