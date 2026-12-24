# A coach can give credit back on top of what the rules give (a waiver), in 5-minute steps, until
# 2 weeks after the lesson's end, unless HiCoach has decided a disagreement about the lesson for the
# student (the credit given back before is then taken back), and not while the lesson isn't paid
# (Credits::AfterPayment.unpaid?; what was given before stays). The total given back for a lesson never passes its length.
# Shared by Cancellation and WeatherReport; the including model has `lesson`, `waived_minutes` and
# `#rules_credit_back_minutes` (the credit the rules already give back, in minutes).
module Waivable
  extend ActiveSupport::Concern

  WAIVABLE_FOR = 14.days

  included do
    # A waiver is one of the waiver steps: 5-minute steps, never past the most allowed. The check
    # re-reads the lesson's length and the rules on every save, so moving a cancelled lesson's times
    # could make a waived cancellation invalid; cancelled lessons don't move.
    validate :waived_minutes_is_a_step, if: -> { waived_minutes.present? }
  end

  # What the student gets back in credit: the rules' amount plus the waiver.
  def credit_back_minutes
    rules_credit_back_minutes + waived_minutes.to_i
  end

  # The most the waiver can be. It does not shrink after a waiver, so the amount can be changed.
  def waivable_max_minutes
    Waivers.max_minutes(lesson_minutes: lesson.duration_minutes, credit_back_minutes: rules_credit_back_minutes)
  end

  def waivable?(now:)
    waivable_max_minutes.positive? && now <= lesson.ends_at + WAIVABLE_FOR && !lesson.refunded_by_hicoach? &&
      !Credits::AfterPayment.unpaid?(lesson, now: now)
  end

  # What was given back stays as it is while the payer's bank has the lesson's payment: unused, it is taken from them until
  # the money is back (Payments::CreditGivenBack).
  def waiver_with_the_bank? = waived_minutes.present? && Payments::CreditGivenBack.bank_has?(lesson)

  def waiver_steps
    Waivers.steps(waivable_max_minutes)
  end

  # The steps the coach can pick now: none below the credit lessons have already taken of it, which stays
  # with them (Credits::Settle#grant).
  def waiver_choices
    waiver_steps.select { _1 >= waiver_taken_minutes }
  end

  def waiver_taken_minutes
    CreditBatch.where(lesson_id: lesson_id, source: %w[waiver refund]).includes(:credit_uses).sum(&:taken_minutes)
  end

  private

  def waived_minutes_is_a_step
    errors.add(:waived_minutes, "must be one of the waiver steps") unless waiver_steps.include?(waived_minutes)
  end
end
