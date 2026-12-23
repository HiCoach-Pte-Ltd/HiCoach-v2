# Sends one reminder to one phone (Push.deliver_reminder), queued by Push.send_reminder. Its arguments
# are ids only: the person, the phone and the things as [kind, record id] pairs, never a push token or a
# name. The words are written again here (Reminders::Words.again), so a thing answered since the run is
# left out, and nothing goes once all of them are.
class ReminderPushJob < ApplicationJob
  queue_as :default
  queue_with_priority AFTER_THE_OTHERS
  limits_concurrency(**PUSHES)

  # As PushJob: Firebase busy or failing is tried again, 4 tries in all, each one recorded.
  retry_on Push::Busy, wait: :polynomially_longer, attempts: 4 do |job, error|
    Rails.logger.warn("Reminder push for user #{job.arguments.first} given up after 4 tries: #{error.message}")
    Push.given_up(error)
  end

  def perform(user_id, device_id, about)
    user = User.find_by(id: user_id) or return
    device = PushDevice.find_by(id: device_id) or return
    message = Reminders::Words.again(user, about) or return

    Push.deliver_reminder(user, device, message)
  end
end
