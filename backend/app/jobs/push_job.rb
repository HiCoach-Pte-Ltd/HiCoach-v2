# Sends one notice to one phone (Push.deliver), queued by Push.send_for once the notice is saved. Its
# arguments are ids only, so no push token sits in the job queue.
class PushJob < ApplicationJob
  queue_as :default

  # Firebase busy or failing: tried again with a growing pause, 4 tries in all. Each try is recorded
  # already (PushMessage), so after the last there is nothing more to do.
  retry_on Push::Busy, wait: :polynomially_longer, attempts: 4 do |job, error|
    Rails.logger.warn("Push for notification #{job.arguments.first} given up after 4 tries: #{error.message}")
  end

  def perform(notification_id, device_id)
    notification = Notification.find_by(id: notification_id) or return
    device = PushDevice.find_by(id: device_id) or return

    Push.deliver(notification, device)
  end
end
