class PasswordResetMailer < ApplicationMailer
  # Sent with deliver_now from PasswordResetCodeJob, so the code is never a queued job argument.
  def code_email(user, code)
    @code = code
    mail to: user.email, subject: "Your HiCoach code"
  end
end
