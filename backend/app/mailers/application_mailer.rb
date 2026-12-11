class ApplicationMailer < ActionMailer::Base
  default from: -> { Emails.from }
  layout "mailer"
  self.delivery_job = SendEmailJob
end
