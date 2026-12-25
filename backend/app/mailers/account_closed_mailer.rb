# To a person who has just closed their own account (Identity::CloseAccount), so that they can tell HiCoach if it wasn't
# them. About security, not a reminder: no link stops it.
class AccountClosedMailer < ApplicationMailer
  # at: when it was closed. The email can wait hours for the mail server.
  def closed(user, at)
    @hi = Copy.hi(user.name)
    @at = Copy.day_time(at)
    mail(to: user.email, subject: "Your HiCoach account was closed")
  end

  private

  # The account is shut by the time this leaves, and it goes all the same.
  def stop_for_a_shut_account = nil
end
