# Every 5 minutes: keeps what the coach's lesson cards say about rain up to date (spec, "Weather on
# the lesson card", 8 Dec 2026). It asks nothing while no lesson with a picked place is within 24
# hours (Rain::Refresh).
class RefreshRainJob < ApplicationJob
  queue_as :default

  def perform
    Rain::Refresh.new(now: Time.current).call
  ensure
    Rain.loaded!
  end
end
