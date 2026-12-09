class ApplicationMailer < ActionMailer::Base
  default from: -> { Emails.from }
  layout "mailer"
end
