module Identity
  # A signed-in person sets a new password by typing the one they have ("Change password" in Account and in the
  # coach's Settings; Recommended: Claude's choice, 24 Dec 2026). As after a forgotten one (PasswordReset), every
  # other phone and browser has to sign in again and the account's address is told. This sign-in goes on.
  #
  # An account with no password (Google or Apple only) can't be given one here: that would open a second way in.
  module ChangePassword
    WRONG = "That isn't your current password.".freeze
    NONE = "You sign in with Google or Apple, so there is no password to change.".freeze

    # sign_in: the app's sign-in that asked (an AllowlistedJwt), which stays; nil from hicoach.app, whose cookie the
    # page renews itself. Raises PasswordReset::Refused (no_password, wrong_password, invalid_password).
    def self.call(user, current:, password:, place:, sign_in: nil)
      # The row is held, so of two changes at once the second is checked against the first one's password.
      user.with_lock do
        raise PasswordReset::Refused.new("no_password", NONE) unless user.password_set?
        raise PasswordReset::Refused.new("wrong_password", WRONG) unless user.valid_password?(current)

        PasswordReset.check_new!(password)
        user.password = password
        user.save!(validate: false)
        user.allowlisted_jwts.where.not(id: sign_in&.id).delete_all
        SecurityEvent.create!(user: user, kind: "password_changed", way: "password", place: place)
      end
      Chat::Live.signed_out(user)
      PasswordReset.tell(user, with_code: false)
      user
    end
  end
end
