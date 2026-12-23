# Every ten minutes: jobs that a machine dying cut short are run once more (LostJobs).
class LostJobsJob < ApplicationJob
  queue_as :default

  def perform = LostJobs.run_again
end
