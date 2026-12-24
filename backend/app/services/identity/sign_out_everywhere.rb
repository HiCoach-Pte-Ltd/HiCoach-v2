module Identity
  # "Sign out on all phones" (P37): the person ends every sign-in of their account themself, the one they are using
  # too, also with only Google or Apple and so no password to change. The phones get no more notices, and Apple
  # Calendar goes off, as with any sign-in that ends: a notice says so (AllowlistedJwt.end_all). Staff's sign-in to the admin panel with this account ends too.
  module SignOutEverywhere
    LABEL = "Sign out on all phones".freeze
    LINES = [
      "This signs you out of HiCoach on every phone and in every browser, this one too. Then you can sign in here again.",
      "If you lost a phone that is signed in to your Google or Apple account, remove it from that account too. " \
      "Otherwise HiCoach can be opened on it again."
    ].freeze
    KEEP = "Stay signed in".freeze
    NOTICE = "You are signed out on every phone and in every browser.".freeze

    def self.call(user, now:)
      user.with_lock("FOR NO KEY UPDATE") { Access.sign_out_everywhere!(user, now: now) }
      cut_live(user)
      NOTICE
    end

    # Closes the chats open in the sign-ins that just ended. They have ended, so one that can't be closed is
    # reported and stops nothing.
    def self.cut_live(user)
      Chat::Live.cut(user)
    rescue StandardError => e
      Rails.error.report(e, handled: true)
    end
    private_class_method :cut_live
  end
end
