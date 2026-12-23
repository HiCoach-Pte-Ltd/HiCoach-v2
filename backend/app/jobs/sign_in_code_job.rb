# Sends the code that confirms a moved account from a Google or Apple sign-in (Identity::SignInCode).
# When the mail server is busy it tries again, each time with a new code, as PasswordResetCodeJob does.
class SignInCodeJob < ApplicationJob
  limits_concurrency(**CODES)
  retry_on *Emails::WAITS_FOR, wait: :polynomially_longer, attempts: 6 do |_job, error|
    # The person asks for another; staff are told once while it lasts (Emails.watched), not for each code.
    Rails.logger.warn("A code by email was given up: #{error.class}")
  end

  def perform(user_id, provider)
    Emails.watched { Identity::SignInCode.send_code(user_id, provider) } unless EmailCodes.waited_too_long?(self)
  end
end
