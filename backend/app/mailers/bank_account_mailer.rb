# To a coach whose bank account for payouts was replaced (Coach::SaveBankAccount), so that they hear of it when
# somebody else did it. Like the email about a changed password it is about security, not a reminder: no link stops it.
class BankAccountMailer < ApplicationMailer
  # last4: of the new account, all the email says of it. at: when it was saved. pays_from: the Sunday of the first payout to
  # it. id_waits: the coach's first payout waits for the check of the ID, so that Sunday is only the earliest. Not the CoachBankAccount, whose row is gone if it is replaced again before the email leaves.
  def replaced(user, last4, at, pays_from, id_waits: false)
    @hi = Copy.hi(user.name)
    @at = Copy.day_time(at)
    @paid = if id_waits
      "Your first payout waits until HiCoach has checked your ID. It can't go to the account ending #{last4} before #{Copy.day(pays_from)}."
    else
      "The first withdrawal to the account ending #{last4} can be paid on #{Copy.day(pays_from)}."
    end
    mail(to: user.email, subject: "Your HiCoach bank account was changed")
  end
end
