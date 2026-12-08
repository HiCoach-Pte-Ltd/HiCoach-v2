# Daily, 8:00 pm Singapore time: cancels tomorrow's group classes that have fewer students than
# they need (GroupClasses::MinimumCheck).
class CancelSmallClassesJob < ApplicationJob
  queue_as :default

  def perform
    GroupClasses::MinimumCheck.call(now: Time.current)
  end
end
