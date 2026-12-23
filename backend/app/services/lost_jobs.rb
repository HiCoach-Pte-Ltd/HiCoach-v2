# Jobs that were running when the machine under them died. Solid Queue finds the machine gone after about five minutes,
# marks each of its jobs as failed and never runs them again: a push, an email, a payout's sending. This runs each once
# more. Every job may run twice (a payout asks Airwallex under the same id, an email can come twice and never not at all).
#
# A release is the other way to lose one: the new web server starts some minutes before the new worker, and a job the
# old worker doesn't know (a new job, a new email, a new argument) fails there. It waits here until every worker running
# started after it failed.
#
# A job lost a second time may be what killed the machine, so it is left and reported.
module LostJobs
  KILLED = %w[ProcessPrunedError ProcessExitError ProcessMissingError].map { "SolidQueue::Processes::#{_1}" }.freeze
  # What an old worker says of a job it doesn't know. A plain mistake in a job reads the same, and gets one more run too.
  UNKNOWN = %w[SolidQueue::Job::ClassMissingError ActiveJob::UnknownJobClassError NameError NoMethodError ArgumentError].freeze
  # Older news than this helps nobody.
  LOOK_BACK = 1.day
  # How long a failed job is kept to look into (docs/data-retention.md). Solid Queue clears only the finished ones.
  KEEP_FAILED = 30.days
  # Written into the job itself, which Active Job leaves alone.
  MARK = "lost_before".freeze

  def self.run_again(now: Time.current)
    oldest_worker = SolidQueue::Process.where(kind: "Worker").minimum(:created_at)
    SolidQueue::FailedExecution.where(created_at: (now - LOOK_BACK)..).includes(:job).find_each do |failed|
      next unless KILLED.include?(failed.exception_class) ||
                  (UNKNOWN.include?(failed.exception_class) && oldest_worker&.after?(failed.created_at))

      job = failed.job
      case job.arguments[MARK]
      when nil
        SolidQueue::Job.transaction do
          job.update!(arguments: job.arguments.merge(MARK => "again"))
          failed.retry
        end
        Rails.logger.warn("LostJobs: #{job.class_name} #{job.active_job_id} was lost and is run again")
      when "again"
        job.update!(arguments: job.arguments.merge(MARK => "reported"))
        Rails.error.report(RuntimeError.new("#{job.class_name} was lost twice and isn't run again"), handled: true,
                           context: { job_id: job.active_job_id })
      end
    end
  end

  # Every night (config/recurring.yml). Deleting the job takes its failure with it.
  def self.clear_old!(now: Time.current)
    SolidQueue::Job.where(id: SolidQueue::FailedExecution.where(created_at: ...now - KEEP_FAILED).select(:job_id)).delete_all
  end
end
