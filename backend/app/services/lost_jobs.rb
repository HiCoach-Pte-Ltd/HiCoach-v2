# Jobs that were running when the machine under them died. Solid Queue finds the machine gone after about five minutes,
# marks each of its jobs as failed and never runs them again: a push, an email, a payout's sending. This runs each once
# more. Every job may run twice (a payout asks Airwallex under the same id, an email can come twice and never not at all).
#
# A job lost a second time may be what killed the machine, so it is left and reported.
module LostJobs
  KILLED = %w[ProcessPrunedError ProcessExitError ProcessMissingError].map { "SolidQueue::Processes::#{_1}" }.freeze
  # Older news than this helps nobody.
  LOOK_BACK = 1.day
  # Written into the job itself, which Active Job leaves alone.
  MARK = "lost_before".freeze

  def self.run_again(now: Time.current)
    SolidQueue::FailedExecution.where(created_at: (now - LOOK_BACK)..).includes(:job).find_each do |failed|
      next unless KILLED.include?(failed.exception_class)

      job = failed.job
      case job.arguments[MARK]
      when nil
        SolidQueue::Job.transaction do
          job.update!(arguments: job.arguments.merge(MARK => "again"))
          failed.retry
        end
        Rails.logger.warn("LostJobs: #{job.class_name} #{job.active_job_id} was cut short and is run again")
      when "again"
        job.update!(arguments: job.arguments.merge(MARK => "reported"))
        Rails.error.report(RuntimeError.new("#{job.class_name} was cut short twice and isn't run again"), handled: true,
                           context: { job_id: job.active_job_id })
      end
    end
  end
end
