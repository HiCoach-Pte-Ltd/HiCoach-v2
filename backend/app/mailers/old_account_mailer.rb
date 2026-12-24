# Once staff have opened a student's first account with their new email (Admin::OldAccounts).
class OldAccountMailer < ApplicationMailer
  # To the old address, so its owner hears it if they didn't ask. It doesn't name the new one.
  def moved(email, name)
    @name = Copy.first_name(name)
    @lines = [ "HiCoach now opens your account, with your lessons and credit, with the new email you asked for. This email address no longer opens it.",
               "You didn't ask for this? Write to #{Emails::HELP} at once." ]
    mail(to: email, subject: "Your HiCoach account opens with your new email now")
  end

  # To the new address: they were signed out when it was done. calendar: whether a Google Calendar was disconnected.
  def arrived(email, name, calendar)
    @name = Copy.first_name(name)
    @lines = [ "Your lessons and credit are on the account with this email now. You were signed out, so sign in to HiCoach again, the way you did last time.",
               ("Your Google Calendar was disconnected. You can connect it again under Account." if calendar) ].compact
    mail(to: email, subject: "Your lessons and credit are on your HiCoach account", template_name: "moved")
  end

  private

  # The old address is by now on the second account, which is closed.
  def to_shut_account? = action_name == "arrived" && super
end
