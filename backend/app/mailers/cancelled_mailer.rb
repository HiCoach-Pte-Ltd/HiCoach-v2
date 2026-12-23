# The email when a coach cancelled a lesson or a class and no phone was told (Emails::Cancelled). Not a
# reminder: it has no link that stops it.
class CancelledMailer < ApplicationMailer
  # notifications: one cancellation's notices to one person. Nothing goes when none has anything left to say.
  def cancelled(notifications)
    @message = Emails::Cancelled.message(notifications) or return
    user = notifications.first.user
    @name = Copy.first_name(user.name)
    mail(to: user.email, subject: @message.subject)
  end
end
