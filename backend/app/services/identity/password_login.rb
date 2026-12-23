module Identity
  # Email and password check. Returns the user, or nil for an unknown email, a wrong password
  # and a user with no password (Google or Apple only): callers cannot tell these apart,
  # by answer or by timing. Every attempt does exactly one bcrypt compare, even with an
  # empty or missing password. The right password of a switched-off account raises Access::Refused:
  # a wrong one gets nil, as for any account. Every nil queues the same job, for any address: a closed account's
  # owner then hears by email that it is closed (ClosedSignIn).
  module PasswordLogin
    def self.call(email:, password:)
      user = User.find_by(email: email.to_s.strip.downcase)
      stored = user&.encrypted_password.presence
      matches = Devise::Encryptor.compare(User, stored || dummy_digest, password.to_s)
      return Access.check!(user) if stored && matches

      ClosedSignIn.refused(email)
      nil
    end

    # A hash nobody knows the password of, made once, with the same cost as real ones.
    def self.dummy_digest
      @dummy_digest ||= Devise::Encryptor.digest(User, SecureRandom.hex(16))
    end
    private_class_method :dummy_digest
  end
end
