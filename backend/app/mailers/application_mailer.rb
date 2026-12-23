class ApplicationMailer < ActionMailer::Base
  # An answer to any of them reaches a person (Q51).
  default from: -> { Emails.from }, reply_to: Emails::HELP
  layout "mailer"
  self.delivery_job = SendEmailJob

  # Asked as the email leaves too: it can wait hours for the mail server (SendEmailJob), and the account may have
  # been closed or switched off since it was queued. Nobody is emailed then (Emails.can_reach?).
  before_deliver { throw :abort if Identity::Access.shut.exists?(email: message.to) }
end
