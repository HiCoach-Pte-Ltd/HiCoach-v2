# The email to a person whose unused package credit is paid back because HiCoach removed the coach
# (Packages::PayBack). It says what the notices in the app say. Not a reminder: it has no link that stops it.
class PaidBackMailer < ApplicationMailer
  # notifications: package_paid_back notices of one person, one for each package.
  def paid_back(notifications)
    messages = notifications.map { Push::Words.for(_1) }
    user = notifications.first.user
    @hi = Copy.hi(user.name)
    # Two packages alike: said once, or it reads like one email line sent twice.
    @lines = messages.map(&:body).tally.flat_map do |line, times|
      other = times == 2 ? "package like it, for the same amount again" : "#{times - 1} packages like it, for the same amount each"
      times == 1 ? [ line ] : [ line, "The same goes for your other #{other}." ]
    end
    mail(to: user.email, subject: messages.first.title)
  end
end
