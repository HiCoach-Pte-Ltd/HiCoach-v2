module PromoCodes
  # HiCoach's part of a lesson booked with one of HiCoach's own codes (spec, "Promo codes", rules 8, 10 and
  # 17): the coach gets what the price before the code brings after the fee, so what the code took off the
  # coach's earning goes into the coach's wallet, paid by HiCoach. Recorded once, as a coach earning with the
  # source promo_code, when the lesson is completed or its cancellation is charged, whether or not the
  # student's own card has paid its part yet. Only while payments are on, as every other earning.
  module HicoachPays
    def self.settle(lesson, now: Time.current)
      return unless Payments.on? && lesson.promo_code_id && lesson.promo_code.hicoach?

      cancelled = lesson.status == "cancelled"
      return unless lesson.status == "completed" || (cancelled && Cancellation.find_by(lesson_id: lesson.id)&.charged?)

      cents = Lessons::Payment.new(lesson, now: now).hicoach_pays_cents(no_trip: cancelled)
      return unless cents.positive? && !CoachEarning.exists?(lesson_id: lesson.id, source: "promo_code")

      CoachEarning.transaction(requires_new: true) do
        CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, source: "promo_code", amount_cents: cents, earned_at: now)
      end
    rescue ActiveRecord::RecordNotUnique
      nil
    end
  end
end
