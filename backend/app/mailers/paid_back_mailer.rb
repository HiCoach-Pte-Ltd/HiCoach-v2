# The email to a person whose unused package credit is paid back because HiCoach removed the coach
# (Packages::PayBack). It says what the notices in the app say. Not a reminder: it has no link that stops it.
class PaidBackMailer < ApplicationMailer
  # notifications: package_paid_back notices of one person, one for each package.
  def paid_back(notifications)
    messages = notifications.map { Push::Words.for(_1) }
    user = notifications.first.user
    @hi = Copy.hi(user.name)
    # Two packages alike: said once, or it reads like one email line sent twice.
    @lines = messages.zip(notifications).group_by { |message, _| message.body }.flat_map do |line, alike|
      next [ line ] if alike.one?

      others = alike.size == 2 ? "package" : "#{alike.size - 1} packages"
      amount = ", for the same amount #{alike.size == 2 ? 'again' : 'each'}" if alike.first.last.data.fetch("amount_cents").positive?
      [ line, "The same goes for your other #{others} like it#{amount}." ]
    end
    mail(to: user.email, subject: messages.first.title)
  end
end
