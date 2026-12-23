# Sends a forgotten-password code (Identity::PasswordReset). When the mail server is busy or can't be
# reached it tries again for about a quarter of an hour, each time with a new code. One that waited too long isn't
# sent (EmailCodes.waited_too_long?).
class PasswordResetCodeJob < ApplicationJob
  self.log_arguments = false # the argument is an email address
  limits_concurrency(**CODES)
  retry_on *Emails::WAITS_FOR, wait: :polynomially_longer, attempts: 6 do |_job, error|
    # The person asks for another; staff are told once while it lasts (Emails.watched), not for each code.
    Rails.logger.warn("A code by email was given up: #{error.class}")
  end

  def perform(email)
    Emails.watched { Identity::PasswordReset.send_code(email) } unless EmailCodes.waited_too_long?(self)
  end
end
