# Sends the student's lesson reminder or the coach's daily briefing to one phone (Push.deliver_reminder),
# queued by Push.send_scheduled once the run has claimed it. Its arguments are ids only: the person, the
# phone, and the reminders row's kind and record id (a Lesson, a GroupClassPlace or the CoachProfile).
# The words are written here (Reminders::Coming.again, Reminders::Briefing.again), so a lesson cancelled
# or moved since the run, or a briefing whose day has emptied, sends nothing.
class ScheduledPushJob < ApplicationJob
  queue_as :default
  queue_with_priority AFTER_THE_OTHERS
  limits_concurrency(**PUSHES)

  # As PushJob: Firebase busy or failing is tried again, 4 tries in all, each one recorded.
  retry_on Push::Busy, wait: :polynomially_longer, attempts: 4 do |job, error|
    Rails.logger.warn("Scheduled push for user #{job.arguments.first} given up after 4 tries: #{error.message}")
    Push.given_up(error)
  end

  def perform(user_id, device_id, kind, record_id)
    user = User.find_by(id: user_id) or return
    device = PushDevice.find_by(id: device_id) or return
    message = kind == Reminders::Briefing::KIND ? Reminders::Briefing.again(user, record_id) : Reminders::Coming.again(user, kind, record_id)
    return unless message

    Push.deliver_reminder(user, device, message)
  end
end
