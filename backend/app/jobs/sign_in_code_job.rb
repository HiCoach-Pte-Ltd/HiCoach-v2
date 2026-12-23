# Sends the code that confirms a moved account from a Google or Apple sign-in (Identity::SignInCode).
# When the mail server is busy it tries again, each time with a new code, as PasswordResetCodeJob does.
class SignInCodeJob < ApplicationJob
  retry_on *Emails::UNREACHABLE, wait: :polynomially_longer, attempts: 6

  def perform(user_id, provider)
    Identity::SignInCode.send_code(user_id, provider) unless EmailCodes.waited_too_long?(self)
  end
end
