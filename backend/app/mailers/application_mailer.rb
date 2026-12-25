class ApplicationMailer < ActionMailer::Base
  # An answer to any of them reaches a person (Q51), and so does Amazon's message that one couldn't be delivered: it goes
  # to the return path, some time after Amazon took the email, so HiCoach itself never hears of it.
  default from: -> { Emails.from }, reply_to: Emails::HELP, return_path: Emails::HELP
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
