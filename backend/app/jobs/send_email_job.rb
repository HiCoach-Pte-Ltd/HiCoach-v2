# Sends an email in the background. When Amazon SES is busy or can't be reached it tries again, 10 times over
# about 4 hours; without this the email would be lost. An email whose moment has passed by then isn't sent
# (ReminderMailer). A refusal (a wrong login, an address Amazon won't send to) isn't tried again. Either way
# the last failure is written to the log as an "Error report:" (config/initializers/error_log.rb).
class SendEmailJob < ActionMailer::MailDeliveryJob
  retry_on *Emails::UNREACHABLE, wait: :polynomially_longer, attempts: 10
end
