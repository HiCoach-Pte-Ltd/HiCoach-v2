# Every 5 minutes: keeps what the coach's lesson cards say about rain up to date (spec, "Weather on
# the lesson card", 8 Dec 2026). It asks nothing while no lesson with a picked place is within 24
# hours (Rain::Refresh). Then tells the coaches whose next lesson had rain near it (Rain::Notices).
class RefreshRainJob < ApplicationJob
  queue_as :default
  limits_concurrency(**ONE_AT_A_TIME)

  def perform
    now = Time.current
    Rain::Refresh.new(now: now).call
    Rain::Notices.record(now: now)
  ensure
    Rain.loaded!
  end
end
