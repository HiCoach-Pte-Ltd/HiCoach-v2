# Sends the code for an old account (Identity::OldAccountCode), as SignInCodeJob does.
class OldAccountCodeJob < ApplicationJob
  limits_concurrency(**MAIL)
  retry_on *Emails::WAITS_FOR, wait: :polynomially_longer, attempts: 6 do |_job, error|
    Rails.logger.warn("A code by email was given up: #{error.class}")
  end

  def perform(join_id)
    Emails.watched { Identity::OldAccountCode.send_code(join_id) } unless EmailCodes.waited_too_long?(self)
  end
end
