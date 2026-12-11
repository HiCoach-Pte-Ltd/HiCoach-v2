# The email that carries a one-time code (EmailCodes). It has no link: the code is typed into the
# app or the page the person asked from. Deliver it now, never later: a queued email would keep
# the code in the queue's table and its log.
class CodeMailer < ApplicationMailer
  # purpose: one of EmailCodes::PURPOSES ({subject:, line:}).
  def code(email, name, code, purpose)
    @name = name
    @code = code
    @line = purpose.fetch(:line)
    @minutes = EmailCodes::LASTS.in_minutes.to_i
    mail(to: email, subject: purpose.fetch(:subject))
  end
end
