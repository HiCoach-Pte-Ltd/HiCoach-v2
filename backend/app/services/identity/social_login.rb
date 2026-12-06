module Identity
  # Finds or creates the user for a verified Google or Apple login.
  # Order: the provider uid; else an existing user with the same email (the uid is linked to it,
  # so email and social logins are one account); else a new user with no role and no password.
  #
  # Google links to an existing email only when Google vouches for the inbox (a Gmail address or a
  # Google Workspace account); otherwise the account's password is needed once (docs/requirements.md,
  # "Linking Google sign-in to an existing account").
  module SocialLogin
    GMAIL_DOMAINS = %w[gmail.com googlemail.com].freeze

    # The email belongs to an account that has a password, and Google does not vouch for the inbox.
    class PasswordNeeded < StandardError
      attr_reader :email

      def initialize(email)
        @email = email
        super("password needed to link Google")
      end
    end

    # The email belongs to an account with no password (made with Apple): it is not linked.
    class SignInAnotherWay < StandardError; end

    # The password sent to link Google is not the account's password.
    class WrongPassword < StandardError; end

    def self.google(claims, password: nil)
      resolve(:google_uid, claims[:uid], claims[:email], claims[:name]) do |user|
        next if google_vouches?(claims[:email], claims[:hd])
        raise SignInAnotherWay if user.encrypted_password.blank?
        raise PasswordNeeded, user.email if password.blank?
        # The same check, and the same answer, as an email-and-password sign-in.
        raise WrongPassword unless PasswordLogin.call(email: user.email, password: password) == user
      end
    end

    def self.apple(claims, name:)
      resolve(:apple_uid, claims[:uid], claims[:email], name)
    end

    def self.google_vouches?(email, hd)
      hd.present? || GMAIL_DOMAINS.include?(email.to_s.strip.split("@").last.to_s.downcase)
    end
    private_class_method :google_vouches?

    # Yields the existing user found by email before linking it, so a caller can refuse the link.
    def self.resolve(uid_column, uid, email, name)
      user = User.find_by(uid_column => uid)
      return user if user

      raise InvalidToken, "no email on first sign-in" if email.blank?

      user = User.find_by(email: email.strip.downcase)
      if user
        # Never overwrite a uid that is already linked to a different provider account.
        raise InvalidToken, "email belongs to another account" if user[uid_column].present?

        yield user if block_given?
        user.update!(uid_column => uid)
      else
        user = User.create!(uid_column => uid, email: email, name: name.presence || email.split("@").first, roles: [])
      end
      user
    end
    private_class_method :resolve
  end
end
