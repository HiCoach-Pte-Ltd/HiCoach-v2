module Identity
  # Finds or creates the user for a verified Google or Apple login.
  # Order: the provider uid; else an existing user with the same email (the uid is linked to it,
  # so email and social logins are one account); else a moved account that v1 kept this uid for
  # (the person confirms with an emailed code, Identity::SignInCode); else a new user with no role
  # and no password, once the person has ticked "I'm 18 or over" (adult: true). Without the tick
  # AdultNeeded is raised and nothing about them is kept: the app or the page asks, and sends the same
  # sign-in again with it. The account itself is the record that it was ticked.
  #
  # Google links to an existing email only when Google vouches for the inbox (a Gmail address or a
  # Google Workspace account); otherwise the account's password is needed once (docs/requirements.md,
  # "Linking Google sign-in to an existing account"). An account that v1 kept this very uid for is
  # linked without that question ("Google and Apple for accounts moved from v1").
  #
  # A uid kept from v1 (users.v1_google_uid, v1_apple_uid) is never proof of anything. It only says
  # which account a login that v2 has verified may belong to.
  #
  # A switched-off account raises Access::Refused, at the point where it would otherwise have been
  # opened, linked or sent on to the emailed code. Nothing on it is changed and no account is made.
  #
  # An account its own person closed is never opened, linked or named again. The same Google or Apple account, or the
  # same email, starts a new, empty one. Not one that staff had switched off before HiCoach closed it (Access.found).
  module SocialLogin
    GMAIL_DOMAINS = %w[gmail.com googlemail.com].freeze
    # The last sentence is the way on for someone new whose Google or Apple account v1 held for others.
    NO_ONE_ACCOUNT = "HiCoach can't match this sign-in to one account. Sign in with your email and password. " \
                     "\"Forgot password?\" sets a new one. New to HiCoach? Start with a different Google or " \
                     "Apple account.".freeze

    # The email belongs to an account that has a password, and Google does not vouch for the inbox.
    class PasswordNeeded < StandardError
      attr_reader :email

      def initialize(email)
        @email = email
        super("password needed to link Google")
      end
    end

    # The login is not linked to an account that exists: the message says how to get in instead.
    class SignInAnotherWay < StandardError
      def initialize(message = "This email already has a HiCoach account. Sign in the way you did before.") = super
    end

    # The password sent to link Google is not the account's password.
    class WrongPassword < StandardError; end

    # Someone new, who hasn't said that they are 18 or over (spec, "Sign-in").
    class AdultNeeded < StandardError
      def initialize = super("Only people of 18 and over have their own sign-in. Under 18? A parent makes the account and adds you as their child.")
    end

    def self.google(claims, password: nil, adult: false)
      resolve("google", claims[:uid], claims[:email], claims[:name], adult) do |user|
        next if google_vouches?(claims[:email], claims[:hd])
        # One HiCoach closed after switching it off has no password left to ask for, and no other way in to name.
        Access.check!(user) if Access.closed?(user)
        if user.encrypted_password.blank?
          raise SignInAnotherWay, "This email already has a HiCoach account. Sign in with Apple, as you did before." if user.apple_uid
          raise SignInAnotherWay
        end
        raise PasswordNeeded, user.email if password.blank?
        # The same check, and the same answer, as an email-and-password sign-in.
        raise WrongPassword unless PasswordLogin.call(email: user.email, password: password) == user
      end
    end

    def self.apple(claims, name:, adult: false)
      resolve("apple", claims[:uid], claims[:email], name, adult)
    end

    def self.google_vouches?(email, hd)
      hd.present? || GMAIL_DOMAINS.include?(email.to_s.strip.split("@").last.to_s.downcase)
    end
    private_class_method :google_vouches?

    # Yields the existing user found by email before linking it, so a caller can refuse the link.
    def self.resolve(provider, uid, email, name, adult)
      raise InvalidToken, "no id in the sign-in" if uid.blank?

      uid_column = :"#{provider}_uid"
      kept_column = :"v1_#{provider}_uid"
      user = User.find_by(uid_column => uid)
      if user && (!Access.found.exists?(id: user.id) || theirs_again?(user, email))
        # One uid opens one account, so the closed one lets go of it.
        user.update_columns(uid_column => nil)
        user = nil
      end
      return Access.check!(user) if user

      user = Access.by_email(email) if email.present?
      if user
        # Never overwrite a uid that is already linked to a different provider account.
        linked_to_another!(user, provider) if user[uid_column].present?

        # v1 kept this uid for this account and the email is the account's: nothing more is asked.
        yield user if block_given? && user[kept_column] != uid
        found_by = user.email
        user.with_lock do
          # Staff moved the account to another email (Admin::EmailChanges), or a parent took the login over (ParentTakesOver), in
          # the same moment: it isn't this sign-in's any more.
          raise InvalidToken, "the account's email was changed in the same moment" unless user.email == found_by
          Access.check!(user)
          user.update!(uid_column => uid)
        end
        return user
      end

      # shortcut: no index on the kept ids, a few thousand moved accounts and one look for each new
      # sign-in; add one if `users` grows past about 100,000 rows.
      kept = Access.found.where(kept_column => uid).limit(2).to_a
      if kept.empty?
        raise InvalidToken, "no email on first sign-in" if email.blank?

        Paused.check_new_account!(email)
        # The app and the page send Apple's name themselves, so it is tidied like any name typed.
        name = name.is_a?(String) ? name.squish.first(User::NAME_MAX) : ""
        raise AdultNeeded unless adult

        # Without one, the start of the email stands in until they answer "Your name" (name_needed), asked before anything else.
        return User.create!(uid_column => uid, email: email, name: name.presence || email.split("@").first, name_needed: name.blank?, roles: [])
      end

      # v1 kept the uid for an account with another email. No new account is made. With one such
      # account that has no uid of this provider yet, its inbox settles it; otherwise nobody can tell
      # whose the sign-in is, and it is refused.
      raise SignInAnotherWay, NO_ONE_ACCOUNT unless kept.one? && kept.first[uid_column].nil?

      # No code is sent to a switched-off account: the person is told now.
      Access.check!(kept.first)
      Paused.check_sign_in!(kept.first)
      raise SignInCode::Needed, SignInCode.seal(provider, uid, kept.first)
    rescue ActiveRecord::RecordNotUnique
      # Two sign-ins took the same uid or email in the same moment and the database let one through.
      # This one is refused as a sign-in that didn't work; tried again, it gets the settled answer.
      raise InvalidToken, "the id or the email was taken in the same moment"
    end
    private_class_method :resolve

    # An account that was joined to their other one (Admin::OldAccounts) kept this sign-in, and the open account has this
    # sign-in's email again.
    def self.theirs_again?(user, email)
      Access.closed?(user) && user.switched_off_at.nil? && User.exists?(email: email.to_s.strip.downcase, closed_at: nil)
    end
    private_class_method :theirs_again?

    # The provider has checked that the email is theirs, but the account is linked to another of its accounts: one
    # closed and made again with the same address, say, or an address that changed hands. Nothing is linked.
    def self.linked_to_another!(user, provider)
      Access.check!(user)
      other = { "google" => "apple", "apple" => "google" }.fetch(provider)
      way = if user.encrypted_password.present? then "Sign in with your email and password."
      elsif user[:"#{other}_uid"] then "Sign in with #{other.capitalize}."
      else "Use that one. If you can't any more, write to #{Emails::HELP}."
      end
      raise SignInAnotherWay, "This email's HiCoach account is linked to a different #{provider.capitalize} account. #{way}"
    end
    private_class_method :linked_to_another!
  end
end
