# To a person whom staff signed out on every phone (Admin::AccountSwitches.sign_out, Q74), so that the person can tell us
# if it wasn't them. About security, not a reminder: no link stops it.
class SignedOutMailer < ApplicationMailer
  # at: when it was done. The email can wait hours for the mail server. calendar_stopped: a coach's Apple Calendar went off with it.
  def signed_out(user, at, calendar_stopped:)
    @hi = Copy.hi(user.name)
    @at = Copy.day_time(at)
    @calendar_stopped = calendar_stopped
    mail(to: user.email, subject: "You were signed out of HiCoach on every phone")
  end
end
