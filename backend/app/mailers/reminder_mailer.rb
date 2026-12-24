# The reminders and price changes that are emailed (Emails::Urgent, Emails::PriceChange). Each one ends with the link that stops them, and
# carries the headers a mail app's own "unsubscribe" button uses.
class ReminderMailer < ApplicationMailer
  after_deliver { GroupClasses::GivePlaces.notice_reached(@notification) if @notification }

  # Nothing is sent once what it asks is over or done, or the person is no longer emailed: this runs when the email's
  # turn comes, which can be hours late.
  def urgent(notification)
    return if notification.over? || Emails::Urgent.settled?(notification) || !Emails.reminds?(notification.user)

    @notification = notification
    write(notification.user, Emails::Urgent.message(notification))
  end

  # notifications: what one price change told one person. What the coach has changed again since is left out.
  def price_change(coach_profile, sport, notifications)
    notifications = Emails::PriceChange.still_true(coach_profile, sport, notifications)
    return if notifications.empty? || !Emails.reminds?(notifications.first.user)

    write(notifications.first.user, Emails::PriceChange.new(coach_profile, sport, notifications).message)
  end

  private

  def write(user, message)
    @message = message
    @name = Copy.first_name(user.name)
    @stop_url = Emails.stop_url(user)
    headers["List-Unsubscribe"] = "<#{@stop_url}>"
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    mail(to: user.email, subject: @message.subject, template_name: "reminder")
  end
end
