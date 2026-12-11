# Every minute: requests still waiting at their answer deadline lapse (Requests::Lapse), lesson
# links nobody confirmed by the lesson's end close (LessonLinks::Expire), and a student's weather
# report the coach hasn't answered an hour after the lesson is accepted (Weather::AcceptUnanswered),
# as is a report that the coach didn't show up at the end of the lesson's day (NoShows::AcceptUnanswered).
class LapseRequestsJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    Requests::Lapse.new(now: now).call
    LessonLinks::Expire.new(now: now).call
    Weather::AcceptUnanswered.new(now: now).call
    NoShows::AcceptUnanswered.new(now: now).call
  end
end
