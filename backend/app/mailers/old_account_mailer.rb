# To the first account's old address, once staff have opened that account with the student's new email (Admin::OldAccounts),
# so its owner hears it if they didn't ask. It doesn't name the new address.
class OldAccountMailer < ApplicationMailer
  def moved(email, name)
    @name = Copy.first_name(name)
    @lines = [ "HiCoach now opens your account, with your lessons and credit, with the new email you asked for. This email address no longer opens it.",
               "You didn't ask for this? Write to #{Emails::HELP} at once." ]
    mail(to: email, subject: "Your HiCoach account opens with your new email now")
  end

  private

  # The address is by now on the second account, which is closed.
  def to_shut_account? = false
end
