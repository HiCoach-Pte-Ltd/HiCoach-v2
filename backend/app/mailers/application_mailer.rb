class ApplicationMailer < ActionMailer::Base
  # The sender is set per environment with MAIL_FROM; the default suits development.
  default from: -> { ENV["MAIL_FROM"].presence || "HiCoach <hello@hicoach.app>" }
  layout "mailer"
end
