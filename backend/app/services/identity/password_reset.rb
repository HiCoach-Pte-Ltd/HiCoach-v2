module Identity
  # Forgotten password, reset by an emailed 6-digit code.
  #
  # send_code never tells the caller whether the email has an account: it does nothing for an
  # unknown email or an account without a password (Google or Apple only).
  # reset raises InvalidCode for every kind of failure (no account, no code, wrong, expired, five
  # wrong tries), so they cannot be told apart.
  module PasswordReset
    class InvalidCode < StandardError; end
    class InvalidPassword < StandardError; end

    def self.send_code(email:)
      user = find_user(email)
      return unless user&.encrypted_password.present?

      code = PasswordResetCode.generate
      PasswordResetCode.upsert(
        { user_id: user.id, code_digest: PasswordResetCode.digest(user.id, code),
          expires_at: PasswordResetCode::LIFETIME.from_now, attempts: 0 },
        unique_by: :user_id
      )
      PasswordResetMailer.code_email(user, PasswordResetCode.seal(code)).deliver_later
    end

    # Returns the user with the new password set, the code deleted and every earlier sign-in
    # token revoked. The password is checked first, so a bad password uses up no attempt and
    # says nothing about the account or the code.
    def self.reset(email:, code:, password:)
      raise InvalidPassword unless valid_password?(password)

      user = find_user(email)
      raise InvalidCode unless user&.encrypted_password.present?

      reset_done = PasswordResetCode.transaction do
        record = PasswordResetCode.lock.find_by(user_id: user.id)
        if record.nil? || !record.usable?
          false
        elsif !record.matches?(code)
          record.increment!(:attempts)
          false
        else
          user.update!(password: password)
          record.destroy!
          AllowlistedJwt.where(user_id: user.id).delete_all
          true
        end
      end
      raise InvalidCode unless reset_done

      user
    end

    # The User model has no password validation (Google and Apple logins have none), so the rule
    # is Devise's configured length, 6 to 128 characters.
    def self.valid_password?(password)
      password.is_a?(String) && Devise.password_length.cover?(password.length)
    end

    def self.find_user(email)
      User.find_by(email: email.to_s.strip.downcase)
    end
    private_class_method :find_user, :valid_password?
  end
end
