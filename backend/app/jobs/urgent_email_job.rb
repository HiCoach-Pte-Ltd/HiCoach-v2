# Sends an urgent email that waited for the push of the same notice, or leaves it out when that push
# reached one of the person's phones (Emails::Urgent.after_push, or Emails::Cancelled.after_push for what the
# coach cancelled). Queued Emails::Urgent::PUSH_WAIT after
# the notice by Emails::Urgent.send_for, with its id only. Run twice, it sends one email, or two if it
# stopped just after sending the first.
class UrgentEmailJob < ApplicationJob
  queue_as :default

  # A fault is tried again, 3 tries in all, then it is reported and Emails::Missed picks it up.
  retry_on StandardError, wait: :polynomially_longer, attempts: 3 do |job, error|
    Rails.error.report(error, handled: true, context: { email_not_sent: "Notification #{job.arguments.first}" })
  end

  def perform(notification_id)
    # The pushes and the phone's switch were written by other jobs since: read past the query cache.
    ActiveRecord::Base.uncached do
      notification = Notification.find_by(id: notification_id) or return
      (Emails::Cancelled.about?(notification) ? Emails::Cancelled : Emails::Urgent).after_push(notification)
    end
  end
end
