module Identity
  # Finds or creates the user for a verified Google or Apple login.
  # Order: the provider uid; else an existing user with the same email (the uid is linked to it,
  # so email and social logins are one account); else a new user with no role and no password.
  module SocialLogin
    def self.google(claims)
      resolve(:google_uid, claims[:uid], claims[:email], claims[:name])
    end

    def self.apple(claims, name:)
      resolve(:apple_uid, claims[:uid], claims[:email], name)
    end

    def self.resolve(uid_column, uid, email, name)
      user = User.find_by(uid_column => uid)
      return user if user

      raise InvalidToken, "no email on first sign-in" if email.blank?

      user = User.find_by(email: email.strip.downcase)
      if user
        # Never overwrite a uid that is already linked to a different provider account.
        raise InvalidToken, "email belongs to another account" if user[uid_column].present?

        user.update!(uid_column => uid)
      else
        user = User.create!(uid_column => uid, email: email, name: name.presence || email.split("@").first, roles: [])
      end
      user
    end
    private_class_method :resolve
  end
end
