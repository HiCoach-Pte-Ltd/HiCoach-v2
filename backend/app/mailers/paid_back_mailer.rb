# The email to a person whose unused package credit is paid back because HiCoach removed the coach
# (Packages::PayBack). It says what the notices in the app say. Not a reminder: it has no link that stops it.
class PaidBackMailer < ApplicationMailer
  # notifications: package_paid_back notices of one person, one for each package.
  def paid_back(notifications)
    messages = notifications.map { Push::Words.for(_1) }
    user = notifications.first.user
    @name = Copy.first_name(user.name)
    @lines = messages.map(&:body)
    mail(to: user.email, subject: messages.first.title)
  end
end
