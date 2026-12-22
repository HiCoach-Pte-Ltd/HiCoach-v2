# The email every coach gets when HiCoach's fee changes, or a change is called off (Fees::Told). Not a
# reminder: it has no link that stops it.
class FeeMailer < ApplicationMailer
  def change(notification)
    @name = Copy.first_name(notification.user.name)
    @lines = Fees::Told.lines(notification.kind, notification.data)
    mail(to: notification.user.email, subject: Fees::Told.title(notification.kind, notification.data))
  end
end
