# Tells staff that a helper of HiCoach's (email, Firebase, Google) is out of reach: once for each time it is, and about once a
# day while it lasts, not once for every email or phone (docs/deploy/bad-days.md). Whoever uses the helper says failed when
# it couldn't be reached, and over when it answered.
module Outage
  TOLD_AGAIN_AFTER = 23.hours
  # A fault this long after the last one is a new one: nobody may have used the helper in between.
  FORGOTTEN_AFTER = 2.hours

  # what_it_means: what staff read. after: how long it must have been out of reach first; a short fault tells nobody.
  def self.failed(name, error, what_it_means:, after: 0.seconds)
    now = Time.current
    since = JobRun.finished_at("down_#{name}") if JobRun.finished_at("last_down_#{name}")&.after?(now - FORGOTTEN_AFTER)
    JobRun.finished!("down_#{name}", at: since = now) unless since
    JobRun.finished!("last_down_#{name}", at: now)
    return if since > now - after || JobRun.finished_at("told_down_#{name}")&.after?(now - TOLD_AGAIN_AFTER)

    Rails.error.report(error, handled: true, context: { what_it_means: "#{what_it_means}. You are told once, and again each day while it lasts" })
    JobRun.finished!("told_down_#{name}", at: now)
  end

  def self.over(name) = JobRun.where(name: %w[down last_down told_down].map { "#{_1}_#{name}" }).delete_all
end
