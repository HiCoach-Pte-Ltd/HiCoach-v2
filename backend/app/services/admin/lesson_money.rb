module Admin
  # The money a lesson's admin page shows (roadmap, 16 Dec 2026): what the records already hold, in
  # words. Nothing is worked out here: owed, held and charged are the card payment's and the unpaid
  # charge's own amounts, credit is what the lesson reserved, a refund is what HiCoach sent back, and
  # the coach's earnings are the coach's wallet rows for this lesson.
  class LessonMoney
    Line = Data.define(:label, :value)

    EARNING_LABELS = {
      "lesson_charge" => "Coach's earning", "cancellation_charge" => "Coach's earning for the late cancellation",
      "package_credit_used" => "Coach's earning from the package", "refund" => "Taken from the coach after a refund",
      "chargeback" => "Taken from the coach for a disputed payment", "chargeback_returned" => "Returned to the coach after a dispute"
    }.freeze

    def initialize(lesson)
      @lesson = lesson
    end

    # Lines in the order staff read them; empty when no money is recorded for the lesson.
    def lines
      [ *owed, *held, *charged, *credit, *refunds, *credit_back, *earnings ]
    end

    private

    def owed
      charge = @lesson.unpaid_charge
      Line.new("Owed", "#{Copy.money(charge.amount_cents)} (#{charge.reason.tr('_', ' ')})") if charge && !charge.paid?
    end

    def held
      payment = @lesson.card_payments.find(&:held?)
      Line.new("Held on the card", Copy.money(payment.amount_cents)) if payment
    end

    def charged
      payment = @lesson.card_payments.find { _1.status == "charged" }
      Line.new("Charged to the card", Copy.money(payment.charged_cents)) if payment
    end

    def credit
      minutes = @lesson.reserved_credit_minutes
      Line.new("Paid with credit", Copy.duration(minutes)) if minutes.positive?
    end

    def refunds
      cents = @lesson.card_payments.sum(&:refunded_cents)
      Line.new("Given back to the card", Copy.money(cents)) if cents.positive?
    end

    def credit_back
      minutes = (@lesson.credit_refund || @lesson.cancellation || @lesson.weather_report)&.credit_back_minutes.to_i
      Line.new("Given back as credit", Copy.duration(minutes)) if minutes.positive?
    end

    def earnings
      CoachEarning.where(lesson: @lesson).order(:earned_at, :id).map do |earning|
        Line.new(EARNING_LABELS.fetch(earning.source, earning.source.tr("_", " ").capitalize), Copy.signed_money(earning.amount_cents))
      end
    end
  end
end
