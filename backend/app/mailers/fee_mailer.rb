# The email every coach gets when HiCoach's fee changes, or a change is called off (Fees::Told). Not a
# reminder: it has no link that stops it.
class FeeMailer < ApplicationMailer
  # Not that it changes, once that is called off: the email can wait a day for the mail server, and come after the one that says so.
  def change(notification)
    return if notification.kind == "fee_change" && Fee.find_by(id: notification.data["fee_id"])&.cancelled?

    @hi = Copy.hi(notification.user.name)
    @lines = Fees::Told.lines(notification.kind, notification.data)
    mail(to: notification.user.email, subject: Fees::Told.title(notification.kind, notification.data))
  end
end
