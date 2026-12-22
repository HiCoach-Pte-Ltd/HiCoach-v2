# Every minute: requests still waiting at their answer deadline lapse (Requests::Lapse), lesson
# links nobody confirmed by the lesson's end close (LessonLinks::Expire), and a student's weather
# report the coach hasn't answered an hour after the lesson is accepted (Weather::AcceptUnanswered),
# as is a report that the coach didn't show up at the end of the lesson's day (NoShows::AcceptUnanswered).
# Last, the reminders for whatever still waits (Reminders::Run), so nothing that just lapsed is reminded,
# then the student's lesson reminders (Reminders::Coming) and the coach's 8 pm briefing
# (Reminders::Briefing), slice 8, piece 7, and the urgent emails that couldn't be queued (Emails::Missed). They run here, not as jobs of their own, because
# config/recurring.yml has no minute left with room for one more every-minute job
# (test/jobs/recurring_schedule_test.rb).
#
# First, whatever a switched-off account still has open is closed (SwitchedOff.sweep): a booking that
# was going through as the account was switched off, or something that couldn't be closed then. It
# goes first so that such a request is closed as HiCoach's cancellation, never lapsed as one the
# coach missed. It runs here because this job runs whether or not payments are on. Credit that
# closing gives back to a student of a removed coach is paid back straight after (Packages::PayBack.sweep).
class LapseRequestsJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    SwitchedOff.sweep(now: now)
    Packages::PayBack.sweep(now: now)
    Requests::Lapse.new(now: now).call
    LessonLinks::Expire.new(now: now).call
    Weather::AcceptUnanswered.new(now: now).call
    NoShows::AcceptUnanswered.new(now: now).call
    remind(now)
  end

  private

  # A fault in one of the reminder runs is logged (the time and the error's class, no words of anyone's)
  # and doesn't stop the others or mark the lapses failed: they are done by then, and the next minute
  # tries again.
  def remind(now)
    [ Reminders::Run, Reminders::Coming, Reminders::Briefing, Emails::Missed ].each do |run|
      run.new(now: now).call
    rescue StandardError => e
      Rails.logger.error("#{run.name} at #{now.iso8601} failed: #{e.class}")
    end
  end
end
