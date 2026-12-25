# How often an emailed code (EmailCodes) can be asked for and tried, and what the forms may send. A
# controller names its kind of code (`limit_email_codes "password_reset"`), asks in `create` and tries
# in `finish`. The app and the student pages share one count for each kind, kept in the cache (Solid
# Cache in production). The limits fall on every email alike, whether or not it has an account. Each
# code also has its own five wrong tries (EmailCodes). The controller says how it answers in
# `too_many_tries(message)`, and which address the code is for in `code_email` when that is not the
# form's `email`.
#
# Known limit, kept on purpose: anyone can use up another person's five forgotten-password codes for
# the day. A way to unlock that only an account holder could use would show which emails have accounts.
module EmailCodeLimits
  extend ActiveSupport::Concern
  include RequestConnection

  ASKS_AN_EMAIL_A_DAY = 5
  # Wide, because a phone network puts many people behind one address (PasswordTryLimits). Each email keeps its five
  # codes a day, and each code its five wrong tries.
  ASKS_A_CONNECTION_AN_HOUR = 200
  TRIES_A_CONNECTION_AN_HOUR = 400
  # A parent's code goes to whatever address they type (Identity::ParentTakesOver), so each login has a day's number too.
  ASKS_A_LOGIN_A_DAY = 10
  FROM_HERE = "Too many tries from this connection. Try again in an hour.".freeze
  FOR_EMAIL = "That is the most codes for one email in a day. The newest one works for 15 minutes. After that, try again tomorrow.".freeze

  FOR_LOGIN = "That is the most codes for one account in a day. The newest one works for 15 minutes. After that, try again tomorrow.".freeze

  class_methods do
    # Only a login that a parent is to take over is sent a code, so only its asks and tries count.
    def limit_parent_codes
      asked = -> { current_user&.parent_needed }
      rate_limit to: ASKS_A_LOGIN_A_DAY, within: 1.day, scope: "parent_email", name: "login",
                 by: -> { current_user&.id || connection }, with: -> { too_many_tries(FOR_LOGIN) }, only: :create, if: asked
      limit_email_codes "parent_email", if: asked
    end

    def limit_email_codes(kind, **options)
      rate_limit to: ASKS_A_CONNECTION_AN_HOUR, within: 1.hour, scope: kind, name: "ask",
                 by: -> { connection }, with: -> { too_many_tries(FROM_HERE) }, only: :create, **options
      # The email is hashed so the cache holds no addresses.
      rate_limit to: ASKS_AN_EMAIL_A_DAY, within: 1.day, scope: kind, name: "email",
                 by: -> { Digest::SHA256.hexdigest(EmailCodes.normal(code_email)) },
                 with: -> { too_many_tries(FOR_EMAIL) }, only: :create, **options
      rate_limit to: TRIES_A_CONNECTION_AN_HOUR, within: 1.hour, scope: kind, name: "try",
                 by: -> { connection }, with: -> { too_many_tries(FROM_HERE) }, only: :finish, **options
    end
  end

  private

  def code_email = text(:email)

  # What a form field holds: text, or "" when it was left out. A list or an object in its place is
  # refused (400), so nothing further in has to wonder what it was handed.
  def text(name)
    value = params[name]
    raise ActionController::ParameterMissing, name unless value.nil? || value.is_a?(String)

    value.to_s
  end
end
