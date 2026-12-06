# A forgotten-password code (6 digits, 15 minutes, 5 wrong tries). Only an HMAC of the code is
# stored, keyed from secret_key_base and bound to the user, so a copy of the database does not
# give the codes away. The email job gets the code sealed (encrypted and expiring), not in plain
# text, because Solid Queue keeps job arguments in the database.
class PasswordResetCode < ApplicationRecord
  LIFETIME = 15.minutes
  MAX_WRONG_ATTEMPTS = 5

  belongs_to :user

  scope :expired, -> { where(expires_at: ..Time.current) }

  def self.generate
    format("%06d", SecureRandom.random_number(1_000_000))
  end

  def self.digest(user_id, code)
    OpenSSL::HMAC.hexdigest("SHA256", digest_key, "#{user_id}:#{code}")
  end

  def self.seal(code)
    encryptor.encrypt_and_sign(code, expires_in: LIFETIME, purpose: :password_reset_code)
  end

  # The code, or nil when the sealed value is not ours or is older than LIFETIME.
  def self.unseal(sealed)
    encryptor.decrypt_and_verify(sealed, purpose: :password_reset_code)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature
    nil
  end

  def self.digest_key
    Rails.application.key_generator.generate_key("password reset code digest", 32)
  end

  def self.encryptor
    ActiveSupport::MessageEncryptor.new(Rails.application.key_generator.generate_key("password reset code seal", 32))
  end
  private_class_method :digest_key, :encryptor

  def usable?
    expires_at.future? && attempts < MAX_WRONG_ATTEMPTS
  end

  def matches?(code)
    return false if code.blank?

    ActiveSupport::SecurityUtils.secure_compare(code_digest, self.class.digest(user_id, code.to_s))
  end
end
