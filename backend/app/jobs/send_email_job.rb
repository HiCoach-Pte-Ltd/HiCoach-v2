require "net/smtp"

# Sends an email in the background. When Amazon SES is busy or can't be reached it tries again, 6 times
# over about a quarter of an hour; without this the email would be lost. A refusal (a wrong login, an
# address Amazon won't send to) isn't tried again.
class SendEmailJob < ActionMailer::MailDeliveryJob
  retry_on Net::SMTPServerBusy, Net::OpenTimeout, Net::ReadTimeout, wait: :polynomially_longer, attempts: 6
end
