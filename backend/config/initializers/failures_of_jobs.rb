# What is reported while a job runs also goes to that job, when it keeps what its runs couldn't do (KeepsFailures).
class FailuresOfJobs
  def report(error, context:, **)
    context[:job].reported(error, context.except(:job)) if context[:job].respond_to?(:reported)
  end
end

Rails.error.subscribe(FailuresOfJobs.new)
