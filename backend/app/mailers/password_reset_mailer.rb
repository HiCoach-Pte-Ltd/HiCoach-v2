class PasswordResetMailer < ApplicationMailer
  # sealed_code comes from PasswordResetCode.seal. If it can no longer be read (the job ran
  # after the code expired), nothing is sent.
  def code_email(user, sealed_code)
    @code = PasswordResetCode.unseal(sealed_code)
    return unless @code

    mail to: user.email, subject: "Your HiCoach code"
  end
end
