# To a coach whose bank account for payouts was replaced (Coach::SaveBankAccount), so that they hear of it when
# somebody else did it. Like the email about a changed password it is about security, not a reminder: no link stops it.
class BankAccountMailer < ApplicationMailer
  # last4: of the new account, all the email says of it. at: when it was saved. Not the CoachBankAccount, whose row is gone if
  # it is replaced again before the email leaves.
  def replaced(user, last4, at)
    @name = Copy.first_name(user.name)
    @last4 = last4
    @at = Copy.day_time(at)
    mail(to: user.email, subject: "Your HiCoach bank account was changed")
  end
end
