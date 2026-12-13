# Every minute: requests still waiting at their answer deadline lapse (Requests::Lapse), lesson
# links nobody confirmed by the lesson's end close (LessonLinks::Expire), and a student's weather
# report the coach hasn't answered an hour after the lesson is accepted (Weather::AcceptUnanswered),
# as is a report that the coach didn't show up at the end of the lesson's day (NoShows::AcceptUnanswered).
# Last, the reminders for whatever still waits (Reminders::Run), so nothing that just lapsed is reminded.
# They run here, not as a job of their own, because config/recurring.yml has no minute left with room
# for one more every-minute job (test/jobs/recurring_schedule_test.rb).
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
    remind(now)
  end

  private

  # A fault in the reminders is logged (the time and the error's class, no words of anyone's) and
  # doesn't mark the lapses failed: they are done by then, and the next minute tries the reminders again.
  def remind(now)
    Reminders::Run.new(now: now).call
  rescue StandardError => e
    Rails.logger.error("Reminders run at #{now.iso8601} failed: #{e.class}")
  end
end
