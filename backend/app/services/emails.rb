require "net/smtp"

# Email from HiCoach (spec, "Notifications", 9 Dec 2026). Email is used for password changes, for the
# few reminders a student loses a lesson without (Emails::Urgent), for a coach's price rises
# (Emails::PriceChange), for a change to HiCoach's fee, to every coach (Fees::Told; spec, "Changing the
# fee"), to a student or parent whose unused credit is paid back because HiCoach removed the coach
# (Packages::PayBack), and to a person whose account closes because they haven't signed in for 3 years
# (Identity::Inactive), and for a lesson or class the coach cancelled when no phone was told
# (Emails::Cancelled), for one that gets another place or time (Emails::Moved) and for what became of a request or a
# lesson the coach booked (Emails::Answered), to whoever accepts a lesson link (Emails::LinkAccepted), to the coach for one HiCoach cancelled over its payment, likewise, and
# to a coach whose bank account was replaced (Coach::SaveBankAccount), and to both addresses of an account that opens
# with another email now (Admin::OldAccounts), to a person who has just closed their account (Identity::CloseAccount), and to one whom staff signed out on every
# phone (Admin::AccountSwitches); nothing else is emailed. Staff get two kinds: somebody was reported (ReportAlert), and work waits for them in the panel (StaffWork).
#
# Mail leaves through Amazon SES once SMTP_ADDRESS, SMTP_USERNAME and SMTP_PASSWORD are set
# (config/environments/production.rb; docs/deploy/staging.md, "Email"). Until then nothing is sent.
module Emails
  FROM = "HiCoach <no-reply@hicoach.app>".freeze
  # Where a person writes for help, at the foot of every email (Joshua, 21 Dec 2026), and where an answer to
  # one goes (Q51): no-reply isn't read.
  HELP = "hello@hicoach.app".freeze
  # The mail server is busy, or can't be reached at all: worth another try. A refusal of the address or the email isn't one of these.
  UNREACHABLE = [ Net::SMTPServerBusy, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError ].freeze
  # It refuses HiCoach's own login: every email waits until the password is put right.
  LOGIN_REFUSED = Net::SMTPAuthenticationError
  WAITS_FOR = [ *UNREACHABLE, LOGIN_REFUSED ].freeze
  STOP_PURPOSE = :reminder_emails
  # ".example" is kept free by the internet's own rules, so nobody can own an address that ends so.
  REVIEWERS = "@app-review.example".freeze

  # Around whatever talks to the mail server, in a job: staff hear when it has been out of reach for a quarter of an hour, and
  # at once when it refuses the password, which doesn't pass by itself.
  def self.watched
    yield
  rescue LOGIN_REFUSED => e
    Outage.failed("email_login", e, what_it_means: "No email goes out: Amazon refuses HiCoach's mail password. Emails wait about 11 hours for the right one; " \
                                                   "a code for a password has to be asked for again")
    raise
  rescue *UNREACHABLE => e
    Outage.failed("email", e, after: 15.minutes, what_it_means: "No email goes out: Amazon's mail server doesn't answer. " \
                                                               "Emails wait and go when it does; a code for a password has to be asked for again")
    raise
  end

  # The mail server took an email (config/application.rb), so it answers. An email that is left out as it leaves doesn't say so.
  def self.delivered_email(_mail) = %w[email email_login].each { Outage.over(_1) }

  def self.on? = Rails.env.test? || ENV["SMTP_ADDRESS"].present?

  # Whether reminder and price emails go to this person: not once they stopped them.
  def self.reminds?(user)
    can_reach?(user) && user.reminder_emails_stopped_at.nil?
  end

  # Whether HiCoach can email this person at all. Not once their account is switched off or closed: they are told
  # nothing then (spec, "Accounts that are switched off").
  def self.can_reach?(user) = on? && user.email.present? && !sample?(user) && !Identity::Access.refused?(user)

  # The test server's sample people have made-up addresses (SampleWorld), and so do the app stores' reviewers on
  # any server (ReviewerSignIns). Mail to them would bounce, and Amazon pauses an account that bounces too much.
  def self.sample?(user)
    user.email.end_with?(REVIEWERS) || (ENV["HICOACH_STAGING"] == "1" && user.email.end_with?("@example.sg"))
  end

  # Whether the lesson, or weekly lesson, a notice is about is still the person's as the email leaves: it says how the
  # lesson stands now, and a parent can have stopped being the child's parent since.
  def self.theirs?(notification)
    Family.member?(notification.user, notification.lesson || notification.recurring_series)
  end

  # "your" lesson, or "Chloe's" for a parent.
  def self.whose(learner, user) = learner.user_id == user.id ? "your" : "#{Family.first_name(learner.name, user)}'s"

  def self.from = ENV["EMAIL_FROM"].presence || FROM

  # The address at the foot of every reminder email: the page where the person stops them. The code
  # in it is signed for that one person at that one email address and never runs out, so the link in an
  # old email works for as long as the account keeps the address (User.generates_token_for).
  def self.stop_url(user) = WebAddress.url("emails/stop/#{user.generate_token_for(STOP_PURPOSE)}")

  # The person a stop link was made for, or nil for a code that isn't one of ours or whose account has another address now.
  def self.user_for(token) = User.find_by_token_for(STOP_PURPOSE, token.to_s)
end
