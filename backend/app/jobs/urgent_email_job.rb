# Sends an urgent email that waited for the push of the same notice, or leaves it out when that push
# reached one of the person's phones (Emails::Urgent.after_push). Queued Emails::Urgent::PUSH_WAIT after
# the notice by Emails::Urgent.send_for, with its id only. Run twice, it sends one email at most.
class UrgentEmailJob < ApplicationJob
  queue_as :default

  # A fault before the claim (the database, reading the pushes) is tried again, 3 tries in all. A fault
  # after it sends nothing on the next try: the claim is taken (Emails::Urgent.deliver).
  retry_on StandardError, wait: :polynomially_longer, attempts: 3 do |job, error|
    Rails.logger.error("Urgent email for notification #{job.arguments.first} given up after 3 tries: #{error.class}: #{error.message}")
  end

  def perform(notification_id)
    # The pushes and the phone's switch were written by other jobs since: read past the query cache.
    ActiveRecord::Base.uncached do
      notification = Notification.find_by(id: notification_id) or return
      Emails::Urgent.after_push(notification)
    end
  end
end
