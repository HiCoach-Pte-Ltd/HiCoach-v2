# Every 5 minutes: gives each group class to come the checks for too few students that are due and
# that it hasn't had (GroupClasses::MinimumCheck): the 8 pm check the night before, and the check
# when its cancellation window closes. It runs often so that a check missed at its time (the server
# was off, or the job could not start) is made up at the next run.
class CancelSmallClassesJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    GroupClasses::MinimumCheck.call(now: now)
    GroupClasses::MinimumCheck.at_window(now: now)
  end
end
