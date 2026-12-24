module Admin
  # The last sign-ins and new passwords of a person, from the security log (SecurityEvent), as their admin page
  # lists them.
  module SignIns
    SHOWN = 10
    WAYS = { "google" => "Google", "apple" => "Apple", "password" => "Email and password", "password_reset" => "A code sent by email",
             "parent" => "A parent took the account over" }.freeze
    PLACES = { "app" => "The app", "web" => "hicoach.app", "admin" => "The admin panel" }.freeze
    KINDS = { "sign_in" => "Signed in", "password_changed" => "Set a new password" }.freeze

    # "Signs in with Google and password", for the line under their name; nil for a closed account, which has no way in.
    # The old app gave everyone who joined with Google or Apple a password they never saw, so for somebody who came from
    # there it also says which of the two they used, until they have signed in with it here.
    def self.ways_line(user)
      return if ::Identity::Access.closed?(user)

      ways = [ ("Google" if user.google_uid), ("Apple" if user.apple_uid), ("password" if user.encrypted_password.present?) ].compact
      before = [ ("Google" if user.v1_google_uid && !user.google_uid), ("Apple" if user.v1_apple_uid && !user.apple_uid) ].compact
      [ "Signs in with #{ways.to_sentence.presence || 'nothing yet'}", ("used #{before.to_sentence} in the old app" if before.any?) ].compact.join(", ")
    end

    # What signing up asked and this person hasn't answered yet (they stopped there, or came from the old app
    # without it), for staff; nil when nothing is missing, or the account can't be used.
    def self.unanswered_line(user)
      return if ::Identity::Access.refused?(user)

      made_up = ": this one is the start of their email" unless user.name == LessonLinks::Create::NEW_STUDENT
      line = [ ("No name typed yet#{made_up}." if user.name_needed),
               ("No WhatsApp number yet: write to them by email." if user.whatsapp_number.blank?) ].compact.join(" ")
      "#{line} HiCoach asks for it when they next sign in." if line.present?
    end

    def self.of(user) = SecurityEvent.where(user: user).order(created_at: :desc, id: :desc).limit(SHOWN)
  end
end
