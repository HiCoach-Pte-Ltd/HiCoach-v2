# How often a forgotten-password code can be asked for and tried. The app and the student pages
# share one count (scope), kept in the cache (Solid Cache in production). The limits fall on every
# email alike, whether or not it has an account. Each code also has its own five wrong tries
# (EmailCodes). The controller says how it answers in `too_many_tries(message)`.
module PasswordResetLimits
  extend ActiveSupport::Concern

  ASKS_AN_EMAIL_A_DAY = 5
  ASKS_A_CONNECTION_AN_HOUR = 20
  TRIES_A_CONNECTION_AN_HOUR = 30
  FROM_HERE = "Too many tries from this connection. Try again in an hour.".freeze
  FOR_EMAIL = "That is the most codes for one email in a day. Try again tomorrow.".freeze

  included do
    rate_limit to: ASKS_A_CONNECTION_AN_HOUR, within: 1.hour, scope: "password_reset", name: "ask",
               with: -> { too_many_tries(FROM_HERE) }, only: :create
    # The email is hashed so the cache holds no addresses.
    rate_limit to: ASKS_AN_EMAIL_A_DAY, within: 1.day, scope: "password_reset", name: "email",
               by: -> { Digest::SHA256.hexdigest(params[:email].to_s.strip.downcase) },
               with: -> { too_many_tries(FOR_EMAIL) }, only: :create
    rate_limit to: TRIES_A_CONNECTION_AN_HOUR, within: 1.hour, scope: "password_reset", name: "try",
               with: -> { too_many_tries(FROM_HERE) }, only: :finish
  end
end
