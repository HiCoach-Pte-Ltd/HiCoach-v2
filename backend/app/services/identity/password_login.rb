module Identity
  # Email and password check. Returns the user, or nil for an unknown email, a wrong password
  # and a user with no password (Google or Apple only): callers cannot tell these apart.
  module PasswordLogin
    def self.call(email:, password:)
      user = User.find_by(email: email.to_s.strip.downcase)
      # Hash the attempt even when there is no user or no password, so timing does not reveal which case it was.
      if user.nil? || user.encrypted_password.blank?
        User.new(password: password.to_s)
        return nil
      end

      user.valid_password?(password.to_s) ? user : nil
    end
  end
end
