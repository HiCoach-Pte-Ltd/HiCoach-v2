# Every 5 minutes: the second check for too few students, for each group class whose cancellation
# window has just closed (GroupClasses::MinimumCheck.at_window).
class CheckClassWindowsJob < ApplicationJob
  queue_as :default

  def perform
    GroupClasses::MinimumCheck.at_window(now: Time.current)
  end
end
