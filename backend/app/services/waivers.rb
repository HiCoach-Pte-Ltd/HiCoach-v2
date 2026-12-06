# Waivers give credit back in steps of 5 minutes of the lesson (1/12 of an hour of credit), up to the
# most the rules allow (Waivable#waivable_max_minutes).
module Waivers
  STEP_MINUTES = 5

  # The most a waiver can give back: the lesson's length less the credit the rules already give, so
  # the total back never passes the lesson's length. The one place this sum is worked out.
  def self.max_minutes(lesson_minutes:, credit_back_minutes:)
    [ lesson_minutes - credit_back_minutes, 0 ].max
  end

  # 5, 10, ... up to max_minutes; a maximum that is not a multiple of 5 is the last step.
  def self.steps(max_minutes)
    steps = (STEP_MINUTES..max_minutes).step(STEP_MINUTES).to_a
    steps << max_minutes if max_minutes.positive? && max_minutes % STEP_MINUTES != 0
    steps
  end
end
