# A forgotten-password code (6 digits, 15 minutes, 5 wrong tries). Only an HMAC of the code is
# stored, keyed from secret_key_base and bound to the user, so a copy of the database does not
# give the codes away.
class PasswordResetCode < ApplicationRecord
  LIFETIME = 15.minutes
  MAX_WRONG_ATTEMPTS = 5

  belongs_to :user

  # For the daily cleanup in the data retention task.
  scope :expired, -> { where(expires_at: ..Time.current) }

  # A string of 6 digits; leading zeros are kept.
  def self.generate
    format("%06d", SecureRandom.random_number(1_000_000))
  end

  def self.digest(user_id, code)
    OpenSSL::HMAC.hexdigest("SHA256", digest_key, "#{user_id}:#{code}")
  end

  def self.digest_key
    Rails.application.key_generator.generate_key("password reset code digest", 32)
  end
  private_class_method :digest_key

  def usable?
    expires_at.future? && attempts < MAX_WRONG_ATTEMPTS
  end

  def matches?(code)
    return false if code.blank?

    ActiveSupport::SecurityUtils.secure_compare(code_digest, self.class.digest(user_id, code.to_s))
  end
end
