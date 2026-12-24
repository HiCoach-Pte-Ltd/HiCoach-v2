# To a coach whose bank account for payouts was replaced (Coach::SaveBankAccount), so that they hear of it when
# somebody else did it. Like the email about a changed password it is about security, not a reminder: no link stops it.
class BankAccountMailer < ApplicationMailer
  # last4: of the new account, all the email says of it. at: when it was saved. pays_from: the Sunday of the first payout to it. Not the CoachBankAccount, whose row is gone if
  # it is replaced again before the email leaves.
  def replaced(user, last4, at, pays_from)
    @name = Copy.first_name(user.name)
    @at = Copy.day_time(at)
    @goes = "Your next payout goes to the account ending #{last4} on #{Copy.day(pays_from)}."
    mail(to: user.email, subject: "Your HiCoach bank account was changed")
  end
end
