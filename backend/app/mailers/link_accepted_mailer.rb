# The email to whoever accepted a lesson link (Emails::LinkAccepted). Not a reminder: it has no link that stops it.
class LinkAcceptedMailer < ApplicationMailer
  def accepted(link, user)
    @message = Emails::LinkAccepted.message(link, user, now: Time.current) or return
    @name = Copy.first_name(user.name)
    mail(to: user.email, subject: @message.subject, template_path: "cancelled_mailer", template_name: "cancelled")
  end
end
