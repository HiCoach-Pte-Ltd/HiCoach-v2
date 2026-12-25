# The emails about a one-time code (EmailCodes): the one that carries it, and the one that says a
# password was set with it. Neither has a link: the code is typed into the app or the page the
# person asked from.
class CodeMailer < ApplicationMailer
  # purpose: one of EmailCodes::PURPOSES ({subject:, line:}). ends_at: said as a time of day, because an email can
  # arrive late and "15 minutes" doesn't say from when. Deliver it now, never later: a queued
  # email would keep the code in the queue's table and its log.
  def code(email, name, code, purpose, ends_at)
    @hi = Copy.hi(name)
    @code = code
    @line = purpose.fetch(:line)
    @until = Copy.time(ends_at)
    mail(to: email, subject: purpose.fetch(:subject))
  end

  # After a forgotten-password reset (Identity::PasswordReset), or a change with the old password
  # (Identity::ChangePassword), to the account's address.
  def password_changed(user, with_code: true)
    @with_code = with_code
    @hi = Copy.hi(user.name)
    # Someone who knew the old password could have connected their own, and it outlives every sign-in.
    @calendar = user.calendar_connections.readable.order(:created_at).last&.google_account
    mail(to: user.email, subject: "Your HiCoach password was changed")
  end

  # To the address a student's login had, once a parent has taken it over with their own (Identity::ParentTakesOver).
  def parent_took_over(email, name)
    @hi = Copy.hi(name)
    mail(to: email, subject: "A parent took over your HiCoach account")
  end

  private

  # Only a parent's own code (Identity::ParentTakesOver) also goes to the address of an account that staff joined to one
  # still in use (Admin::OldAccounts): the parent typed it while signed in to the child's account, and the code shows it
  # is theirs. Never to one that was closed or switched off by itself.
  def to_shut_account?
    return super unless message.subject == EmailCodes::PURPOSES.dig("parent_email", :subject)

    super && Identity::Access.shut.where(email: message.to).where.not(switched_off_at: nil, id: AccountJoin.pointing.select(:second_id)).exists?
  end
end
