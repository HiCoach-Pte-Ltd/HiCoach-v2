# Every ten minutes: jobs lost to a machine dying or to a release are run once more (LostJobs).
class LostJobsJob < ApplicationJob
  queue_as :default

  def perform = LostJobs.run_again
end
