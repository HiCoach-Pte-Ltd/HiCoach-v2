# Sends an email in the background. When Amazon SES is busy or can't be reached it tries again, for about 11 hours and
# about every hour, so that a day without it loses no email and none comes much later than it could. An email
# whose moment has passed by then isn't sent (ReminderMailer). A refusal (a wrong login, an address Amazon won't send
# to) isn't tried again. Either way
# the last failure is written to the log as an "Error report:" (config/initializers/error_log.rb).
class SendEmailJob < ActionMailer::MailDeliveryJob
  queue_with_priority ApplicationJob::AFTER_THE_OTHERS
  limits_concurrency(**ApplicationJob::EMAILS)
  # The random part keeps emails that were refused together, for being too many at once, from coming back together.
  retry_on *Emails::UNREACHABLE, wait: ->(tries) { [ tries**4 + 2, 1.hour.to_i ].min * rand(1.0..1.15) }, attempts: 18

  def perform(...) = Emails.watched { super }
end
