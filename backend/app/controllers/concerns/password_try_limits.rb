# How often a password can be tried, right or wrong, so nobody can guess at one without end. The app
# and the student pages share one count, kept in the cache (Solid Cache in production). The limits
# fall on every email alike, whether or not it has an account. The controller says how it answers in
# `too_many_tries(message)`, and whose password it is in `password_email` when that is not the form's
# `email`.
#
# The count for each email is what guards an account. The one for a connection only slows somebody who tries many
# emails. It is wide because a phone network puts many people behind one address.
#
# shortcut: tries for one email are counted for each connection apart, so many connections together
# can still try more; counting them together would let anyone lock a person out of their own account.
# Add a check for that (a code by email, say) when the logs show it happening.
module PasswordTryLimits
  extend ActiveSupport::Concern
  include RequestConnection

  TRIES_AN_EMAIL = 10
  EMAIL_WAIT = 15.minutes
  TRIES_A_CONNECTION_AN_HOUR = 1_000
  # Staff hear of it from here on, before anybody is turned away.
  MANY_A_CONNECTION_AN_HOUR = 500
  FOR_EMAIL = "Too many tries with this email. Try again in 15 minutes.".freeze
  FROM_HERE = EmailCodeLimits::FROM_HERE

  class_methods do
    def limit_password_tries(**options)
      # The email is hashed so the cache holds no addresses. Over IPv6 a whole /48 counts as one, usually the
      # most a line is handed: neighbours in it sign in with their own emails, so they don't hold each other up.
      rate_limit to: TRIES_AN_EMAIL, within: EMAIL_WAIT, scope: "password", name: "email",
                 by: -> { "#{Digest::SHA256.hexdigest(EmailCodes.normal(password_email))}:#{connection(ipv6: 48)}" },
                 with: -> { too_many_tries(FOR_EMAIL) }, **options
      rate_limit to: TRIES_A_CONNECTION_AN_HOUR, within: 1.hour, scope: "password", name: "connection",
                 by: -> { connection }, with: -> { too_many_tries(FROM_HERE) }, **options
      # Renders nothing, so signing in goes on. The message names no address.
      rate_limit to: MANY_A_CONNECTION_AN_HOUR, within: 1.hour, scope: "password", name: "many",
                 by: -> { connection }, with: -> { tell_of_many_tries }, **options
    end
  end

  private

  def password_email = params[:email]

  def tell_of_many_tries
    Outage.failed("many_password_tries", StandardError.new("Many password tries from one connection"),
                  what_it_means: "More than #{MANY_A_CONNECTION_AN_HOUR} passwords were tried from one connection in an hour, right and " \
                                 "wrong ones together. Signing in goes on. A phone network that many people share can do this, most of all in the " \
                                 "first week. Do nothing the first time; if it comes day after day, tell Claude")
  end
end
