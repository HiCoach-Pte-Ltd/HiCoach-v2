# Every morning: one email to staff with the counts of what waits for them in the panel (StaffWork).
class StaffWorkJob < ApplicationJob
  queue_as :default

  def perform = StaffWork.tell_waiting(Time.current)
end
