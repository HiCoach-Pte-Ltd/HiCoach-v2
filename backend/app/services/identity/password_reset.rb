module Identity
  # Forgotten password, reset by an emailed 6-digit code.
  #
  # Nothing here tells the caller whether an email has an account, by answer or by the work done:
  # send_code queues the same job for every email (the job does the lookup), and reset runs the
  # same locked lookup for an unknown email as for a known one. reset raises InvalidCode for every
  # kind of failure (no account, no code, wrong, expired, five wrong tries).
  module PasswordReset
    class InvalidCode < StandardError; end
    class InvalidPassword < StandardError; end

    # A new code is made at most once a minute per account; requests in between do nothing.
    RESEND_AFTER = 60.seconds

    def self.normalize_email(email)
      email.to_s.strip.downcase
    end

    # The request side: queues PasswordResetCodeJob with the email only, whatever the email.
    def self.send_code(email:)
      PasswordResetCodeJob.perform_later(normalize_email(email))
    end

    # The job side: for an account with a password, replaces its code and emails the new one,
    # unless its code was made less than RESEND_AFTER ago. Does nothing for any other email.
    def self.issue_code(email)
      user = User.find_by(email: normalize_email(email))
      return unless user&.encrypted_password.present?

      code = nil
      user.with_lock do # one code at a time per account, so two requests cannot both pass the check
        latest = PasswordResetCode.find_by(user_id: user.id)
        next if latest && latest.created_at > RESEND_AFTER.ago

        code = PasswordResetCode.generate
        now = Time.current
        PasswordResetCode.upsert(
          { user_id: user.id, code_digest: PasswordResetCode.digest(user.id, code),
            expires_at: now + PasswordResetCode::LIFETIME, attempts: 0, created_at: now, updated_at: now },
          unique_by: :user_id
        )
      end
      PasswordResetMailer.code_email(user, code).deliver_now if code
    end

    # Returns the user with the new password set, the code deleted and every earlier sign-in
    # token revoked. The password is checked first, so a bad password uses up no attempt and
    # says nothing about the account or the code.
    def self.reset(email:, code:, password:)
      raise InvalidPassword unless valid_password?(password)

      user = User.find_by(email: normalize_email(email))
      user = nil if user && user.encrypted_password.blank?

      reset_done = PasswordResetCode.transaction do
        # Runs with user_id nil when there is no account, so every email does the same work.
        record = PasswordResetCode.lock.find_by(user_id: user&.id)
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
    private_class_method :valid_password?
  end
end
