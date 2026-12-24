# Emails about the account itself. For now, the one to the old address after staff change the
# sign-in email (Admin::EmailChanges; question P54, waits for Joshua), so the real owner is told if
# the change wasn't theirs. No link to HiCoach, and the new address is never named.
class AccountMailer < ApplicationMailer
  def email_changed(old_email, name)
    @hi = Copy.hi(name)
    mail(to: old_email, subject: "Your HiCoach sign-in email was changed")
  end

  private

  # It goes to an address that no account has any more, or only an older one its person closed: it is about the one
  # that moved away from it, so that one says nothing.
  def to_a_shut_account? = false
end
