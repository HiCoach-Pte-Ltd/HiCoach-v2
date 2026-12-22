# The email to a person who hasn't used HiCoach for 3 years: their account closes in 30 days unless they sign
# in (Identity::Inactive). Not a reminder: it has no link that stops it.
class InactiveMailer < ApplicationMailer
  def closing(user)
    day = Copy.day_year((user.inactive_told_at + Identity::Inactive::NOTICE).in_time_zone("Asia/Singapore").to_date)
    @name = Copy.first_name(user.name)
    @lines = [ "Nobody has signed in to your HiCoach account for 3 years, so it will be closed on #{day}.",
               "To keep it, sign in before then, in the HiCoach app or at the address below. There is nothing else to do.",
               "If you don't sign in, the account closes and can't be opened again.",
               *Identity::CloseAccount::KEPT ]
    @url = WebAddress.site("sign-in")
    mail(to: user.email, subject: "Your HiCoach account closes on #{day} unless you sign in")
  end
end
