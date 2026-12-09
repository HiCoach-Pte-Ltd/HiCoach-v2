# The reminders that are emailed (Emails::Urgent). Each one ends with the link that stops them, and
# carries the headers a mail app's own "unsubscribe" button uses.
class ReminderMailer < ApplicationMailer
  def urgent(notification)
    user = notification.user
    @message = Emails::Urgent.message(notification)
    @name = Copy.first_name(user.name)
    @stop_url = Emails.stop_url(user)
    headers["List-Unsubscribe"] = "<#{@stop_url}>"
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    mail(to: user.email, subject: @message.subject)
  end
end
