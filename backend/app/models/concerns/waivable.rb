# A coach can give credit back on top of what the rules give (a waiver), in 5-minute steps, until
# 2 weeks after the lesson's end. The total given back for a lesson never passes its length.
# Shared by Cancellation and RainReport; the including model has `lesson`, `waived_minutes` and
# `#rules_credit_back_minutes` (the credit the rules already give back, in minutes).
module Waivable
  extend ActiveSupport::Concern

  WAIVABLE_FOR = 14.days

  # What the student gets back in credit: the rules' amount plus the waiver.
  def credit_back_minutes
    rules_credit_back_minutes + waived_minutes.to_i
  end

  # The most the waiver can be. It does not shrink after a waiver, so the amount can be changed.
  def waivable_max_minutes
    [ lesson.duration_minutes - rules_credit_back_minutes, 0 ].max
  end

  def waivable?(now:)
    waivable_max_minutes.positive? && now <= lesson.ends_at + WAIVABLE_FOR
  end

  def waiver_steps
    Waivers.steps(waivable_max_minutes)
  end
end
