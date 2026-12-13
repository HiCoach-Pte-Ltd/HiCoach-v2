# Sends one reminder to one phone (Push.deliver_reminder), queued by Push.send_reminder. Its arguments
# are ids and the reminder's words (Push::Message as a hash), never a push token.
class ReminderPushJob < ApplicationJob
  queue_as :default

  # As PushJob: Firebase busy or failing is tried again, 4 tries in all, each one recorded.
  retry_on Push::Busy, wait: :polynomially_longer, attempts: 4 do |job, error|
    Rails.logger.warn("Reminder push for user #{job.arguments.first} given up after 4 tries: #{error.message}")
  end

  def perform(user_id, device_id, message)
    user = User.find_by(id: user_id) or return
    device = PushDevice.find_by(id: device_id) or return

    Push.deliver_reminder(user, device, Push::Message.new(**message.symbolize_keys))
  end
end
