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

  ASKS_AN_EMAIL_A_DAY = 5
  ASKS_A_CONNECTION_AN_HOUR = 20
  TRIES_A_CONNECTION_AN_HOUR = 30
  FROM_HERE = "Too many tries from this connection. Try again in an hour.".freeze
  FOR_EMAIL = "That is the most codes for one email in a day. Try again tomorrow.".freeze

  class_methods do
    def limit_email_codes(kind)
      rate_limit to: ASKS_A_CONNECTION_AN_HOUR, within: 1.hour, scope: kind, name: "ask",
                 by: -> { connection }, with: -> { too_many_tries(FROM_HERE) }, only: :create
      # The email is hashed so the cache holds no addresses.
      rate_limit to: ASKS_AN_EMAIL_A_DAY, within: 1.day, scope: kind, name: "email",
                 by: -> { Digest::SHA256.hexdigest(EmailCodes.normal(code_email)) },
                 with: -> { too_many_tries(FOR_EMAIL) }, only: :create
      rate_limit to: TRIES_A_CONNECTION_AN_HOUR, within: 1.hour, scope: kind, name: "try",
                 by: -> { connection }, with: -> { too_many_tries(FROM_HERE) }, only: :finish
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

  # Who is counted as one connection: an IPv4 address, or an IPv6 /64. A home or a phone is handed a
  # whole /64, so counting each IPv6 address apart would let one person ask without end.
  def connection
    ip = IPAddr.new(request.remote_ip).native
    ip.ipv6? ? ip.mask(64).to_s : ip.to_s
  rescue IPAddr::Error
    request.remote_ip.to_s
  end
end
