# Every minute: requests still waiting at their answer deadline lapse (Requests::Lapse), and lesson
# links nobody confirmed by the lesson's end close (LessonLinks::Expire).
class LapseRequestsJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    Requests::Lapse.new(now: now).call
    LessonLinks::Expire.new(now: now).call
  end
end
