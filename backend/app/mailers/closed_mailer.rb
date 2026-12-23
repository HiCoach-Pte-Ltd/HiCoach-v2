# The one email a closed account still gets: somebody tried to sign in to it (Identity::ClosedSignIn).
class ClosedMailer < ApplicationMailer
  def closed(user)
    @name = Copy.first_name(user.name)
    @lines = [ "Somebody tried to sign in to HiCoach, or to set a new password, with this email address. The account it belonged to is closed, so nobody can sign in to it.",
               "If it was you, write to #{Emails::HELP} if you have a question about it.",
               "If it wasn't you, there is nothing to do." ]
    mail(to: user.email, subject: "Your HiCoach account is closed")
  end

  private

  def stop_for_a_shut_account = nil
end
