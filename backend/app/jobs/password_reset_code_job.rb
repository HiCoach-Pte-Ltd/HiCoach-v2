require "net/smtp"

# Sends a forgotten-password code (Identity::PasswordReset). When the mail server is busy it tries
# again, each time with a new code, as SendEmailJob does.
class PasswordResetCodeJob < ApplicationJob
  self.log_arguments = false # the argument is an email address
  retry_on Net::SMTPServerBusy, Net::OpenTimeout, Net::ReadTimeout, wait: :polynomially_longer, attempts: 6

  def perform(email) = Identity::PasswordReset.send_code(email)
end
