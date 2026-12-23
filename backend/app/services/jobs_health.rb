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
end
