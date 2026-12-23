module Admin
  # Signs a HiCoach staff member in to the admin panel with Google (spec, "Admin panel sign-in",
  # Decided 7 and 8 Dec 2026). claims: what Identity::GoogleToken.verify returns.
  #
  # Only a Google Workspace account of HiCoach's own domain gets in (Google's "hd" names it; a
  # personal Gmail has none), and only if its email is on the staff list. 2-step verification is
  # required by HiCoach's Workspace settings, so Google has already asked for it. The login is the
  # same User as everywhere else, given the admin role. Raises Refused with the words to show.
  class StaffSignIn
    class Refused < StandardError; end

    def self.call(claims, now: Time.current)
      new(claims, now).call
    end

    def initialize(claims, now)
      @claims = claims
      @now = now
    end

    def call
      domain = StaffMember.domain
      email = @claims[:email].to_s.strip.downcase
      unless @claims[:hd].to_s.downcase == domain && email.end_with?("@#{domain}")
        raise Refused, "Sign in with your @#{domain} Google account."
      end

      staff = StaffMember.active.find_by(email: email)
      raise Refused, "#{email} isn't on HiCoach's staff list. Ask another staff member to add you." unless staff

      user = Identity::SocialLogin.google(@claims, adult: true) # staff aren't asked
      StaffMember.transaction do
        user.update!(roles: user.roles | %w[admin]) unless user.has_role?("admin")
        staff.update!(user: user, last_signed_in_at: @now)
      end
      user
    rescue Identity::SocialLogin::PasswordNeeded, Identity::SocialLogin::SignInAnotherWay, Identity::InvalidToken
      raise Refused, "That account can't sign in here. Ask another staff member to check the staff list."
    rescue Identity::Access::Refused => e
      # Their own account is switched off: Google has checked it is theirs, so they are told.
      raise Refused, e.message
    end
  end
end
