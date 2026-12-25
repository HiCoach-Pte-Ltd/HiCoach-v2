# Sends the code that shows a parent's email is theirs (Identity::ParentTakesOver). When the mail server is busy it tries
# again, each time with a new code, as PasswordResetCodeJob does.
class ParentEmailCodeJob < ApplicationJob
  self.log_arguments = false # the argument is an email address
  limits_concurrency(**MAIL)
  retry_on *Emails::WAITS_FOR, wait: :polynomially_longer, attempts: 6 do |_job, error|
    # The person asks for another; staff are told once while it lasts (Emails.watched), not for each code.
    Rails.logger.warn("A code by email was given up: #{error.class}")
  end

  def perform(email)
    Emails.watched { Identity::ParentTakesOver.send_code(email) } unless EmailCodes.waited_too_long?(self)
  end
end
