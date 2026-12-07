# Every day: invite list entries are cleared 90 days after they were added (spec, 7 Dec 2026).
class ClearInvitedStudentsJob < ApplicationJob
  queue_as :default

  def perform
    InvitedStudent.clear_old!(now: Time.current)
  end
end
