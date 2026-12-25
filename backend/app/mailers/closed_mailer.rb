# An email a closed account still gets, beside AccountClosedMailer's: somebody tried to sign in to it (Identity::ClosedSignIn).
class ClosedMailer < ApplicationMailer
  def closed(user)
    @name = Copy.first_name(user.name)
    @lines = [ "Somebody tried to sign in to HiCoach, or to set a new password, with this email address. The account it belonged to is closed, so nobody can sign in to it.",
               "If it was you, you can start again: sign in with Google or Apple and this email, and you get a new account with nothing in it. Write to #{Emails::HELP} if you have a question.",
               "If it wasn't you, there is nothing to do." ]
    mail(to: user.email, subject: "Your HiCoach account is closed")
  end

  private

  def to_shut_account? = false
end
