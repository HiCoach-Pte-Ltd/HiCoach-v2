# Emails about the account itself. For now, the one to the old address after staff change the
# sign-in email (Admin::EmailChanges; question P54, waits for Joshua), so the real owner is told if
# the change wasn't theirs. No link, and the new address is never named.
class AccountMailer < ApplicationMailer
  def email_changed(old_email, name)
    @name = Copy.first_name(name)
    mail(to: old_email, subject: "Your HiCoach sign-in email was changed")
  end

  private

  # The old address can still be on an account they closed before.
  def to_shut_account? = false
end
