module Lessons
  # The coach lowers the price of one booked lesson (M169; spec, "Prices"): S$80 an hour becomes S$60, for this lesson
  # only. Only lower, so whoever pays needn't agree; they are told (lesson_price_lowered). It is part of "Edit details"
  # (EditDetails), under the coach's lock.
  #
  # The lesson's own rate changes, and everything reads that: the card pays the new price at the end or for a late
  # cancellation, and the coach's pay follows. A larger hold stays, and only the new price is taken from it. Credit pays
  # for the same minutes as before.
  class LowerPrice
    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    # Whether it can be lowered: booked and still to start, with some of its price for a card to pay that isn't settled yet
    # (a distance charge beside credit is none of the price). Not for a lesson with a promo code (what the code takes off, and what HiCoach adds, follow from the price), one whose
    # money was taken early, one paid in the old app, a request for a class, or a week that goes out as a link.
    def open?
      lesson = @lesson
      lesson.status == "confirmed" && lesson.starts_at > @now && lesson.payer.present? && !lesson.for_class? && !lesson.paid_in_old_app &&
        lesson.promo_code_id.nil? && lesson.rate_cents > lowest_cents && payment.lesson_part_cents.positive? && payment.early.none? &&
        Payments::TakenEarly.unspent(lesson).nil? && !(Payments.on? && Series::WeekAsLink.for?(lesson))
    end

    # For the app: the price now, and what lowering it does. Nil when it can't be.
    def form
      return unless open?

      payer = Copy.first_name(@lesson.payer.name)
      { hourly_rate_cents: @lesson.rate_cents,
        hint: "For this lesson only. You can lower it, to #{Copy.money(lowest_cents)} or more. #{payer.upcase_first} is told and pays the new price." }
    end

    # Lowers it to cents an hour. The same price changes nothing.
    def call(cents)
      return if cents == @lesson.rate_cents
      raise Requests::Refused.new("price_fixed", Copy.refusal("price_fixed")) unless open?
      raise Requests::Refused.new("price_lower", Copy.price_lower(@lesson, lowest_cents)) unless
        cents.is_a?(Integer) && cents.between?(lowest_cents, @lesson.rate_cents)

      was = @lesson.price_cents
      @lesson.update!(rate_cents: cents)
      Notify.record(user: @lesson.payer, kind: "lesson_price_lowered", lesson: @lesson,
                    data: { starts_at: @lesson.starts_at.in_time_zone.iso8601, coach_name: @lesson.coach_profile.user.name,
                            old_cents: was, new_cents: @lesson.price_cents, card_cents: payment.card_cents,
                            surcharge_cents: @lesson.surcharge_cents })
    end

    private

    def payment = Payment.new(@lesson, now: @now)
    def lowest_cents = CoachSport.rate_range.min
  end
end
