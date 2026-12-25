# Whether the background jobs are running (docs/deploy/live.md, "Watching it"). On the live server they run on a
# machine of their own, with no address: nothing on a page shows that it has stopped, and lessons then go uncharged.
#
# They are running when each part of Solid Queue has said so lately (it does once a minute) and no job has been
# waiting long for a free place.
module JobsHealth
  PARTS = %w[Dispatcher Scheduler Worker].freeze
  QUIET = 5.minutes
  WAIT = 15.minutes

  def self.ok?(now: Time.current)
    alive = SolidQueue::Process.where(kind: PARTS, last_heartbeat_at: (now - QUIET)..).distinct.pluck(:kind)
    (PARTS - alive).empty? && !SolidQueue::ReadyExecution.exists?(created_at: ...(now - WAIT))
  end

  # How long a run of a job goes on before it counts as slow: longer than the 5 minutes to the next.
  SLOW = 10.minutes

  # Whether the jobs run, and a run of this job has been going for so long on a worker that is alive. Never where the jobs
  # have no queue of their own, on a developer's machine.
  def self.slow?(job, now: Time.current)
    ActiveJob::Base.queue_adapter_name == "solid_queue" && ok?(now: now) &&
      SolidQueue::ClaimedExecution.joins(:job, :process).where(created_at: ..(now - SLOW))
                                  .exists?(job: { class_name: job.name }, process: { last_heartbeat_at: (now - QUIET).. })
  end

  # Whether the jobs came back in the last 15 minutes after a stop of about half an hour or more: they are catching up.
  # Read from the one that runs every minute (config/recurring.yml). Never where the jobs have no queue of their own, on a
  # developer's machine.
  def self.just_back?(now: Time.current)
    return false unless ActiveJob::Base.queue_adapter_name == "solid_queue"

    runs = SolidQueue::RecurringExecution.where(task_key: "lapse_requests")
    runs.exists? && runs.where(run_at: (now - 2 * WAIT)..(now - WAIT)).none?
  end
end
