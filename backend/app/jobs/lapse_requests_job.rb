# Every minute: requests still waiting at their answer deadline lapse (Requests::Lapse), lesson
# links nobody confirmed by the lesson's end close (LessonLinks::Expire), and a student's weather
# report the coach hasn't answered an hour after the lesson is accepted (Weather::AcceptUnanswered),
# as is a report that the coach didn't show up at the end of the lesson's day (NoShows::AcceptUnanswered).
#
# First, whatever a switched-off account still has open is closed (SwitchedOff.sweep): a booking that
# was going through as the account was switched off, or something that couldn't be closed then. It
# goes first so that such a request is closed as HiCoach's cancellation, never lapsed as one the
# coach missed. It runs here because this job runs whether or not payments are on.
class LapseRequestsJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    SwitchedOff.sweep(now: now)
    Requests::Lapse.new(now: now).call
    LessonLinks::Expire.new(now: now).call
    Weather::AcceptUnanswered.new(now: now).call
    NoShows::AcceptUnanswered.new(now: now).call
  end
end
