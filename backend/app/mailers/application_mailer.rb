class ApplicationMailer < ActionMailer::Base
  default from: -> { Emails.from }
  layout "mailer"
  self.delivery_job = SendEmailJob

  # Asked as the email leaves too: it can wait hours for the mail server (SendEmailJob), and the account may have
  # been closed or switched off since it was queued. Nobody is emailed then (Emails.can_reach?), unless they have
  # started again with the same email since.
  before_deliver :stop_for_a_shut_account

  private

  def stop_for_a_shut_account
    throw :abort if Identity::Access.shut.exists?(email: message.to) && !User.exists?(email: message.to, closed_at: nil, switched_off_at: nil)
  end
end
